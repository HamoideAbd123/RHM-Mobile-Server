import tempfile
import unittest
from types import SimpleNamespace
from unittest.mock import patch
from pathlib import Path

from fastapi.testclient import TestClient

from rhm_android_server import (
    _EmbeddedServer,
    _RUNTIME,
    configure_cloud_providers_json,
    create_app,
    export_application_backup,
    export_database_snapshot,
    restore_application_backup,
    restore_database_snapshot,
    recover_interrupted_application_restore,
    _write_application_restore_journal,
    _preflight_application_backup_entries,
    _inspect_database_snapshot,
)

TOKEN = "rhm-test-token-" + ("x" * 48)


class AndroidServerTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        db_path = str(Path(self.temp_dir.name) / "rhm-test.sqlite")
        self.migrations_path = str(
            Path(__file__).resolve().parents[1]
            / "python"
            / "rhm_android_migrations"
        )
        self.app = create_app(db_path, TOKEN, self.migrations_path)
        self.client = TestClient(
            self.app,
            base_url="http://127.0.0.1",
            client=("127.0.0.1", 43121),
        )

    def tearDown(self):
        self.client.close()
        self.app.state.core_store.close()
        self.temp_dir.cleanup()

    def test_database_snapshot_export_and_restore_is_validated_and_atomic(self):
        import json
        import sqlite3
        import uuid

        headers = {"Authorization": f"Bearer {TOKEN}"}
        created = self.client.post(
            "/projects",
            headers=headers,
            json={"name": "Before backup"},
        )
        self.assertEqual(created.status_code, 200)
        snapshot_path = str(Path(self.temp_dir.name) / "backup.sqlite")
        database_path = self.app.state.core_store.database_path

        # Close all SQLAlchemy connections before replacing the database file.
        self.app.state.core_store.close()
        metadata = json.loads(
            export_database_snapshot(database_path, snapshot_path)
        )
        self.assertGreater(metadata["size"], 0)
        self.assertEqual(
            metadata["schema_revision"],
            "0010_android_conversation_turn_leases",
        )
        self.assertEqual(len(metadata["sha256"]), 64)

        # Create data after the snapshot; restore must remove this later record.
        connection = sqlite3.connect(database_path)
        try:
            now = "2026-12-17T00:00:00+00:00"
            connection.execute(
                """
                INSERT INTO projects
                    (id, name, description, status, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (
                    str(uuid.uuid4()),
                    "After backup",
                    None,
                    "active",
                    now,
                    now,
                ),
            )
            connection.commit()
        finally:
            connection.close()

        restored = json.loads(
            restore_database_snapshot(snapshot_path, database_path)
        )
        self.assertEqual(restored["sha256"], metadata["sha256"])
        self.assertTrue(restored["recovery_copy_created"])

        self.app.state.core_store.initialize()
        projects = self.app.state.core_store.list_projects()
        names = {item["name"] for item in projects}
        self.assertIn("Before backup", names)
        self.assertNotIn("After backup", names)

    def test_database_snapshot_rejects_multiple_alembic_revisions(self):
        import sqlite3

        database_path = self.app.state.core_store.database_path
        self.app.state.core_store.close()
        snapshot_path = Path(self.temp_dir.name) / "multiple-revisions.sqlite"
        export_database_snapshot(database_path, snapshot_path)

        with sqlite3.connect(snapshot_path) as connection:
            connection.execute(
                "INSERT INTO alembic_version (version_num) VALUES (?)",
                ("0002_memory_quality",),
            )
            connection.commit()

        with self.assertRaisesRegex(
            ValueError,
            "exactly one Alembic revision",
        ):
            _inspect_database_snapshot(snapshot_path)

        # The public restore entry point must reject the same invalid snapshot
        # before touching the existing live database.
        with self.assertRaisesRegex(
            ValueError,
            "exactly one Alembic revision",
        ):
            restore_database_snapshot(snapshot_path, database_path)

        with sqlite3.connect(database_path) as connection:
            self.assertEqual(
                connection.execute("PRAGMA integrity_check").fetchone()[0],
                "ok",
            )
            self.assertEqual(
                len(connection.execute("SELECT version_num FROM alembic_version").fetchall()),
                1,
            )

        self.app.state.core_store.initialize()

    def test_runtime_schema_revision_rejects_empty_unsupported_and_multiple_revisions(self):
        store = self.app.state.core_store
        expected_revision = "0010_android_conversation_turn_leases"
        unsupported_revision = "0002_memory_quality"

        with store.engine.begin() as connection:
            connection.exec_driver_sql("DELETE FROM alembic_version")

        with self.assertRaisesRegex(RuntimeError, "supported Android schema revision"):
            _ = store.schema_revision

        with store.engine.begin() as connection:
            connection.exec_driver_sql(
                "INSERT INTO alembic_version (version_num) VALUES (?)",
                (unsupported_revision,),
            )

        with self.assertRaisesRegex(RuntimeError, "supported Android schema revision"):
            _ = store.schema_revision

        with store.engine.begin() as connection:
            connection.exec_driver_sql(
                "INSERT INTO alembic_version (version_num) VALUES (?)",
                (expected_revision,),
            )

        with self.assertRaisesRegex(RuntimeError, "supported Android schema revision"):
            _ = store.schema_revision

        with store.engine.begin() as connection:
            connection.exec_driver_sql(
                "DELETE FROM alembic_version WHERE version_num = ?",
                (unsupported_revision,),
            )

        self.assertEqual(store.schema_revision, expected_revision)

    def test_invalid_database_snapshot_does_not_replace_live_database(self):
        import sqlite3

        database_path = self.app.state.core_store.database_path
        self.app.state.core_store.close()
        snapshot_path = str(Path(self.temp_dir.name) / "corrupt.sqlite")
        Path(snapshot_path).write_bytes(b"not a sqlite database")

        with self.assertRaises(ValueError):
            restore_database_snapshot(snapshot_path, database_path)

        with sqlite3.connect(database_path) as connection:
            result = connection.execute("PRAGMA integrity_check").fetchone()
        self.assertEqual(result[0], "ok")

        self.app.state.core_store.initialize()

    def test_health_is_loopback_only_and_minimal(self):
        response = self.client.get("/health")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            response.json(),
            {
                "status": "ok",
                "service": "rhm-android-fastapi",
                "storage": "sqlite",
            },
        )

    def test_core_routes_require_bearer_token(self):
        response = self.client.get("/api/v1/projects")
        self.assertEqual(response.status_code, 401)
        self.assertEqual(self.client.get("/mobile/health").status_code, 401)

        response = self.client.get(
            "/api/v1/projects",
            headers={"Authorization": f"Bearer {TOKEN}"},
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), [])
        local_health = self.client.get(
            "/mobile/health",
            headers={"Authorization": f"Bearer {TOKEN}"},
        )
        self.assertEqual(local_health.status_code, 200)
        self.assertEqual(local_health.json()["status"], "ok")
        self.assertEqual(
            self.client.get("/projects", headers={"Authorization": f"Bearer {TOKEN}"}).json(),
            [],
        )

    def test_core_project_and_task_services_use_migrated_sqlite(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        project_response = self.client.post(
            "/api/v1/projects",
            headers=headers,
            json={"name": "Android local project", "description": "Core SQLite slice"},
        )
        self.assertEqual(project_response.status_code, 200)
        project = project_response.json()
        self.assertEqual(project["name"], "Android local project")

        repeated = self.client.post(
            "/api/v1/projects",
            headers=headers,
            json={"name": "Android local project"},
        )
        self.assertEqual(repeated.status_code, 200)
        self.assertEqual(repeated.json()["id"], project["id"])

        task_response = self.client.post(
            "/api/v1/tasks",
            headers=headers,
            json={
                "title": "Verify local Core",
                "project_name": "Android local project",
                "priority": "high",
            },
        )
        self.assertEqual(task_response.status_code, 200)
        task = task_response.json()
        self.assertEqual(task["project_id"], project["id"])
        self.assertEqual(task["priority"], "high")

        listed = self.client.get(
            "/api/v1/tasks?project_name=Android%20local%20project",
            headers=headers,
        )
        self.assertEqual(listed.status_code, 200)
        self.assertEqual(len(listed.json()), 1)

    def test_project_and_task_cursor_pages_are_stable_and_filterable(self):
        from datetime import datetime, timezone
        from rhm.models.project import Project
        from rhm.models.task import Task
        from sqlalchemy import select

        headers = {"Authorization": f"Bearer {TOKEN}"}
        project_ids = []
        for index in range(5):
            response = self.client.post(
                "/api/v1/projects",
                headers=headers,
                json={"name": f"Cursor project {index}"},
            )
            self.assertEqual(response.status_code, 200)
            project_ids.append(response.json()["id"])

        task_ids = []
        for index in range(5):
            response = self.client.post(
                "/api/v1/tasks",
                headers=headers,
                json={
                    "title": f"Cursor task {index}",
                    "project_name": "Cursor project 0",
                },
            )
            self.assertEqual(response.status_code, 200)
            task_ids.append(response.json()["id"])

        # Force equal sort timestamps so the UUID tie-breaker is exercised.
        fixed_time = datetime(2026, 12, 19, 10, 0, tzinfo=timezone.utc)
        store = self.app.state.core_store
        with store.session() as db:
            for item in db.scalars(select(Project)):
                item.created_at = fixed_time
            for item in db.scalars(select(Task)):
                item.created_at = fixed_time
            db.commit()

        expected_projects = sorted(project_ids, reverse=True)
        first = self.client.get(
            "/api/v1/projects/page",
            headers=headers,
            params={"limit": 2},
        )
        self.assertEqual(first.status_code, 200)
        first_page = first.json()
        self.assertEqual([item["id"] for item in first_page["items"]], expected_projects[:2])
        self.assertTrue(first_page["has_more"])
        self.assertIsInstance(first_page["next_before"], str)

        second = self.client.get(
            "/api/v1/projects/page",
            headers=headers,
            params={"limit": 2, "before": first_page["next_before"]},
        )
        self.assertEqual(second.status_code, 200)
        second_page = second.json()
        self.assertEqual([item["id"] for item in second_page["items"]], expected_projects[2:4])
        self.assertTrue(second_page["has_more"])

        third = self.client.get(
            "/api/v1/projects/page",
            headers=headers,
            params={"limit": 2, "before": second_page["next_before"]},
        )
        self.assertEqual(third.status_code, 200)
        third_page = third.json()
        self.assertEqual([item["id"] for item in third_page["items"]], expected_projects[4:])
        self.assertFalse(third_page["has_more"])
        self.assertIsNone(third_page["next_before"])

        collected_projects = [
            item["id"]
            for page in (first_page, second_page, third_page)
            for item in page["items"]
        ]
        self.assertEqual(collected_projects, expected_projects)
        self.assertEqual(len(collected_projects), len(set(collected_projects)))

        expected_tasks = sorted(task_ids, reverse=True)
        task_first = self.client.get(
            "/api/v1/tasks/page",
            headers=headers,
            params={"limit": 2, "project_name": "Cursor project 0"},
        )
        self.assertEqual(task_first.status_code, 200)
        task_first_page = task_first.json()
        self.assertEqual([item["id"] for item in task_first_page["items"]], expected_tasks[:2])
        self.assertTrue(task_first_page["has_more"])

        task_second = self.client.get(
            "/api/v1/tasks/page",
            headers=headers,
            params={
                "limit": 2,
                "project_name": "Cursor project 0",
                "before": task_first_page["next_before"],
            },
        )
        self.assertEqual(task_second.status_code, 200)
        task_second_page = task_second.json()
        self.assertEqual([item["id"] for item in task_second_page["items"]], expected_tasks[2:4])
        self.assertTrue(task_second_page["has_more"])

        task_third = self.client.get(
            "/api/v1/tasks/page",
            headers=headers,
            params={
                "limit": 2,
                "project_name": "Cursor project 0",
                "before": task_second_page["next_before"],
            },
        )
        self.assertEqual(task_third.status_code, 200)
        task_third_page = task_third.json()
        self.assertEqual([item["id"] for item in task_third_page["items"]], expected_tasks[4:])
        self.assertFalse(task_third_page["has_more"])

        invalid_cursor = self.client.get(
            "/api/v1/projects/page",
            headers=headers,
            params={"before": "%%%not-a-valid-cursor"},
        )
        self.assertEqual(invalid_cursor.status_code, 422)

        oversized_cursor = self.client.get(
            "/api/v1/tasks/page",
            headers=headers,
            params={"before": "x" * 513},
        )
        self.assertEqual(oversized_cursor.status_code, 422)

        unauthorized = self.client.get("/api/v1/projects/page")
        self.assertEqual(unauthorized.status_code, 401)

    def test_unknown_project_is_not_created_implicitly(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        response = self.client.post(
            "/api/v1/tasks",
            headers=headers,
            json={"title": "Orphan", "project_name": "missing"},
        )
        self.assertEqual(response.status_code, 404)

    def test_real_uvicorn_server_binds_loopback_and_authenticates_core_routes(self):
        db_path = str(Path(self.temp_dir.name) / "rhm-live.sqlite")
        server = _EmbeddedServer()
        status = server.start(
            db_path,
            TOKEN,
            self.migrations_path,
            port=0,
        )
        try:
            import httpx

            base_url = f"http://127.0.0.1:{status['port']}"
            with httpx.Client(trust_env=False, timeout=5) as client:
                health = client.get(f"{base_url}/health")
                self.assertEqual(health.status_code, 200)

                denied = client.get(f"{base_url}/api/v1/runtime")
                self.assertEqual(denied.status_code, 401)

                accepted = client.get(
                    f"{base_url}/api/v1/runtime",
                    headers={"Authorization": f"Bearer {TOKEN}"},
                )
                self.assertEqual(accepted.status_code, 200)
                self.assertEqual(accepted.json()["core_schema_revision"], "0010_android_conversation_turn_leases")
        finally:
            server.stop()


    def test_memory_crud_deduplication_search_and_project_scope(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        project = self.client.post(
            "/api/v1/projects",
            headers=headers,
            json={"name": "Memory project"},
        ).json()

        payload = {
            "content": "RHM uses a local SQLite database",
            "kind": "fact",
            "importance": 0.8,
            "confidence": 0.95,
            "project_name": "Memory project",
            "source": "user",
            "metadata": {"origin": "test"},
        }
        created_response = self.client.post(
            "/api/v1/memories",
            headers=headers,
            json=payload,
        )
        self.assertEqual(created_response.status_code, 200)
        created = created_response.json()
        self.assertEqual(created["project_id"], project["id"])
        self.assertEqual(created["confidence"], 0.95)
        self.assertEqual(created["metadata"], {"origin": "test"})

        # The pinned Core Memory service deduplicates equivalent content/kind/scope.
        duplicate = self.client.post(
            "/api/v1/memories",
            headers=headers,
            json=payload,
        )
        self.assertEqual(duplicate.status_code, 200)
        self.assertEqual(duplicate.json()["id"], created["id"])

        listed = self.client.get(
            "/api/v1/memories?project_name=Memory%20project",
            headers=headers,
        )
        self.assertEqual(listed.status_code, 200)
        self.assertEqual([item["id"] for item in listed.json()], [created["id"]])

        searched = self.client.get(
            "/api/v1/memories/search?q=SQLite%20database",
            headers=headers,
        )
        self.assertEqual(searched.status_code, 200)
        self.assertEqual(searched.json()[0]["id"], created["id"])

        fetched = self.client.get(
            f"/api/v1/memories/{created['id']}",
            headers=headers,
        )
        self.assertEqual(fetched.status_code, 200)
        self.assertEqual(fetched.json()["content"], payload["content"])

        updated = self.client.patch(
            f"/api/v1/memories/{created['id']}",
            headers=headers,
            json={"content": "RHM stores local data in SQLite", "confidence": 0.9},
        )
        self.assertEqual(updated.status_code, 200)
        self.assertEqual(updated.json()["content"], "RHM stores local data in SQLite")
        self.assertEqual(updated.json()["confidence"], 0.9)

        deleted = self.client.request(
            "DELETE",
            f"/api/v1/memories/{created['id']}?confirm=true",
            headers=headers,
            json={"confirm": True},
        )
        self.assertEqual(deleted.status_code, 200)
        self.assertEqual(deleted.json(), {"deleted": True, "id": created["id"]})

        missing = self.client.get(
            f"/api/v1/memories/{created['id']}",
            headers=headers,
        )
        self.assertEqual(missing.status_code, 404)

    def test_memory_input_validation_and_explicit_delete_confirmation(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        invalid_kind = self.client.post(
            "/api/v1/memories",
            headers=headers,
            json={"content": "invalid category", "kind": "unknown"},
        )
        self.assertEqual(invalid_kind.status_code, 422)

        unknown_project = self.client.post(
            "/api/v1/memories",
            headers=headers,
            json={"content": "Scoped memory", "project_name": "missing"},
        )
        self.assertEqual(unknown_project.status_code, 404)

        created = self.client.post(
            "/api/v1/memories",
            headers=headers,
            json={"content": "Confirm before delete"},
        ).json()
        not_confirmed = self.client.request(
            "DELETE",
            f"/api/v1/memories/{created['id']}",
            headers=headers,
            json={"confirm": False},
        )
        self.assertEqual(not_confirmed.status_code, 400)
        still_there = self.client.get(
            f"/api/v1/memories/{created['id']}",
            headers=headers,
        )
        self.assertEqual(still_there.status_code, 200)



    def test_existing_memory_database_upgrades_to_android_conversations_without_device_branch(self):
        from alembic import command
        from alembic.config import Config
        from rhm_android_core import AndroidCoreStore

        db_path = str(Path(self.temp_dir.name) / "upgrade.sqlite")
        config = Config()
        config.set_main_option("script_location", self.migrations_path)
        config.set_main_option("sqlalchemy.url", "sqlite:///" + db_path)
        command.upgrade(config, "0002_memory_quality")

        import sqlite3
        import uuid
        from datetime import datetime, timezone

        memory_id = uuid.uuid4().hex
        expires_at = datetime(2030, 1, 1, tzinfo=timezone.utc).isoformat()
        created_at = datetime.now(timezone.utc).isoformat()
        with sqlite3.connect(db_path) as connection:
            connection.execute(
                "INSERT INTO memories "
                "(id, kind, content, importance, confidence, expires_at, dedupe_key, "
                "project_id, source, metadata, created_at, updated_at) "
                "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                (
                    memory_id,
                    "semantic",
                    "Existing high-confidence memory",
                    0.8,
                    0.91,
                    expires_at,
                    "existing-memory-dedupe",
                    None,
                    "user",
                    "{}",
                    created_at,
                    created_at,
                ),
            )

        store = AndroidCoreStore(db_path, self.migrations_path)
        try:
            store.initialize()
            self.assertEqual(store.schema_revision, "0010_android_conversation_turn_leases")
            store.initialize()
            with store.engine.connect() as connection:
                self.assertEqual(
                    connection.exec_driver_sql("PRAGMA foreign_keys").scalar_one(),
                    1,
                )
                self.assertEqual(
                    connection.exec_driver_sql("PRAGMA journal_mode").scalar_one().lower(),
                    "wal",
                )
                tables = {
                    row[0]
                    for row in connection.exec_driver_sql(
                        "SELECT name FROM sqlite_master WHERE type='table'"
                    ).all()
                }
            self.assertIn("conversations", tables)
            self.assertIn("conversation_messages", tables)
            with sqlite3.connect(db_path) as connection:
                migrated_memory = connection.execute(
                    "SELECT content, confidence, expires_at, dedupe_key "
                    "FROM memories WHERE id = ?",
                    (memory_id,),
                ).fetchone()
                self.assertIsNotNone(migrated_memory)
                self.assertEqual(migrated_memory[0], "Existing high-confidence memory")
                self.assertAlmostEqual(migrated_memory[1], 0.91)
                self.assertEqual(migrated_memory[2], expires_at)
                self.assertEqual(migrated_memory[3], "existing-memory-dedupe")
            self.assertNotIn("devices", tables)
            self.assertNotIn("device_nonces", tables)
        finally:
            store.close()

    def test_existing_conversation_database_upgrades_across_android_memory_merge(self):
        from alembic import command
        from alembic.config import Config
        from rhm_android_core import AndroidCoreStore

        db_path = str(Path(self.temp_dir.name) / "conversation-upgrade.sqlite")
        config = Config()
        config.set_main_option("script_location", self.migrations_path)
        config.set_main_option("sqlalchemy.url", "sqlite:///" + db_path)
        command.upgrade(config, "0002_conversations_preferences")

        # Seed pre-existing user data in both the base Memory table and the
        # Conversations branch before the Android merge migration is applied.
        import sqlite3
        import uuid
        from datetime import datetime, timezone

        conversation_id = uuid.uuid4().hex
        message_id = uuid.uuid4().hex
        memory_id = uuid.uuid4().hex
        created_at = datetime.now(timezone.utc).isoformat()
        with sqlite3.connect(db_path) as connection:
            connection.execute(
                "INSERT INTO conversations (id, title, created_at, updated_at) "
                "VALUES (?, ?, ?, ?)",
                (conversation_id, "Existing conversation", created_at, created_at),
            )
            connection.execute(
                "INSERT INTO conversation_messages "
                "(id, conversation_id, role, content, created_at) "
                "VALUES (?, ?, ?, ?, ?)",
                (
                    message_id,
                    conversation_id,
                    "user",
                    "Message survives migration",
                    created_at,
                ),
            )
            connection.execute(
                "INSERT INTO memories "
                "(id, kind, content, importance, source, metadata, created_at, updated_at) "
                "VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                (
                    memory_id,
                    "semantic",
                    "Memory survives migration",
                    0.7,
                    "user",
                    "{}",
                    created_at,
                    created_at,
                ),
            )

        store = AndroidCoreStore(db_path, self.migrations_path)
        try:
            store.initialize()
            self.assertEqual(
                store.schema_revision,
                "0010_android_conversation_turn_leases",
            )
            with store.engine.connect() as connection:
                memory_columns = {
                    row[1]
                    for row in connection.exec_driver_sql(
                        "PRAGMA table_info(memories)"
                    ).all()
                }
                conversation_tables = {
                    row[0]
                    for row in connection.exec_driver_sql(
                        "SELECT name FROM sqlite_master "
                        "WHERE type='table' AND name IN "
                        "('conversations', 'conversation_messages', 'agent_action_authorizations')"
                    ).all()
                }
                self.assertEqual(
                    connection.exec_driver_sql(
                        "SELECT version_num FROM alembic_version"
                    ).scalar_one(),
                    "0010_android_conversation_turn_leases",
                )
            self.assertTrue(
                {"confidence", "expires_at", "dedupe_key"}.issubset(memory_columns)
            )
            self.assertEqual(
                conversation_tables,
                {"conversations", "conversation_messages", "agent_action_authorizations"},
            )
            with sqlite3.connect(db_path) as connection:
                migrated_conversation = connection.execute(
                    "SELECT title FROM conversations WHERE id = ?",
                    (conversation_id,),
                ).fetchone()
                migrated_message = connection.execute(
                    "SELECT content FROM conversation_messages WHERE id = ?",
                    (message_id,),
                ).fetchone()
                migrated_memory = connection.execute(
                    "SELECT content, confidence FROM memories WHERE id = ?",
                    (memory_id,),
                ).fetchone()
            self.assertEqual(migrated_conversation[0], "Existing conversation")
            self.assertEqual(migrated_message[0], "Message survives migration")
            self.assertEqual(migrated_memory[0], "Memory survives migration")
            self.assertAlmostEqual(migrated_memory[1], 0.5)
        finally:
            store.close()

    def test_conversation_crud_requires_auth_and_delete_confirmation(self):
        denied = self.client.get("/conversations")
        self.assertEqual(denied.status_code, 401)
        headers = {"Authorization": f"Bearer {TOKEN}"}

        created_response = self.client.post(
            "/conversations", headers=headers, json={"title": "RHM planning"}
        )
        self.assertEqual(created_response.status_code, 201)
        created = created_response.json()
        self.assertEqual(created["title"], "RHM planning")
        self.assertFalse(created["project_scope_initialized"])

        listed = self.client.get("/conversations?limit=10", headers=headers)
        self.assertEqual(listed.status_code, 200)
        self.assertEqual([item["id"] for item in listed.json()], [created["id"]])

        renamed = self.client.patch(
            f"/conversations/{created['id']}",
            headers=headers,
            json={"title": "RHM roadmap"},
        )
        self.assertEqual(renamed.status_code, 200)
        self.assertEqual(renamed.json()["title"], "RHM roadmap")

        refused = self.client.request(
            "DELETE",
            f"/conversations/{created['id']}",
            headers=headers,
            json={"confirm": False},
        )
        self.assertEqual(refused.status_code, 400)
        still_present = self.client.get("/conversations", headers=headers)
        self.assertEqual(len(still_present.json()), 1)

        deleted = self.client.request(
            "DELETE",
            f"/conversations/{created['id']}",
            headers=headers,
            json={"confirm": True},
        )
        self.assertEqual(deleted.status_code, 200)
        self.assertEqual(deleted.json(), {"deleted": True, "id": created["id"]})
        missing = self.client.patch(
            f"/conversations/{created['id']}",
            headers=headers,
            json={"title": "Missing"},
        )
        self.assertEqual(missing.status_code, 404)

    def test_conversation_message_history_paginates_newest_first_with_stable_cursor(self):
        from datetime import UTC, datetime, timedelta
        from uuid import UUID
        from rhm.models.conversation import ConversationMessage

        headers = {"Authorization": f"Bearer {TOKEN}"}
        conversation = self.client.post(
            "/api/v1/conversations",
            headers=headers,
            json={"title": "Pagination"},
        ).json()
        conversation_id = conversation["id"]
        base_time = datetime.now(UTC)
        store = self.app.state.core_store
        with store.session() as db:
            for index in range(5):
                db.add(
                    ConversationMessage(
                        conversation_id=UUID(conversation_id),
                        role="user",
                        content=f"message-{index}",
                        created_at=base_time + timedelta(seconds=index),
                    )
                )
            db.commit()

        first = self.client.get(
            f"/conversations/{conversation_id}/messages?limit=2",
            headers=headers,
        )
        self.assertEqual(first.status_code, 200)
        first_data = first.json()
        self.assertEqual(
            [item["content"] for item in first_data["items"]],
            ["message-3", "message-4"],
        )
        self.assertTrue(first_data["has_more"])
        self.assertIsInstance(first_data["next_before"], str)

        second = self.client.get(
            f"/conversations/{conversation_id}/messages",
            params={"limit": 2, "before": first_data["next_before"]},
            headers=headers,
        )
        self.assertEqual(second.status_code, 200)
        self.assertEqual(
            [item["content"] for item in second.json()["items"]],
            ["message-1", "message-2"],
        )
        self.assertTrue(second.json()["has_more"])

        invalid_cursor = self.client.get(
            f"/conversations/{conversation_id}/messages?before=not-a-cursor",
            headers=headers,
        )
        self.assertEqual(invalid_cursor.status_code, 422)

    def test_conversation_history_does_not_leak_across_conversations(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        first = self.client.post("/conversations", headers=headers, json={}).json()
        second = self.client.post("/conversations", headers=headers, json={}).json()
        missing = self.client.get(
            f"/conversations/{first['id']}/messages",
            headers=headers,
        )
        self.assertEqual(missing.status_code, 200)
        self.assertEqual(missing.json()["items"], [])
        self.assertNotEqual(first["id"], second["id"])


    def test_android_0009_database_upgrades_to_0010_and_preserves_chat_history(self):
        from alembic import command
        from alembic.config import Config
        import sqlite3
        import uuid
        from datetime import datetime, timezone
        from rhm_android_core import ANDROID_SCHEMA_REVISION, AndroidCoreStore

        db_path = str(Path(self.temp_dir.name) / "android-0009-upgrade.sqlite")
        config = Config()
        config.set_main_option("script_location", self.migrations_path)
        config.set_main_option("sqlalchemy.url", "sqlite:///" + db_path)
        command.upgrade(config, "0009_android_agent_action_authorizations")

        conversation_id = uuid.uuid4().hex
        message_id = uuid.uuid4().hex
        created_at = datetime.now(timezone.utc).isoformat()
        with sqlite3.connect(db_path) as connection:
            connection.execute(
                "INSERT INTO conversations (id, title, created_at, updated_at) "
                "VALUES (?, ?, ?, ?)",
                (conversation_id, "Existing 0009 conversation", created_at, created_at),
            )
            connection.execute(
                "INSERT INTO conversation_messages "
                "(id, conversation_id, role, content, created_at) VALUES (?, ?, ?, ?, ?)",
                (message_id, conversation_id, "user", "Keep this message", created_at),
            )

        store = AndroidCoreStore(db_path, self.migrations_path)
        try:
            store.initialize()
            self.assertEqual(ANDROID_SCHEMA_REVISION, "0010_android_conversation_turn_leases")
            self.assertEqual(store.schema_revision, ANDROID_SCHEMA_REVISION)
            store.initialize()
            with sqlite3.connect(db_path) as connection:
                columns = {
                    row[1] for row in connection.execute("PRAGMA table_info(conversations)")
                }
                self.assertTrue(
                    {
                        "active_turn_lease_id",
                        "active_turn_request_id",
                        "active_turn_request_hash",
                        "active_turn_lease_expires_at",
                    }.issubset(columns)
                )
                self.assertEqual(
                    connection.execute(
                        "SELECT title FROM conversations WHERE id = ?", (conversation_id,)
                    ).fetchone()[0],
                    "Existing 0009 conversation",
                )
                self.assertEqual(
                    connection.execute(
                        "SELECT content FROM conversation_messages WHERE id = ?", (message_id,)
                    ).fetchone()[0],
                    "Keep this message",
                )
                self.assertEqual(
                    connection.execute("SELECT version_num FROM alembic_version").fetchone()[0],
                    "0010_android_conversation_turn_leases",
                )
        finally:
            store.close()

    def test_android_active_turn_lease_blocks_duplicate_generation_and_delete(self):
        import uuid
        from datetime import UTC, datetime, timedelta
        from rhm.models.conversation import Conversation

        headers = {"Authorization": f"Bearer {TOKEN}"}
        conversation = self.client.post(
            "/conversations", headers=headers, json={"title": "Lease protects conversation"}
        ).json()
        conversation_id = uuid.UUID(conversation["id"])
        store = self.app.state.core_store
        with store.session() as db:
            item = db.get(Conversation, conversation_id)
            self.assertIsNotNone(item)
            item.active_turn_lease_id = uuid.uuid4()
            item.active_turn_request_id = uuid.uuid4()
            item.active_turn_request_hash = "a" * 64
            item.active_turn_lease_expires_at = datetime.now(UTC) + timedelta(minutes=5)
            db.commit()

        response = self.client.post(
            f"/conversations/{conversation['id']}/messages",
            headers=headers,
            json={"prompt": "Do not generate concurrently", "request_id": str(uuid.uuid4())},
        )
        self.assertEqual(response.status_code, 409)

        deleted = self.client.request(
            "DELETE",
            f"/conversations/{conversation['id']}",
            headers=headers,
            json={"confirm": True},
        )
        self.assertEqual(deleted.status_code, 409)
        history = self.client.get(
            f"/conversations/{conversation['id']}/messages", headers=headers
        )
        self.assertEqual(history.status_code, 200)
        self.assertEqual(history.json()["items"], [])

    def test_cancelled_stream_releases_turn_lease_and_allows_same_request_retry(self):
        import uuid

        from sqlalchemy import select

        from rhm.core.chat import ChatService, ConversationStreamDelta, ConversationTurn
        from rhm.core.providers import StreamCancelled, StreamCancellation
        from rhm.models.conversation import Conversation, ConversationMessage

        store = self.app.state.core_store
        conversation = store.create_conversation("Cancelled stream lease cleanup")
        conversation_id = uuid.UUID(conversation["id"])
        request_id = uuid.uuid4()
        cancellation = StreamCancellation()

        class FakeRouter:
            def fallback_routes(self, request):
                return [
                    SimpleNamespace(
                        provider="gemini",
                        model="lease-cancel-test",
                        reason="test provider",
                    )
                ]

        class CancelledProvider:
            def stream_chat(self, messages, model, *, cancellation=None):
                yield "partial output"
                cancellation.raise_if_cancelled()
                yield "must never be emitted"

        with patch("rhm.core.chat.ModelRouter", return_value=FakeRouter()), patch(
            "rhm.core.chat.build_provider", return_value=CancelledProvider()
        ):
            with store.session() as db:
                stream = ChatService(db).stream_conversation_chat(
                    conversation_id,
                    "Retry this cancelled request",
                    request_id,
                    cancellation=cancellation,
                )
                first = next(stream)
                self.assertIsInstance(first, ConversationStreamDelta)
                self.assertEqual(first.content, "partial output")
                cancellation.cancel()
                with self.assertRaises(StreamCancelled):
                    next(stream)
                stream.close()

        with store.session() as db:
            saved = db.get(Conversation, conversation_id)
            self.assertIsNotNone(saved)
            self.assertIsNone(saved.active_turn_lease_id)
            self.assertIsNone(saved.active_turn_request_id)
            self.assertIsNone(saved.active_turn_request_hash)
            self.assertIsNone(saved.active_turn_lease_expires_at)
            messages = list(
                db.scalars(
                    select(ConversationMessage).where(
                        ConversationMessage.conversation_id == conversation_id
                    )
                )
            )
            self.assertEqual(messages, [])

        class RetryProvider:
            def stream_chat(self, messages, model, *, cancellation=None):
                yield "retry completed"

        retry_cancellation = StreamCancellation()
        with patch("rhm.core.chat.ModelRouter", return_value=FakeRouter()), patch(
            "rhm.core.chat.build_provider", return_value=RetryProvider()
        ):
            with store.session() as db:
                retry_events = list(
                    ChatService(db).stream_conversation_chat(
                        conversation_id,
                        "Retry this cancelled request",
                        request_id,
                        cancellation=retry_cancellation,
                    )
                )

        self.assertIsInstance(retry_events[-1], ConversationTurn)
        self.assertEqual(
            retry_events[-1].assistant_message.content,
            "retry completed",
        )
        self.assertFalse(retry_events[-1].replayed)
        with store.session() as db:
            saved = db.get(Conversation, conversation_id)
            self.assertIsNotNone(saved)
            self.assertIsNone(saved.active_turn_lease_id)
            messages = list(
                db.scalars(
                    select(ConversationMessage)
                    .where(ConversationMessage.conversation_id == conversation_id)
                    .order_by(ConversationMessage.created_at, ConversationMessage.id)
                )
            )
            self.assertEqual([item.role for item in messages], ["user", "assistant"])
            self.assertTrue(all(item.request_id == request_id for item in messages))
            self.assertEqual(messages[-1].content, "retry completed")

    def test_sqlite_turn_lease_reclaims_expired_owner_and_fences_stale_worker(self):
        import uuid
        from datetime import UTC, datetime, timedelta
        from threading import Event, Thread
        from sqlalchemy import select
        from rhm.core.chat import ChatService, ConversationTurnInProgress, ConversationTurnLeaseLost
        from rhm.models.conversation import Conversation, ConversationMessage

        store = self.app.state.core_store
        conversation = store.create_conversation("Concurrent lease regression")
        conversation_id = uuid.UUID(conversation["id"])
        old_request_id, new_request_id = uuid.uuid4(), uuid.uuid4()
        provider_started = Event()
        allow_old_provider_to_finish = Event()
        old_worker_errors = []
        old_worker_results = []
        old_session = {}

        class ControlledProvider:
            def chat(self, messages, model):
                prompt = messages[-1].content
                if prompt == "older worker response":
                    if old_session["db"].in_transaction():
                        raise AssertionError("SQLite transaction remained open during provider I/O")
                    provider_started.set()
                    if not allow_old_provider_to_finish.wait(timeout=10):
                        raise AssertionError("Timed out waiting to release the old provider")
                    content = "stale response must not be persisted"
                else:
                    content = "replacement worker response"
                return SimpleNamespace(provider="gemini", model=model, content=content)

        class FakeRouter:
            def fallback_routes(self, request):
                return [SimpleNamespace(provider="gemini", model="lease-test", reason="test")]

        provider = ControlledProvider()

        def old_worker():
            try:
                with store.session() as db:
                    old_session["db"] = db
                    old_worker_results.append(
                        ChatService(db).conversation_chat(
                            conversation_id, "older worker response", old_request_id
                        )
                    )
            except Exception as exc:
                old_worker_errors.append(exc)

        try:
            with patch("rhm.core.chat.ModelRouter", return_value=FakeRouter()), patch(
                "rhm.core.chat.build_provider", return_value=provider
            ):
                worker = Thread(target=old_worker, daemon=True)
                worker.start()
                self.assertTrue(provider_started.wait(timeout=5))

                with store.session() as db:
                    with self.assertRaises(ConversationTurnInProgress):
                        ChatService(db).conversation_chat(
                            conversation_id,
                            "competing request while lease is valid",
                            uuid.uuid4(),
                        )

                with store.session() as db:
                    item = db.get(Conversation, conversation_id)
                    self.assertIsNotNone(item)
                    item.active_turn_lease_expires_at = datetime.now(UTC) - timedelta(seconds=1)
                    db.commit()

                with store.session() as db:
                    replacement = ChatService(db).conversation_chat(
                        conversation_id, "replacement worker response", new_request_id
                    )
                self.assertEqual(
                    replacement.assistant_message.content, "replacement worker response"
                )

                allow_old_provider_to_finish.set()
                worker.join(timeout=10)
                self.assertFalse(worker.is_alive())
                self.assertEqual(old_worker_results, [])
                self.assertEqual(len(old_worker_errors), 1)
                self.assertIsInstance(old_worker_errors[0], ConversationTurnLeaseLost)

            with store.session() as db:
                saved = db.get(Conversation, conversation_id)
                self.assertIsNotNone(saved)
                self.assertIsNone(saved.active_turn_lease_id)
                messages = list(
                    db.scalars(
                        select(ConversationMessage)
                        .where(ConversationMessage.conversation_id == conversation_id)
                        .order_by(ConversationMessage.created_at, ConversationMessage.id)
                    )
                )
                self.assertEqual(len(messages), 2)
                self.assertTrue(all(item.request_id == new_request_id for item in messages))
                self.assertEqual(messages[1].content, "replacement worker response")
        finally:
            allow_old_provider_to_finish.set()
            store.delete_conversation(conversation_id)

    def test_chat_service_persists_idempotent_turn_and_rejects_scope_changes(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        self.client.post(
            "/projects", headers=headers, json={"name": "Chat project A"}
        ).json()
        self.client.post(
            "/projects", headers=headers, json={"name": "Chat project B"}
        )
        conversation = self.client.post(
            "/conversations", headers=headers, json={"title": "Core Chat"}
        ).json()
        request_id = "f6ec2f62-5423-4e95-b5f5-2cae9932c0e5"

        class FakeProvider:
            calls = 0

            def chat(self, messages, model):
                self.calls += 1
                self.messages = messages
                return SimpleNamespace(
                    provider="gemini",
                    model=model,
                    content="Mocked Core Chat response",
                )

        provider = FakeProvider()

        class FakeRouter:
            def fallback_routes(self, request):
                return [SimpleNamespace(
                    provider="gemini",
                    model="mock-gemini",
                    reason="test provider",
                )]

        payload = {
            "prompt": "Summarize my project",
            "request_id": request_id,
            "project_name": "Chat project A",
            "preferred_provider": "gemini",
            "preferred_model": "mock-gemini",
            "allow_cloud_fallback": False,
        }
        with patch("rhm.core.chat.ModelRouter", return_value=FakeRouter()), patch(
            "rhm.core.chat.build_provider", return_value=provider
        ):
            response = self.client.post(
                f"/conversations/{conversation['id']}/messages",
                headers=headers,
                json=payload,
            )
            self.assertEqual(response.status_code, 200)
            turn = response.json()
            self.assertEqual(turn["user_message"]["content"], payload["prompt"])
            self.assertEqual(
                turn["assistant_message"]["content"],
                "Mocked Core Chat response",
            )
            self.assertEqual(turn["assistant_message"]["provider"], "gemini")
            self.assertFalse(turn["replayed"])
            self.assertEqual(provider.calls, 1)

            replay = self.client.post(
                f"/api/v1/conversations/{conversation['id']}/messages",
                headers=headers,
                json=payload,
            )
            self.assertEqual(replay.status_code, 200)
            self.assertTrue(replay.json()["replayed"])
            self.assertEqual(provider.calls, 1)

            conflict_payload = dict(payload, prompt="Different prompt")
            conflict = self.client.post(
                f"/conversations/{conversation['id']}/messages",
                headers=headers,
                json=conflict_payload,
            )
            self.assertEqual(conflict.status_code, 409)

            changed_scope = dict(
                payload,
                request_id="ff953e43-21a0-405a-8c5e-a810d34a6e0d",
                project_name="Chat project B",
                prompt="Try another project",
            )
            scope_conflict = self.client.post(
                f"/conversations/{conversation['id']}/messages",
                headers=headers,
                json=changed_scope,
            )
            self.assertEqual(scope_conflict.status_code, 409)

        page = self.client.get(
            f"/conversations/{conversation['id']}/messages",
            headers=headers,
        )
        self.assertEqual(page.status_code, 200)
        self.assertEqual(
            [item["role"] for item in page.json()["items"]],
            ["user", "assistant"],
        )

    def test_chat_stream_emits_deltas_then_persisted_turn_and_requires_auth(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        conversation = self.client.post(
            "/conversations", headers=headers, json={"title": "Streaming"}
        ).json()
        url = f"/conversations/{conversation['id']}/messages/stream"
        payload = {
            "prompt": "Stream this response",
            "request_id": "a36b0082-dcb2-4bf4-9760-8ba8c7c9e08d",
            "preferred_provider": "gemini",
            "preferred_model": "mock-gemini",
        }

        denied = self.client.post(url, json=payload)
        self.assertEqual(denied.status_code, 401)

        class FakeProvider:
            def stream_chat(self, messages, model, *, cancellation=None):
                yield "Hello "
                yield "from "
                yield "RHM"

        class FakeRouter:
            def fallback_routes(self, request):
                return [SimpleNamespace(
                    provider="gemini",
                    model="mock-gemini",
                    reason="test provider",
                )]

        with patch("rhm.core.chat.ModelRouter", return_value=FakeRouter()), patch(
            "rhm.core.chat.build_provider", return_value=FakeProvider()
        ):
            response = self.client.post(url, headers=headers, json=payload)

        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.headers["content-type"].startswith("text/event-stream"))
        self.assertEqual(response.text.count("event: delta"), 3)
        self.assertIn("event: done", response.text)
        self.assertIn('"content":"Hello from RHM"', response.text)
        self.assertIn('"replayed":false', response.text)

        history = self.client.get(
            f"/conversations/{conversation['id']}/messages",
            headers=headers,
        )
        self.assertEqual(
            [item["role"] for item in history.json()["items"]],
            ["user", "assistant"],
        )

    def test_chat_stream_exposes_safe_provider_authentication_failure(self):
        from rhm.core.providers import ProviderError

        store = self.app.state.core_store
        store.configure_cloud_providers({"gemini": "test-key-value-123"})
        headers = {"Authorization": f"Bearer {TOKEN}"}
        conversation = self.client.post(
            "/conversations", headers=headers, json={"title": "Provider error"}
        ).json()

        class FakeProvider:
            def stream_chat(self, messages, model, *, cancellation=None):
                raise ProviderError("gemini", "authentication_or_permission", 401)

        class FakeRouter:
            def fallback_routes(self, request):
                return [SimpleNamespace(
                    provider="gemini",
                    model="mock-gemini",
                    reason="test provider",
                )]

        with patch("rhm.core.chat.ModelRouter", return_value=FakeRouter()), patch(
            "rhm.core.chat.build_provider", return_value=FakeProvider()
        ):
            response = self.client.post(
                f"/conversations/{conversation['id']}/messages/stream",
                headers=headers,
                json={
                    "prompt": "Check provider error reporting",
                    "request_id": "d231c0cc-10db-4ac6-aac0-3bfc72a35912",
                    "preferred_provider": "gemini",
                    "preferred_model": "mock-gemini",
                },
            )

        self.assertEqual(response.status_code, 200)
        self.assertIn("event: error", response.text)
        self.assertIn(
            "مفتاح API غير صالح أو لا يملك صلاحية استخدام النموذج.",
            response.text,
        )
        self.assertNotIn("test-provider-secret", response.text)

    def test_chat_stream_preserves_provider_category_after_partial_output(self):
        from rhm.core.providers import ProviderError

        headers = {"Authorization": f"Bearer {TOKEN}"}
        conversation = self.client.post(
            "/conversations", headers=headers, json={"title": "Partial provider error"}
        ).json()

        class FakeProvider:
            def stream_chat(self, messages, model, *, cancellation=None):
                yield "partial"
                raise ProviderError("gemini", "timeout")

        class FakeRouter:
            def fallback_routes(self, request):
                return [SimpleNamespace(
                    provider="gemini",
                    model="mock-gemini",
                    reason="test provider",
                )]

        with patch("rhm.core.chat.ModelRouter", return_value=FakeRouter()), patch(
            "rhm.core.chat.build_provider", return_value=FakeProvider()
        ):
            response = self.client.post(
                f"/conversations/{conversation['id']}/messages/stream",
                headers=headers,
                json={
                    "prompt": "Check partial provider error reporting",
                    "request_id": "a03e4fab-9ddb-4efb-890b-0c92b88ed186",
                    "preferred_provider": "gemini",
                    "preferred_model": "mock-gemini",
                },
            )

        self.assertEqual(response.status_code, 200)
        self.assertIn('"delta":"partial"', response.text)
        self.assertIn("event: error", response.text)
        self.assertIn("انتهت مهلة المزوّد قبل إكمال الرد.", response.text)
        self.assertNotIn("Model gateway failed", response.text)

    def test_chat_error_categories_are_safe_and_actionable(self):
        from fastapi import HTTPException

        from rhm_android_server import _chat_http_error

        expected = {
            "authentication_or_permission": "مفتاح API غير صالح",
            "rate_limited": "حد الاستخدام أو معدل الطلبات",
            "insufficient_balance": "رصيد كافٍ",
            "timeout": "انتهت مهلة المزوّد",
            "network_error": "تعذر الاتصال بالمزوّد",
            "provider_server_error": "عطلاً مؤقتاً",
            "invalid_response": "استجابة غير متوافقة",
            "configuration": "تهيئة المزوّد",
            "request_error": "رفض المزوّد طلب الدردشة",
            "no_route": "لم يتم العثور على مزوّد",
        }
        for category, detail_fragment in expected.items():
            with self.subTest(category=category):
                error = _chat_http_error(
                    RuntimeError(
                        f"Model gateway failed for gemini. Last failure category: {category}"
                    )
                )
                self.assertIsInstance(error, HTTPException)
                self.assertEqual(error.status_code, 502)
                self.assertIn(detail_fragment, error.detail)
                self.assertNotIn("api_key", error.detail)

        generic = _chat_http_error(RuntimeError("internal detail with secret value"))
        self.assertEqual(generic.detail, "Cloud AI provider request failed")

    def test_embedded_provider_catalog_is_cloud_only_and_credentials_are_not_returned(self):
        providers = self.app.state.core_store.list_providers()
        self.assertEqual(
            {item["provider"] for item in providers},
            {"gemini", "deepseek", "openai"},
        )
        for provider in providers:
            self.assertEqual(
                provider["adapter"]["protocol"],
                "openai_compatible_chat_completions",
            )
            self.assertEqual(
                provider["adapter"]["capability_scope"],
                "android_adapter_contract_not_vendor_model_claim",
            )
            self.assertEqual(provider["model_catalog"], [])
            self.assertNotIn("api_key", provider)
        store = self.app.state.core_store
        with self.assertRaises(ValueError):
            store.configure_cloud_providers({"ollama": "not-allowed"})
        with self.assertRaises(ValueError):
            store.configure_cloud_providers({"openai": "short"})
        configured = store.configure_cloud_providers({"openai": "test-key-value-123"})
        self.assertEqual(configured, {"openai": True})
        cleared = store.configure_cloud_providers({"openai": ""})
        self.assertEqual(cleared, {"openai": False})


    def test_cloud_credential_bridge_requires_running_server_and_never_returns_keys(self):
        original = _RUNTIME.store
        _RUNTIME.store = self.app.state.core_store
        secret = "test-openai-key-123"
        try:
            result = configure_cloud_providers_json(
                __import__("json").dumps({"openai": secret})
            )
            self.assertEqual(__import__("json").loads(result), {"openai": True})
            self.assertNotIn(secret, result)
            with self.assertRaises(ValueError):
                configure_cloud_providers_json('{"ollama":"no"}')
            with self.assertRaises(ValueError):
                configure_cloud_providers_json("not-json")
        finally:
            self.app.state.core_store.configure_cloud_providers({
                "gemini": "",
                "deepseek": "",
                "openai": "",
            })
            _RUNTIME.store = original

    def test_embedded_server_stop_closes_store_even_after_worker_exited(self):
        class FakeStore:
            closed = False

            def close(self):
                self.closed = True

        server = _EmbeddedServer()
        fake_store = FakeStore()
        server.store = fake_store
        server.server = None
        server.thread = None
        status = server.stop()
        self.assertEqual(status["status"], "stopped")
        self.assertTrue(fake_store.closed)
        self.assertIsNone(server.store)


    def test_embedded_server_restart_closes_store_left_by_dead_worker(self):
        class FakeStore:
            schema_revision = "0010_android_conversation_turn_leases"
            closed = False

            def close(self):
                self.closed = True

        class FakeServer:
            started = True
            servers = []

        class FakeThread:
            def __init__(self, *args, **kwargs):
                self.started = False

            def start(self):
                self.started = True

            def is_alive(self):
                return self.started

        previous_store = FakeStore()
        replacement_store = FakeStore()
        replacement_store.closed = False
        server = _EmbeddedServer()
        server.store = previous_store
        server.thread = None
        server.server = None

        fake_app = SimpleNamespace(
            state=SimpleNamespace(core_store=replacement_store)
        )
        with patch("rhm_android_server.create_app", return_value=fake_app), patch(
            "rhm_android_server.uvicorn.Config"
        ), patch(
            "rhm_android_server.uvicorn.Server", return_value=FakeServer()
        ), patch(
            "rhm_android_server.threading.Thread", FakeThread
        ):
            status = server.start(
                "unused.sqlite",
                TOKEN,
                self.migrations_path,
                port=8765,
            )

        self.assertTrue(previous_store.closed)
        self.assertIs(server.store, replacement_store)
        self.assertEqual(status["status"], "running")
        self.assertFalse(replacement_store.closed)


    def test_unexpected_server_worker_exit_closes_store_and_detaches_runtime(self):
        import threading

        class FakeStore:
            closed = False

            def close(self):
                self.closed = True

        class FakeServer:
            def run(self):
                raise RuntimeError("private provider diagnostic must not escape")

        store = FakeStore()
        fake_server = FakeServer()
        runtime = _EmbeddedServer()
        runtime.store = store
        runtime.server = fake_server
        runtime.thread = threading.current_thread()

        runtime._run(fake_server)

        self.assertTrue(store.closed)
        self.assertIsNone(runtime.store)
        self.assertIsNone(runtime.server)
        self.assertIsNone(runtime.thread)
        self.assertEqual(runtime.failure_code, "RuntimeError")

    def test_non_loopback_peer_is_denied(self):
        remote_client = TestClient(
            self.app,
            base_url="http://127.0.0.1",
            client=("10.0.0.9", 43122),
        )
        try:
            response = remote_client.get("/health")
            self.assertEqual(response.status_code, 403)
        finally:
            remote_client.close()


    def test_interrupted_application_restore_rolls_back_file_tree_when_db_is_old(self):
        import os

        database_path = self.app.state.core_store.database_path
        file_root = Path(database_path).parent / "rhm_files"
        file_root.mkdir(mode=0o700, exist_ok=True)
        (file_root / "old-file").write_bytes(b"previous files")
        staging = file_root.parent / ".rhm_files.restore-test.staging"
        previous = file_root.parent / ".rhm_files.restore-test.previous"
        database = Path(database_path)
        rollback = database.with_name(f".{database.name}.test.rollback")
        export_database_snapshot(database_path, rollback)
        staging.mkdir()
        (staging / "new-file").write_bytes(b"new files")
        os.replace(file_root, previous)
        os.replace(staging, file_root)
        journal = database.with_name(f".{database.name}.app-restore-journal.json")
        _write_application_restore_journal(
            journal,
            {
                "version": 1,
                "target_database_sha256": "a" * 64,
                "had_previous_files": True,
                "staging_name": staging.name,
                "previous_files_name": previous.name,
                "rollback_snapshot_name": rollback.name,
            },
        )

        self.assertTrue(journal.is_file(), f"journal was not created at {journal}")
        expected_journal = Path(database_path).resolve().with_name(
            f".{Path(database_path).name}.app-restore-journal.json"
        )
        self.assertEqual(journal.resolve(), expected_journal.resolve())

        recovered = recover_interrupted_application_restore(database_path, file_root)

        self.assertTrue(recovered, f"recovery did not find journal at {expected_journal}")
        self.assertEqual((file_root / "old-file").read_bytes(), b"previous files")
        self.assertFalse((file_root / "new-file").exists())
        self.assertFalse(journal.exists())
        self.assertFalse(rollback.exists())

    def test_interrupted_application_restore_keeps_new_data_when_db_commit_completed(self):
        import json
        import os

        headers = {"Authorization": f"Bearer {TOKEN}"}
        self.client.post(
            "/projects",
            headers=headers,
            json={"name": "Committed restore target"},
        )
        database_path = self.app.state.core_store.database_path
        file_root = Path(database_path).parent / "rhm_files"
        file_root.mkdir(mode=0o700, exist_ok=True)
        (file_root / "old-file").write_bytes(b"previous files")
        target_snapshot = Path(self.temp_dir.name) / "target.sqlite"
        target_metadata = json.loads(
            export_database_snapshot(database_path, str(target_snapshot))
        )
        staging = file_root.parent / ".rhm_files.restore-new.staging"
        previous = file_root.parent / ".rhm_files.restore-new.previous"
        database = Path(database_path)
        rollback = database.with_name(f".{database.name}.restore.rollback")
        export_database_snapshot(database_path, rollback)
        staging.mkdir()
        (staging / "new-file").write_bytes(b"new files")
        os.replace(file_root, previous)
        os.replace(staging, file_root)

        # Simulate the database atomic replacement completing before journal cleanup.
        self.app.state.core_store.close()
        restore_database_snapshot(target_snapshot, database_path)
        journal = database.with_name(f".{database.name}.app-restore-journal.json")
        _write_application_restore_journal(
            journal,
            {
                "version": 1,
                "target_database_sha256": target_metadata["sha256"],
                "had_previous_files": True,
                "staging_name": staging.name,
                "previous_files_name": previous.name,
                "rollback_snapshot_name": rollback.name,
            },
        )

        recovered = recover_interrupted_application_restore(database_path, file_root)

        self.assertTrue(recovered)
        self.assertEqual((file_root / "new-file").read_bytes(), b"new files")
        self.assertTrue((previous / "old-file").is_file())
        self.assertFalse(journal.exists())
        self.assertFalse(rollback.exists())
        self.app.state.core_store.initialize()

    def test_legacy_0009_application_backup_restores_and_migrates_to_0010(self):
        from alembic import command
        from alembic.config import Config
        import json
        import sqlite3
        import uuid
        from datetime import datetime, timezone

        store = self.app.state.core_store
        project = store.create_project("Legacy backup project")
        conversation = store.create_conversation("Legacy backup conversation")
        conversation_id = uuid.UUID(conversation["id"])
        message_id = uuid.uuid4()
        database_path = store.database_path
        files_path = Path(database_path).parent / "rhm_files"

        with store.session() as db:
            from rhm.models.conversation import ConversationMessage

            db.add(
                ConversationMessage(
                    id=message_id,
                    conversation_id=conversation_id,
                    role="user",
                    content="Preserve this message across a legacy backup restore.",
                    created_at=datetime.now(timezone.utc),
                )
            )
            db.commit()

        # Build a genuine previous-release snapshot from the current populated DB.
        store.close()
        legacy_database = Path(self.temp_dir.name) / "legacy-0009.sqlite"
        source = sqlite3.connect(database_path)
        target = sqlite3.connect(legacy_database)
        try:
            source.backup(target)
        finally:
            target.close()
            source.close()

        config = Config()
        config.set_main_option("script_location", self.migrations_path)
        config.set_main_option(
            "sqlalchemy.url",
            "sqlite:///" + legacy_database.as_posix(),
        )
        command.downgrade(config, "0009_android_agent_action_authorizations")

        with sqlite3.connect(legacy_database) as connection:
            self.assertEqual(
                connection.execute(
                    "SELECT version_num FROM alembic_version"
                ).fetchone()[0],
                "0009_android_agent_action_authorizations",
            )
            legacy_columns = {
                row[1] for row in connection.execute("PRAGMA table_info(conversations)")
            }
            self.assertNotIn("active_turn_lease_id", legacy_columns)

        legacy_files = Path(self.temp_dir.name) / "legacy-files"
        legacy_files.mkdir(mode=0o700)
        archive_path = Path(self.temp_dir.name) / "legacy-0009.rhmbak-bundle"
        metadata = json.loads(
            export_application_backup(
                legacy_database,
                legacy_files,
                archive_path,
            )
        )
        self.assertEqual(
            metadata["schema_revision"],
            "0009_android_agent_action_authorizations",
        )

        restored = json.loads(
            restore_application_backup(
                archive_path,
                database_path,
                files_path,
            )
        )
        self.assertTrue(restored["restored"])
        self.assertEqual(
            restored["schema_revision"],
            "0009_android_agent_action_authorizations",
        )

        # The normal Android startup migration path upgrades the restored backup.
        store.initialize()
        self.assertEqual(
            store.schema_revision,
            "0010_android_conversation_turn_leases",
        )
        self.assertIn(
            project["name"],
            {item["name"] for item in store.list_projects()},
        )
        with sqlite3.connect(database_path) as connection:
            self.assertEqual(
                connection.execute(
                    "SELECT content FROM conversation_messages WHERE id = ?",
                    (message_id.hex,),
                ).fetchone()[0],
                "Preserve this message across a legacy backup restore.",
            )
            upgraded_columns = {
                row[1] for row in connection.execute("PRAGMA table_info(conversations)")
            }
            self.assertTrue(
                {
                    "active_turn_lease_id",
                    "active_turn_request_id",
                    "active_turn_request_hash",
                    "active_turn_lease_expires_at",
                }.issubset(upgraded_columns)
            )
            self.assertEqual(
                connection.execute(
                    "SELECT version_num FROM alembic_version"
                ).fetchone()[0],
                "0010_android_conversation_turn_leases",
            )

    def test_complete_application_backup_restores_sqlite_and_local_file_blobs(self):
        import json
        import uuid

        headers = {"Authorization": f"Bearer {TOKEN}"}
        uploaded = self.client.post(
            "/files",
            headers={
                **headers,
                "content-type": "text/plain",
                "x-rhm-file-name": "notes.md",
            },
            content=b"Original local file content.",
        )
        self.assertEqual(uploaded.status_code, 200)
        original_file_id = uuid.UUID(uploaded.json()["file_id"])
        database_path = self.app.state.core_store.database_path
        files_path = str(Path(database_path).parent / "rhm_files")
        archive_path = str(Path(self.temp_dir.name) / "complete-backup.bundle")

        metadata = json.loads(
            export_application_backup(database_path, files_path, archive_path)
        )
        self.assertEqual(metadata["file_count"], 1)
        self.assertGreater(metadata["size"], metadata["database_size"])
        self.assertEqual(len(metadata["sha256"]), 64)

        deleted = self.client.request(
            "DELETE",
            f"/files/{original_file_id}",
            headers=headers,
            json={"confirm": True},
        )
        self.assertEqual(deleted.status_code, 200)
        self.assertEqual(
            self.client.get(f"/files/{original_file_id}", headers=headers).status_code,
            404,
        )

        # Restore the whole bundle; both SQLite metadata and the file blob return.
        restored = json.loads(
            restore_application_backup(archive_path, database_path, files_path)
        )
        self.assertTrue(restored["restored"])
        self.assertEqual(restored["file_count"], 1)
        self.app.state.core_store.close()
        self.app.state.core_store.initialize()

        file_path, file_metadata = self.app.state.local_file_store.open_path(
            original_file_id,
        )
        self.assertEqual(file_metadata["name"], "notes.md")
        self.assertEqual(file_path.read_bytes(), b"Original local file content.")

    def test_schema_0010_backup_requires_one_use_agent_action_authorizations(self):
        import sqlite3

        database_path = self.app.state.core_store.database_path
        snapshot_path = Path(self.temp_dir.name) / "missing-agent-authorizations.sqlite"
        export_database_snapshot(database_path, snapshot_path)

        # Keep the 0009 Alembic revision but remove a mandatory 0009 table.
        # The backup validator must reject this internally inconsistent snapshot.
        connection = sqlite3.connect(snapshot_path)
        try:
            connection.execute("DROP TABLE agent_action_authorizations")
            connection.commit()
        finally:
            connection.close()

        with self.assertRaisesRegex(ValueError, "missing required RHM tables"):
            _inspect_database_snapshot(snapshot_path)

    def test_schema_0010_backup_rejects_missing_conversation_lease_columns(self):
        import sqlite3

        database_path = self.app.state.core_store.database_path
        snapshot_path = Path(self.temp_dir.name) / "missing-conversation-lease-column.sqlite"
        export_database_snapshot(database_path, snapshot_path)
        with sqlite3.connect(snapshot_path) as connection:
            connection.execute("ALTER TABLE conversations DROP COLUMN active_turn_request_hash")
            connection.commit()

        with self.assertRaisesRegex(ValueError, "missing required RHM conversation columns"):
            _inspect_database_snapshot(snapshot_path)

    def test_application_backup_preflight_rejects_zip_bombs_and_compression(self):
        import zipfile

        compressed_database = zipfile.ZipInfo("database.sqlite")
        compressed_database.file_size = 1024
        compressed_database.compress_size = 16
        compressed_database.compress_type = zipfile.ZIP_DEFLATED
        manifest = zipfile.ZipInfo("manifest.json")
        manifest.file_size = 64
        manifest.compress_size = 64
        manifest.compress_type = zipfile.ZIP_STORED
        with self.assertRaisesRegex(ValueError, "compression format"):
            _preflight_application_backup_entries(
                [compressed_database, manifest]
            )

        entries = []
        for name, size in [
            ("database.sqlite", 128 * 1024 * 1024),
            ("manifest.json", 2 * 1024 * 1024),
        ]:
            info = zipfile.ZipInfo(name)
            info.file_size = size
            info.compress_size = size
            info.compress_type = zipfile.ZIP_STORED
            entries.append(info)
        for index in range(13):
            info = zipfile.ZipInfo(f"files/{index:032x}")
            info.file_size = 10 * 1024 * 1024
            info.compress_size = info.file_size
            info.compress_type = zipfile.ZIP_STORED
            entries.append(info)

        with self.assertRaisesRegex(ValueError, "aggregate size limit"):
            _preflight_application_backup_entries(entries)

    def test_complete_application_backup_rejects_missing_or_tampered_file_blobs(self):
        import zipfile

        headers = {"Authorization": f"Bearer {TOKEN}"}
        uploaded = self.client.post(
            "/files",
            headers={
                **headers,
                "content-type": "text/plain",
                "x-rhm-file-name": "safe.txt",
            },
            content=b"Safe file.",
        )
        self.assertEqual(uploaded.status_code, 200)
        database_path = self.app.state.core_store.database_path
        files_path = str(Path(database_path).parent / "rhm_files")
        archive_path = Path(self.temp_dir.name) / "complete-backup.bundle"
        export_application_backup(database_path, files_path, archive_path)

        with zipfile.ZipFile(archive_path, "r") as source:
            names = source.namelist()
            entries = {name: source.read(name) for name in names}
        file_entry = next(name for name in names if name.startswith("files/"))
        entries[file_entry] = b"tampered local file"

        tampered_path = Path(self.temp_dir.name) / "tampered-backup.bundle"
        with zipfile.ZipFile(tampered_path, "w", compression=zipfile.ZIP_STORED) as target:
            for name, data in entries.items():
                target.writestr(name, data)

        before_files = self.app.state.local_file_store.list()
        with self.assertRaises(ValueError):
            restore_application_backup(
                tampered_path,
                database_path,
                files_path,
            )
        after_files = self.app.state.local_file_store.list()
        self.assertEqual(
            [item["file_id"] for item in before_files],
            [item["file_id"] for item in after_files],
        )
        self.assertEqual(
            self.client.get(
                f"/files/{uploaded.json()['file_id']}/content",
                headers=headers,
            ).content,
            b"Safe file.",
        )

    def test_local_file_upload_list_download_and_confirmed_delete(self):
        import uuid

        headers = {"Authorization": f"Bearer {TOKEN}"}
        project = self.client.post(
            "/projects",
            headers=headers,
            json={"name": "File project"},
        )
        self.assertEqual(project.status_code, 200)
        project_id = project.json()["id"]
        payload = b"%PDF-1.7\nRHM local document fixture\n"

        uploaded = self.client.post(
            "/files",
            headers={
                **headers,
                "content-type": "application/pdf",
                "x-rhm-file-name": "research-notes.pdf",
                "x-rhm-project-id": project_id,
            },
            content=payload,
        )
        self.assertEqual(uploaded.status_code, 200)
        record = uploaded.json()
        file_id = record["file_id"]
        self.assertEqual(record["name"], "research-notes.pdf")
        self.assertEqual(record["media_type"], "application/pdf")
        self.assertEqual(record["size_bytes"], len(payload))
        self.assertEqual(len(record["sha256"]), 64)
        self.assertNotIn("storage_key", record)

        listed = self.client.get(
            f"/files?project_id={project_id}",
            headers=headers,
        )
        self.assertEqual(listed.status_code, 200)
        self.assertEqual([item["file_id"] for item in listed.json()], [file_id])

        downloaded = self.client.get(
            f"/files/{file_id}/content",
            headers=headers,
        )
        self.assertEqual(downloaded.status_code, 200)
        self.assertEqual(downloaded.content, payload)
        self.assertEqual(downloaded.headers["content-type"], "application/pdf")

        self.assertIsNone(
            self.app.state.local_file_store.get(
                uuid.UUID(file_id),
                owner_id="another-owner",
            )
        )

        rejected = self.client.request(
            "DELETE",
            f"/files/{file_id}",
            headers=headers,
            json={"confirm": False},
        )
        self.assertEqual(rejected.status_code, 400)

        deleted = self.client.request(
            "DELETE",
            f"/files/{file_id}",
            headers=headers,
            json={"confirm": True},
        )
        self.assertEqual(deleted.status_code, 200)
        self.assertTrue(deleted.json()["deleted"])
        self.assertEqual(
            self.client.get(
                f"/files/{file_id}/content",
                headers=headers,
            ).status_code,
            404,
        )

    def test_local_files_reject_wrong_signatures_paths_and_active_content(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        wrong_signature = self.client.post(
            "/files",
            headers={
                **headers,
                "content-type": "application/pdf",
                "x-rhm-file-name": "fake.pdf",
            },
            content=b"<html><script>alert(1)</script></html>",
        )
        self.assertEqual(wrong_signature.status_code, 422)

        wrong_extension = self.client.post(
            "/files",
            headers={
                **headers,
                "content-type": "image/png",
                "x-rhm-file-name": "image.svg",
            },
            content=b"\x89PNG\r\n\x1a\n" + b"safe-bytes",
        )
        self.assertEqual(wrong_extension.status_code, 422)

        path_traversal = self.client.post(
            "/files",
            headers={
                **headers,
                "content-type": "text/plain",
                "x-rhm-file-name": "../escape.txt",
            },
            content=b"plain text",
        )
        self.assertEqual(path_traversal.status_code, 422)

        active_text = self.client.post(
            "/files",
            headers={
                **headers,
                "content-type": "text/plain",
                "x-rhm-file-name": "active.txt",
            },
            content=b"<!DOCTYPE html><script>alert(1)</script>",
        )
        self.assertEqual(active_text.status_code, 422)

        unsupported = self.client.post(
            "/files",
            headers={
                **headers,
                "content-type": "application/x-msdownload",
                "x-rhm-file-name": "program.exe",
            },
            content=b"MZ\x00\x00",
        )
        self.assertEqual(unsupported.status_code, 415)

        too_large = self.client.post(
            "/files",
            headers={
                **headers,
                "content-type": "text/plain",
                "x-rhm-file-name": "large.txt",
            },
            content=b"x" * (10 * 1024 * 1024 + 1),
        )
        self.assertEqual(too_large.status_code, 413)

        self.assertEqual(self.client.get("/files").status_code, 401)

    def test_project_context_route_uses_core_context_compiler(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        project = self.client.post(
            "/api/v1/projects",
            headers=headers,
            json={"name": "Context project", "description": "Project details"},
        ).json()
        self.client.post(
            "/api/v1/tasks",
            headers=headers,
            json={"title": "Open task", "project_name": "Context project"},
        )
        self.client.post(
            "/api/v1/memories",
            headers=headers,
            json={
                "content": "Context memory",
                "kind": "fact",
                "project_name": "Context project",
            },
        )

        response = self.client.get(
            "/projects/Context%20project/context",
            headers=headers,
        )
        self.assertEqual(response.status_code, 200)
        payload = response.json()
        self.assertEqual(payload["project"]["id"], project["id"])
        self.assertEqual(payload["project"]["name"], "Context project")
        self.assertEqual(payload["open_tasks"][0]["title"], "Open task")
        self.assertEqual(payload["memories"][0]["content"], "Context memory")

    def test_project_context_route_requires_auth_and_returns_not_found(self):
        self.assertEqual(
            self.client.get("/projects/Context%20project/context").status_code,
            401,
        )
        response = self.client.get(
            "/projects/missing/context",
            headers={"Authorization": f"Bearer {TOKEN}"},
        )
        self.assertEqual(response.status_code, 404)

    def test_task_patch_updates_fields_audits_and_can_clear_description(self):
        from uuid import UUID

        from sqlalchemy import select
        from rhm.models.audit import Event

        headers = {"Authorization": f"Bearer {TOKEN}"}
        created = self.client.post(
            "/api/v1/tasks",
            headers=headers,
            json={
                "title": "Initial task",
                "description": "Remove this description",
                "priority": "normal",
            },
        )
        self.assertEqual(created.status_code, 200)
        task_id = created.json()["id"]

        updated = self.client.patch(
            f"/tasks/{task_id}",
            headers=headers,
            json={
                "status": "in_progress",
                "priority": "high",
                "description": None,
            },
        )
        self.assertEqual(updated.status_code, 200)
        self.assertEqual(updated.json()["status"], "in_progress")
        self.assertEqual(updated.json()["priority"], "high")
        self.assertEqual(updated.json()["title"], "Initial task")
        self.assertIsNone(updated.json()["description"])

        with self.app.state.core_store.session() as db:
            event = db.scalar(
                select(Event).where(
                    Event.entity_id == UUID(task_id),
                    Event.action == "task.updated",
                )
            )
            self.assertIsNotNone(event)
            self.assertEqual(
                event.payload["changed_fields"],
                ["description", "priority", "status"],
            )

    def test_activity_feed_is_filtered_paginated_and_redacts_private_payload(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        project = self.client.post(
            "/projects",
            headers=headers,
            json={"name": "Activity project"},
        )
        self.assertEqual(project.status_code, 200)
        project_id = project.json()["id"]

        renamed = self.client.patch(
            f"/projects/{project_id}",
            headers=headers,
            json={"name": "Activity project renamed"},
        )
        self.assertEqual(renamed.status_code, 200)

        task = self.client.post(
            "/tasks",
            headers=headers,
            json={"title": "Private task title"},
        )
        self.assertEqual(task.status_code, 200)
        task_id = task.json()["id"]
        updated = self.client.patch(
            f"/tasks/{task_id}",
            headers=headers,
            json={"status": "done", "description": "Private description"},
        )
        self.assertEqual(updated.status_code, 200)

        response = self.client.get(
            "/api/v1/activity?event_type=project&limit=10",
            headers=headers,
        )
        self.assertEqual(response.status_code, 200)
        events = response.json()
        # Creating and renaming a project are separate valid activity events.
        self.assertEqual(
            {event["action"] for event in events},
            {"project.created", "project.updated"},
        )
        updated_events = [
            event for event in events if event["action"] == "project.updated"
        ]
        self.assertEqual(len(updated_events), 1)
        self.assertEqual(
            updated_events[0]["payload"]["changed_fields"],
            ["name"],
        )
        self.assertNotIn("Private task title", str(events))
        self.assertNotIn("Private description", str(events))

        unauthenticated = self.client.get("/activity")
        self.assertEqual(unauthenticated.status_code, 401)

        invalid_limit = self.client.get(
            "/activity?limit=1000",
            headers=headers,
        )
        self.assertEqual(invalid_limit.status_code, 422)

    def test_read_only_agent_run_requires_confirmation_and_uses_only_project_context(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        project = self.client.post(
            "/projects",
            headers=headers,
            json={"name": "Read-only execution project", "description": "Project context fixture."},
        )
        self.assertEqual(project.status_code, 200)
        project_id = project.json()["id"]

        profile = self.client.post(
            "/agents",
            headers=headers,
            json={
                "name": "Read-only Project Analyst",
                "role": "project_analyst",
                "instructions": "Summarize the authorized project context.",
                "description": "Read-only project context analysis.",
                "capabilities": ["project.read"],
                "allowed_tools": ["project.context"],
                "provider": None,
                "model": None,
                "max_steps": 3,
                "timeout_seconds": 120,
                "max_delegation_depth": 0,
            },
        )
        self.assertEqual(profile.status_code, 200)
        agent_id = profile.json()["agent_id"]

        grant = self.client.post(
            f"/agents/{agent_id}/projects/{project_id}/grant",
            headers=headers,
            json={
                "confirm": True,
                "capabilities": ["project.read"],
                "allowed_tools": ["project.context"],
            },
        )
        self.assertEqual(grant.status_code, 200)

        planned = self.client.post(
            "/agent-runs",
            headers=headers,
            json={
                "agent_id": agent_id,
                "project_id": project_id,
                "title": "Summarize this project",
                "prompt": "Summarize the project's current goals and open work.",
            },
        )
        self.assertEqual(planned.status_code, 200)
        run_id = planned.json()["run_id"]

        not_confirmed = self.client.post(
            f"/agent-runs/{run_id}/execute",
            headers=headers,
            json={"confirm": False},
        )
        self.assertEqual(not_confirmed.status_code, 409)
        still_planned = self.client.get(
            f"/agent-runs/{run_id}",
            headers=headers,
        )
        self.assertEqual(still_planned.json()["status"], "planned")

        with patch(
            "rhm_android_agent_executor.ChatService._generate",
            return_value=SimpleNamespace(content="The project goals and open work are summarized."),
        ):
            executed = self.client.post(
                f"/agent-runs/{run_id}/execute",
                headers=headers,
                json={"confirm": True},
            )

        self.assertEqual(executed.status_code, 200, executed.text)
        self.assertEqual(executed.json()["status"], "completed")
        self.assertEqual(
            executed.json()["execution_mode"],
            "read_only_project_context_v1",
        )
        self.assertIn("project goals", executed.json()["result"])
        self.assertTrue(executed.json()["execution_enabled"])
        self.assertFalse(executed.json()["can_execute"])

    def test_agent_profiles_project_grants_planned_runs_and_approvals_are_durable(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        project = self.client.post(
            "/projects",
            headers=headers,
            json={"name": "Agent project"},
        )
        self.assertEqual(project.status_code, 200)
        project_id = project.json()["id"]

        profile_response = self.client.post(
            "/agents",
            headers=headers,
            json={
                "name": "Research Planner",
                "role": "research_planner",
                "instructions": "Plan research and summarize approved local context.",
                "description": "Plans work without executing external tools.",
                "capabilities": ["project.read"],
                "allowed_tools": ["project.context"],
                "max_steps": 8,
                "timeout_seconds": 120,
                "max_delegation_depth": 0,
            },
        )
        self.assertEqual(profile_response.status_code, 200)
        profile = profile_response.json()
        agent_id = profile["agent_id"]
        self.assertTrue(profile["enabled"])

        ungranted_run = self.client.post(
            "/agent-runs",
            headers=headers,
            json={
                "agent_id": agent_id,
                "project_id": project_id,
                "title": "Unapproved plan",
                "prompt": "Read the project context.",
            },
        )
        self.assertEqual(ungranted_run.status_code, 422)

        grant = self.client.post(
            f"/agents/{agent_id}/projects/{project_id}/grant",
            headers=headers,
            json={
                "confirm": True,
                "capabilities": ["project.read"],
                "allowed_tools": ["project.context"],
            },
        )
        self.assertEqual(grant.status_code, 200)
        self.assertEqual(grant.json()["allowed_tools"], ["project.context"])

        run_response = self.client.post(
            "/agent-runs",
            headers=headers,
            json={
                "agent_id": agent_id,
                "project_id": project_id,
                "title": "Review project context",
                "prompt": "Read the project context and prepare a plan.",
            },
        )
        self.assertEqual(run_response.status_code, 200)
        run = run_response.json()
        run_id = run["run_id"]
        self.assertEqual(run["status"], "planned")
        self.assertTrue(run["execution_enabled"])
        self.assertEqual(run["execution_mode"], "read_only_project_context_v1")
        self.assertTrue(run["can_execute"])

        approval_response = self.client.post(
            "/agent-approvals",
            headers=headers,
            json={
                "run_id": run_id,
                "summary": "Read the current project summary.",
                "operation_name": "project.context",
                "operation_arguments": {"project_id": project_id},
                "requested_capabilities": ["project.read"],
                "requested_tools": ["project.context"],
            },
        )
        self.assertEqual(approval_response.status_code, 200)
        approval = approval_response.json()
        approval_id = approval["approval_id"]
        self.assertEqual(approval["status"], "pending")
        self.assertFalse(approval["execution_enabled"])
        self.assertEqual(approval["operation_arguments"]["project_id"], project_id)

        pending = self.client.get(
            "/agent-approvals?status=pending",
            headers=headers,
        )
        self.assertEqual(pending.status_code, 200)
        self.assertEqual([item["approval_id"] for item in pending.json()], [approval_id])

        decided = self.client.post(
            f"/agent-approvals/{approval_id}/decision",
            headers=headers,
            json={
                "decision": "approved",
                "note": "Read-only action accepted for review.",
                "confirm": True,
            },
        )
        self.assertEqual(decided.status_code, 200)
        self.assertEqual(decided.json()["status"], "approved")
        self.assertFalse(decided.json()["execution_enabled"])

        repeated_decision = self.client.post(
            f"/agent-approvals/{approval_id}/decision",
            headers=headers,
            json={"decision": "rejected", "confirm": True},
        )
        self.assertEqual(repeated_decision.status_code, 409)

        filtered_runs = self.client.get(
            f"/agent-runs?project_id={project_id}",
            headers=headers,
        )
        self.assertEqual(filtered_runs.status_code, 200)
        self.assertEqual([item["run_id"] for item in filtered_runs.json()], [run_id])

        # Profiles, runs and approvals cannot be fetched by a different owner scope.
        agent_store = self.app.state.agent_control_plane
        self.assertIsNone(agent_store.get_profile(agent_id, owner_id="different-owner"))
        self.assertIsNone(agent_store.get_run(run_id, owner_id="different-owner"))
        self.assertIsNone(agent_store.get_approval(approval_id, owner_id="different-owner"))

    def test_multi_agent_task_plan_validates_dag_and_persists_topological_order(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        project = self.client.post(
            "/projects",
            headers=headers,
            json={"name": "DAG planning project"},
        ).json()
        project_id = project["id"]

        agent_ids = []
        for name in ("Research agent", "Review agent"):
            profile = self.client.post(
                "/agents",
                headers=headers,
                json={
                    "name": name,
                    "role": "planner",
                    "instructions": "Prepare a bounded plan without executing external actions.",
                    "capabilities": ["project.read"],
                    "allowed_tools": ["project.context"],
                },
            )
            self.assertEqual(profile.status_code, 200)
            agent_id = profile.json()["agent_id"]
            agent_ids.append(agent_id)
            grant = self.client.post(
                f"/agents/{agent_id}/projects/{project_id}/grant",
                headers=headers,
                json={
                    "confirm": True,
                    "capabilities": ["project.read"],
                    "allowed_tools": ["project.context"],
                },
            )
            self.assertEqual(grant.status_code, 200)

        planned = self.client.post(
            "/agent-plans",
            headers=headers,
            json={
                "project_id": project_id,
                "title": "Research then review",
                "tasks": [
                    {
                        "task_id": "review",
                        "agent_id": agent_ids[1],
                        "description": "Review the research notes.",
                        "depends_on": ["research"],
                    },
                    {
                        "task_id": "research",
                        "agent_id": agent_ids[0],
                        "description": "Read project materials and prepare notes.",
                        "depends_on": [],
                    },
                ],
            },
        )
        self.assertEqual(planned.status_code, 200)
        plan = planned.json()
        self.assertEqual(plan["status"], "planned")
        self.assertFalse(plan["execution_enabled"])
        self.assertEqual(plan["topological_order"], ["research", "review"])
        self.assertEqual(len(plan["tasks"]), 2)

        detail = self.client.get(
            f"/agent-plans/{plan['plan_id']}",
            headers=headers,
        )
        self.assertEqual(detail.status_code, 200)
        self.assertEqual(detail.json()["title"], "Research then review")

        filtered = self.client.get(
            f"/agent-plans?project_id={project_id}",
            headers=headers,
        )
        self.assertEqual(filtered.status_code, 200)
        self.assertEqual([item["plan_id"] for item in filtered.json()], [plan["plan_id"]])

        wrong_owner = self.app.state.agent_control_plane.get_plan(
            plan["plan_id"],
            owner_id="another-owner",
        )
        self.assertIsNone(wrong_owner)

    def test_multi_agent_plan_rejects_cycles_duplicate_ids_and_missing_project_grants(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        project = self.client.post(
            "/projects",
            headers=headers,
            json={"name": "Invalid DAG project"},
        ).json()
        profile = self.client.post(
            "/agents",
            headers=headers,
            json={
                "name": "Planner",
                "role": "planner",
                "instructions": "Create plans but never execute tools or actions.",
                "capabilities": ["project.read"],
                "allowed_tools": ["project.context"],
            },
        ).json()
        agent_id = profile["agent_id"]

        payload = {
            "project_id": project["id"],
            "title": "Cycle",
            "tasks": [
                {
                    "task_id": "first",
                    "agent_id": agent_id,
                    "description": "First task",
                    "depends_on": ["second"],
                },
                {
                    "task_id": "second",
                    "agent_id": agent_id,
                    "description": "Second task",
                    "depends_on": ["first"],
                },
            ],
        }
        no_grant = self.client.post("/agent-plans", headers=headers, json=payload)
        self.assertEqual(no_grant.status_code, 422)

        self.client.post(
            f"/agents/{agent_id}/projects/{project['id']}/grant",
            headers=headers,
            json={
                "confirm": True,
                "capabilities": ["project.read"],
                "allowed_tools": ["project.context"],
            },
        )
        cycle = self.client.post("/agent-plans", headers=headers, json=payload)
        self.assertEqual(cycle.status_code, 422)

        duplicate = self.client.post(
            "/agent-plans",
            headers=headers,
            json={
                "project_id": project["id"],
                "title": "Duplicate task IDs",
                "tasks": [
                    {
                        "task_id": "same",
                        "agent_id": agent_id,
                        "description": "First",
                        "depends_on": [],
                    },
                    {
                        "task_id": "same",
                        "agent_id": agent_id,
                        "description": "Second",
                        "depends_on": [],
                    },
                ],
            },
        )
        self.assertEqual(duplicate.status_code, 422)

    def test_agent_approval_rejects_secrets_ungranted_tools_and_missing_confirmation(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        project = self.client.post(
            "/projects",
            headers=headers,
            json={"name": "Agent security project"},
        ).json()
        profile = self.client.post(
            "/agents",
            headers=headers,
            json={
                "name": "Read-only",
                "role": "reader",
                "instructions": "Read the authorized project and plan a summary.",
                "capabilities": ["project.read"],
                "allowed_tools": ["project.context"],
            },
        ).json()
        agent_id = profile["agent_id"]
        project_id = project["id"]

        run = self.client.post(
            "/agent-runs",
            headers=headers,
            json={
                "agent_id": agent_id,
                "project_id": project_id,
                "title": "Read-only plan",
                "prompt": "Prepare a read-only plan.",
            },
        )
        self.assertEqual(run.status_code, 422)

        grant_without_confirmation = self.client.post(
            f"/agents/{agent_id}/projects/{project_id}/grant",
            headers=headers,
            json={
                "confirm": False,
                "capabilities": ["project.read"],
                "allowed_tools": ["project.context"],
            },
        )
        self.assertEqual(grant_without_confirmation.status_code, 400)

        self.client.post(
            f"/agents/{agent_id}/projects/{project_id}/grant",
            headers=headers,
            json={
                "confirm": True,
                "capabilities": ["project.read"],
                "allowed_tools": ["project.context"],
            },
        )
        run = self.client.post(
            "/agent-runs",
            headers=headers,
            json={
                "agent_id": agent_id,
                "project_id": project_id,
                "title": "Read-only plan",
                "prompt": "Prepare a read-only plan.",
            },
        ).json()

        secret_arguments = self.client.post(
            "/agent-approvals",
            headers=headers,
            json={
                "run_id": run["run_id"],
                "summary": "Unsafe credential payload.",
                "operation_name": "project.context",
                "operation_arguments": {"api_key": "must-not-persist"},
                "requested_tools": ["project.context"],
            },
        )
        self.assertEqual(secret_arguments.status_code, 422)
        self.assertNotIn("must-not-persist", secret_arguments.text)

        ungranted_tool = self.client.post(
            "/agent-approvals",
            headers=headers,
            json={
                "run_id": run["run_id"],
                "summary": "Attempt to call an ungranted tool.",
                "operation_name": "write_file",
                "operation_arguments": {"path": "report.txt"},
                "requested_tools": ["write_file"],
            },
        )
        self.assertEqual(ungranted_tool.status_code, 422)

        cancel_without_confirmation = self.client.post(
            f"/agent-runs/{run['run_id']}/cancel",
            headers=headers,
            json={"confirm": False},
        )
        self.assertEqual(cancel_without_confirmation.status_code, 409)

        cancelled = self.client.post(
            f"/agent-runs/{run['run_id']}/cancel",
            headers=headers,
            json={"confirm": True},
        )
        self.assertEqual(cancelled.status_code, 200)
        self.assertEqual(cancelled.json()["status"], "cancelled")
        self.assertTrue(cancelled.json()["execution_enabled"])
        self.assertFalse(cancelled.json()["can_execute"])


    def test_project_patch_renames_archives_and_records_audit(self):
        from uuid import UUID

        from sqlalchemy import select
        from rhm.models.audit import Event

        headers = {"Authorization": f"Bearer {TOKEN}"}
        created = self.client.post(
            "/projects",
            headers=headers,
            json={"name": "Original project", "description": "Original description"},
        )
        self.assertEqual(created.status_code, 200)
        project_id = created.json()["id"]

        updated = self.client.patch(
            f"/api/v1/projects/{project_id}",
            headers=headers,
            json={
                "name": "Renamed project",
                "description": "Updated description",
                "status": "archived",
            },
        )
        self.assertEqual(updated.status_code, 200)
        self.assertEqual(updated.json()["name"], "Renamed project")
        self.assertEqual(updated.json()["description"], "Updated description")
        self.assertEqual(updated.json()["status"], "archived")

        with self.app.state.core_store.session() as db:
            event = db.scalar(
                select(Event).where(
                    Event.entity_id == UUID(project_id),
                    Event.action == "project.updated",
                )
            )
            self.assertIsNotNone(event)
            self.assertEqual(
                event.payload["changed_fields"],
                ["description", "name", "status"],
            )

    def test_project_rename_preserves_existing_conversation_scopes(self):
        from uuid import UUID

        from rhm.models.conversation import Conversation

        headers = {"Authorization": f"Bearer {TOKEN}"}
        created = self.client.post(
            "/projects",
            headers=headers,
            json={"name": "Project before rename"},
        )
        self.assertEqual(created.status_code, 200)
        project_id = created.json()["id"]

        conversation_id = UUID(int=9001)
        with self.app.state.core_store.session() as db:
            db.add(
                Conversation(
                    id=conversation_id,
                    title="Scoped conversation",
                    project_name="Project before rename",
                    project_scope_initialized=True,
                )
            )
            db.commit()

        renamed = self.client.patch(
            f"/projects/{project_id}",
            headers=headers,
            json={"name": "Project after rename"},
        )
        self.assertEqual(renamed.status_code, 200)
        with self.app.state.core_store.session() as db:
            conversation = db.get(Conversation, conversation_id)
            self.assertIsNotNone(conversation)
            self.assertEqual(conversation.project_name, "Project after rename")

    def test_project_patch_rejects_duplicate_name_invalid_status_and_missing(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        first = self.client.post(
            "/projects", headers=headers, json={"name": "Project A"}
        ).json()
        self.client.post(
            "/projects", headers=headers, json={"name": "Project B"}
        )
        duplicate = self.client.patch(
            f"/projects/{first['id']}",
            headers=headers,
            json={"name": "Project B"},
        )
        self.assertEqual(duplicate.status_code, 409)

        invalid_status = self.client.patch(
            f"/projects/{first['id']}",
            headers=headers,
            json={"status": "deleted"},
        )
        self.assertEqual(invalid_status.status_code, 422)

        empty = self.client.patch(
            f"/projects/{first['id']}",
            headers=headers,
            json={},
        )
        self.assertEqual(empty.status_code, 422)

        missing = self.client.patch(
            "/projects/00000000-0000-0000-0000-000000000000",
            headers=headers,
            json={"status": "archived"},
        )
        self.assertEqual(missing.status_code, 404)

        unauthorized = self.client.patch(
            f"/projects/{first['id']}",
            json={"status": "archived"},
        )
        self.assertEqual(unauthorized.status_code, 401)

    def test_task_delete_requires_confirmation_and_records_audit(self):
        from uuid import UUID

        from sqlalchemy import select
        from rhm.models.audit import Event
        from rhm.models.task import Task

        headers = {"Authorization": f"Bearer {TOKEN}"}
        created = self.client.post(
            "/tasks",
            headers=headers,
            json={"title": "Delete me"},
        ).json()
        task_id = created["id"]

        rejected = self.client.request(
            "DELETE",
            f"/tasks/{task_id}",
            headers=headers,
            json={"confirm": False},
        )
        self.assertEqual(rejected.status_code, 400)

        deleted = self.client.request(
            "DELETE",
            f"/api/v1/tasks/{task_id}",
            headers=headers,
            json={"confirm": True},
        )
        self.assertEqual(deleted.status_code, 200)
        self.assertEqual(deleted.json(), {"deleted": True, "id": task_id})

        with self.app.state.core_store.session() as db:
            self.assertIsNone(db.get(Task, UUID(task_id)))
            event = db.scalar(
                select(Event).where(
                    Event.entity_id == UUID(task_id),
                    Event.action == "task.deleted",
                )
            )
            self.assertIsNotNone(event)
            self.assertEqual(event.payload["title"], "Delete me")

        missing = self.client.request(
            "DELETE",
            f"/tasks/{task_id}",
            headers=headers,
            json={"confirm": True},
        )
        self.assertEqual(missing.status_code, 404)

    def test_task_patch_rejects_invalid_empty_and_missing_updates(self):
        headers = {"Authorization": f"Bearer {TOKEN}"}
        created = self.client.post(
            "/tasks",
            headers=headers,
            json={"title": "Patch validation"},
        ).json()
        task_id = created["id"]

        invalid_status = self.client.patch(
            f"/tasks/{task_id}",
            headers=headers,
            json={"status": "waiting"},
        )
        self.assertEqual(invalid_status.status_code, 422)

        empty_update = self.client.patch(
            f"/tasks/{task_id}",
            headers=headers,
            json={},
        )
        self.assertEqual(empty_update.status_code, 422)

        missing = self.client.patch(
            "/tasks/00000000-0000-0000-0000-000000000000",
            headers=headers,
            json={"status": "done"},
        )
        self.assertEqual(missing.status_code, 404)

        unauthorized = self.client.patch(
            f"/tasks/{task_id}",
            json={"status": "done"},
        )
        self.assertEqual(unauthorized.status_code, 401)


if __name__ == "__main__":
    unittest.main()
