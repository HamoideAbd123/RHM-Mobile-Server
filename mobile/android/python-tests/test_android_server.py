import tempfile
import unittest
from pathlib import Path

from fastapi.testclient import TestClient

from rhm_android_server import _EmbeddedServer, create_app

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

        response = self.client.get(
            "/api/v1/projects",
            headers={"Authorization": f"Bearer {TOKEN}"},
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), [])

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
                self.assertEqual(accepted.json()["core_schema_revision"], "0002_memory_quality")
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


if __name__ == "__main__":
    unittest.main()
