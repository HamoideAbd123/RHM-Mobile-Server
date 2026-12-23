"""Embedded FastAPI server for the Android local-runtime experiment.

The listener is hard-bound to 127.0.0.1. The public health route reveals only
liveness; all Core routes require a per-process bearer token.
"""

import asyncio
import hashlib
import hmac
import ipaddress
import json
import os
import re
import sqlite3
import threading
import uuid
import zipfile
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import time
from contextlib import asynccontextmanager
from datetime import datetime
from typing import Literal
from uuid import UUID
from urllib.parse import unquote

import fastapi
import uvicorn
from fastapi import Depends, FastAPI, Header, HTTPException, Query, Request
from fastapi.responses import FileResponse, JSONResponse, StreamingResponse
from pydantic import BaseModel, ConfigDict, Field

from rhm_android_core import ANDROID_SCHEMA_REVISION, AndroidCoreStore
from rhm_android_agents import AndroidAgentControlPlane, ANDROID_LOCAL_OWNER_ID
from rhm_android_agent_executor import (
    AgentExecutionBusy,
    AgentExecutionDenied,
    AndroidReadOnlyAgentExecutor,
)
from rhm_android_files import AndroidLocalFileStore, MAX_FILE_BYTES
from rhm.core.chat import (
    ConversationScopeConflict,
    ConversationTurnInProgress,
    IdempotencyConflict,
)
from rhm.core.providers import StreamCancelled, StreamCancellation

SERVER_HOST = "127.0.0.1"
SERVER_PORT = 8765
STARTUP_TIMEOUT_SECONDS = 20.0
STOP_TIMEOUT_SECONDS = 8.0
MAX_DATABASE_SNAPSHOT_BYTES = 128 * 1024 * 1024
# Backups from the immediately previous Android release must remain restorable.
# Startup applies the Android-owned migration from 0009 to the current 0010 head.
LEGACY_ANDROID_SCHEMA_REVISION = "0009_android_agent_action_authorizations"
SUPPORTED_DATABASE_REVISIONS = {
    LEGACY_ANDROID_SCHEMA_REVISION,
    ANDROID_SCHEMA_REVISION,
}
_MODEL_GATEWAY_FAILURE = re.compile(
    r"(?:Model gateway failed for [a-z0-9_-]+|"
    r"Streaming provider failed after response output began"
    r"(?:; retry the same request ID to recover safely)?)"
    r"\. Last failure category: ([a-z0-9_]+)"
)


def _is_loopback(host: str | None) -> bool:
    if not host:
        return False
    normalized = host.strip().lower().split("%", 1)[0]
    if normalized == "localhost":
        return True
    try:
        return ipaddress.ip_address(normalized).is_loopback
    except ValueError:
        return False


def _inspect_database_snapshot(path: str | os.PathLike[str]) -> dict:
    snapshot = __import__("pathlib").Path(path)
    if not snapshot.is_file() or snapshot.stat().st_size <= 0:
        raise ValueError("Database backup file is missing or empty")
    if snapshot.stat().st_size > MAX_DATABASE_SNAPSHOT_BYTES:
        raise ValueError("Database backup exceeds the configured size limit")

    try:
        connection = sqlite3.connect(
            f"file:{snapshot.resolve().as_posix()}?mode=ro",
            uri=True,
            timeout=5,
        )
        try:
            integrity = connection.execute("PRAGMA integrity_check").fetchone()
            if not integrity or integrity[0] != "ok":
                raise ValueError("Database backup integrity check failed")
            revisions = connection.execute(
                "SELECT version_num FROM alembic_version"
            ).fetchall()
            if len(revisions) != 1:
                raise ValueError(
                    "Database backup must contain exactly one Alembic revision"
                )
            revision_value = str(revisions[0][0])
            if revision_value not in SUPPORTED_DATABASE_REVISIONS:
                raise ValueError("Database backup schema revision is not supported")
            required_tables = {
                "projects",
                "tasks",
                "memories",
                "conversations",
                "conversation_messages",
                "events",
                "agent_profiles",
                "agent_project_grants",
                "agent_runs",
                "agent_approvals",
                "agent_plans",
                "agent_plan_tasks",
                "agent_action_authorizations",
                "local_files",
                "alembic_version",
            }
            existing_tables = {
                row[0]
                for row in connection.execute(
                    "SELECT name FROM sqlite_master WHERE type='table'"
                )
            }
            if not required_tables.issubset(existing_tables):
                raise ValueError("Database backup is missing required RHM tables")
            conversation_columns = {
                row[1]
                for row in connection.execute("PRAGMA table_info(conversations)")
            }
            if revision_value == ANDROID_SCHEMA_REVISION:
                required_conversation_columns = {
                    "active_turn_lease_id",
                    "active_turn_request_id",
                    "active_turn_request_hash",
                    "active_turn_lease_expires_at",
                }
                if not required_conversation_columns.issubset(conversation_columns):
                    raise ValueError(
                        "Database backup is missing required RHM conversation columns"
                    )
        finally:
            connection.close()
    except sqlite3.DatabaseError:
        raise ValueError("Database backup is not a valid RHM SQLite database") from None

    digest = hashlib.sha256()
    with snapshot.open("rb") as handle:
        while True:
            chunk = handle.read(1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
    return {
        "size": snapshot.stat().st_size,
        "sha256": digest.hexdigest(),
        "schema_revision": revision_value,
    }


def export_database_snapshot(
    database_path: str | os.PathLike[str],
    snapshot_path: str | os.PathLike[str],
) -> str:
    """Create a consistent SQLite snapshot using SQLite's online backup API."""
    source_path = __import__("pathlib").Path(database_path).expanduser().resolve()
    target_path = __import__("pathlib").Path(snapshot_path).expanduser().resolve()
    target_path.parent.mkdir(parents=True, exist_ok=True)
    temporary_path = target_path.with_name(
        f".{target_path.name}.{uuid.uuid4().hex}.tmp"
    )
    if not source_path.is_file():
        raise ValueError("RHM database does not exist")

    source = None
    target = None
    try:
        source = sqlite3.connect(
            f"file:{source_path.as_posix()}?mode=ro",
            uri=True,
            timeout=5,
        )
        target = sqlite3.connect(str(temporary_path), timeout=5)
        source.backup(target, pages=256, sleep=0.01)
        target.commit()
        target.close()
        target = None
        source.close()
        source = None

        metadata = _inspect_database_snapshot(temporary_path)
        os.chmod(temporary_path, 0o600)
        with temporary_path.open("rb") as handle:
            os.fsync(handle.fileno())
        os.replace(temporary_path, target_path)
        directory_fd = os.open(target_path.parent, os.O_RDONLY)
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
        return json.dumps(metadata, separators=(",", ":"))
    except Exception:
        if target is not None:
            target.close()
        if source is not None:
            source.close()
        temporary_path.unlink(missing_ok=True)
        raise



MAX_APPLICATION_BACKUP_BYTES = 256 * 1024 * 1024
MAX_APPLICATION_BACKUP_FILES = 2000
_APPLICATION_BACKUP_FORMAT = "rhm-application-backup-v1"


def _preflight_application_backup_entries(infos) -> list[str]:
    """Bound ZIP metadata and entry types before reading or validating payloads."""
    if len(infos) > MAX_APPLICATION_BACKUP_FILES + 2:
        raise ValueError("Application backup contains too many entries")

    names = [item.filename for item in infos]
    if len(names) != len(set(names)):
        raise ValueError("Application backup contains duplicate entries")

    required = {"database.sqlite", "manifest.json"}
    total_uncompressed_bytes = 0
    for info in infos:
        name = info.filename
        if (
            not isinstance(name, str)
            or name.startswith("/")
            or "\\" in name
            or any(part in {"", ".", ".."} for part in name.split("/"))
            or info.is_dir()
        ):
            raise ValueError("Application backup contains an unsafe path")

        if name == "database.sqlite":
            maximum = 128 * 1024 * 1024
            required.discard(name)
        elif name == "manifest.json":
            maximum = 2 * 1024 * 1024
            required.discard(name)
        elif name.startswith("files/") and __import__("re").fullmatch(
            r"files/[a-f0-9]{32}", name
        ):
            maximum = 10 * 1024 * 1024
        else:
            raise ValueError("Application backup contains an unexpected entry")

        if (
            isinstance(info.file_size, bool)
            or not isinstance(info.file_size, int)
            or not 1 <= info.file_size <= maximum
        ):
            raise ValueError("Application backup entry exceeds its permitted size")
        # RHM v1 exports uncompressed ZIP entries. Refuse compressed entries so
        # an imported archive cannot spend unbounded CPU expanding a ZIP bomb.
        if info.compress_type != zipfile.ZIP_STORED or info.compress_size != info.file_size:
            raise ValueError("Application backup uses an unsupported compression format")

        total_uncompressed_bytes += info.file_size
        if total_uncompressed_bytes > MAX_APPLICATION_BACKUP_BYTES + 2 * 1024 * 1024:
            raise ValueError("Application backup exceeds the aggregate size limit")

    if required:
        raise ValueError("Application backup is missing required entries")
    return names


def export_application_backup(
    database_path: str | os.PathLike[str],
    files_directory: str | os.PathLike[str],
    archive_path: str | os.PathLike[str],
) -> str:
    """Package a consistent SQLite snapshot and every verified local file."""
    database = __import__("pathlib").Path(database_path).expanduser().resolve()
    file_root = __import__("pathlib").Path(files_directory).expanduser().resolve()
    archive = __import__("pathlib").Path(archive_path).expanduser().resolve()
    archive.parent.mkdir(parents=True, exist_ok=True)
    snapshot = archive.with_name(f".{archive.name}.{uuid.uuid4().hex}.sqlite")
    temporary = archive.with_name(f".{archive.name}.{uuid.uuid4().hex}.tmp")
    try:
        database_metadata = json.loads(
            export_database_snapshot(database, snapshot)
        )
        connection = sqlite3.connect(
            f"file:{snapshot.as_posix()}?mode=ro",
            uri=True,
            timeout=5,
        )
        try:
            rows = connection.execute(
                """
                SELECT storage_key, size_bytes, sha256
                FROM local_files
                ORDER BY storage_key
                """
            ).fetchall()
        finally:
            connection.close()
        if len(rows) > MAX_APPLICATION_BACKUP_FILES:
            raise ValueError("Application backup contains too many local files")

        manifest_files = []
        total_file_bytes = 0
        verified_files = []
        for storage_key, size_bytes, sha256 in rows:
            if (
                not isinstance(storage_key, str)
                or not __import__("re").fullmatch(r"[a-f0-9]{32}", storage_key)
            ):
                raise ValueError("Local file metadata contains an invalid storage key")
            if (
                isinstance(size_bytes, bool)
                or not isinstance(size_bytes, int)
                or not 1 <= size_bytes <= 10 * 1024 * 1024
            ):
                raise ValueError("Local file metadata contains an invalid size")
            if not isinstance(sha256, str) or not __import__("re").fullmatch(r"[a-f0-9]{64}", sha256):
                raise ValueError("Local file metadata contains an invalid checksum")
            source = file_root / storage_key
            if not source.is_file() or source.is_symlink() or source.stat().st_size != size_bytes:
                raise ValueError("A local file is missing or has an invalid size")
            digest = hashlib.sha256()
            with source.open("rb") as handle:
                while True:
                    chunk = handle.read(1024 * 1024)
                    if not chunk:
                        break
                    digest.update(chunk)
            if digest.hexdigest() != sha256:
                raise ValueError("A local file failed its integrity check")
            total_file_bytes += size_bytes
            if total_file_bytes + database_metadata["size"] > MAX_APPLICATION_BACKUP_BYTES:
                raise ValueError("Application backup exceeds the configured size limit")
            verified_files.append((storage_key, source, size_bytes, sha256))
            manifest_files.append({
                "storage_key": storage_key,
                "size_bytes": size_bytes,
                "sha256": sha256,
            })

        manifest = {
            "format": _APPLICATION_BACKUP_FORMAT,
            "schema_revision": database_metadata["schema_revision"],
            "database_sha256": database_metadata["sha256"],
            "database_size": database_metadata["size"],
            "file_count": len(manifest_files),
            "files": manifest_files,
        }
        manifest_bytes = json.dumps(
            manifest,
            ensure_ascii=False,
            sort_keys=True,
            separators=(",", ":"),
        ).encode("utf-8")
        if len(manifest_bytes) > 2 * 1024 * 1024:
            raise ValueError("Application backup manifest is too large")

        with zipfile.ZipFile(
            temporary,
            mode="w",
            compression=zipfile.ZIP_STORED,
            allowZip64=False,
        ) as bundle:
            bundle.write(snapshot, arcname="database.sqlite")
            bundle.writestr("manifest.json", manifest_bytes)
            for storage_key, source, _, _ in verified_files:
                bundle.write(source, arcname=f"files/{storage_key}")

        archive_size = temporary.stat().st_size
        if not 1 <= archive_size <= MAX_APPLICATION_BACKUP_BYTES:
            raise ValueError("Application backup archive size is invalid")
        digest = hashlib.sha256()
        with temporary.open("rb") as handle:
            while True:
                chunk = handle.read(1024 * 1024)
                if not chunk:
                    break
                digest.update(chunk)
        os.chmod(temporary, 0o600)
        os.replace(temporary, archive)
        return json.dumps({
            "size": archive_size,
            "sha256": digest.hexdigest(),
            "schema_revision": database_metadata["schema_revision"],
            "database_size": database_metadata["size"],
            "file_count": len(manifest_files),
            "file_bytes": total_file_bytes,
        }, separators=(",", ":"))
    except Exception:
        temporary.unlink(missing_ok=True)
        raise
    finally:
        snapshot.unlink(missing_ok=True)


def _write_application_restore_journal(journal_path, payload: dict) -> None:
    temporary = journal_path.with_name(
        f".{journal_path.name}.{uuid.uuid4().hex}.tmp"
    )
    try:
        encoded = json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8")
        if len(encoded) > 16 * 1024:
            raise ValueError("Application restore journal is too large")
        with temporary.open("xb") as handle:
            handle.write(encoded)
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(temporary, 0o600)
        os.replace(temporary, journal_path)
        directory_fd = os.open(journal_path.parent, os.O_RDONLY)
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
    except Exception:
        temporary.unlink(missing_ok=True)
        raise


def recover_interrupted_application_restore(
    database_path: str | os.PathLike[str],
    files_directory: str | os.PathLike[str],
) -> bool:
    """Resolve a DB/files restore interrupted between its two atomic renames."""
    database = __import__("pathlib").Path(database_path).expanduser().resolve()
    file_root = __import__("pathlib").Path(files_directory).expanduser().resolve()
    parent = file_root.parent
    journal_path = database.with_name(f".{database.name}.app-restore-journal.json")
    if not journal_path.is_file():
        return False
    if journal_path.is_symlink() or journal_path.stat().st_size > 16 * 1024:
        raise RuntimeError("ApplicationRestoreJournalInvalid")

    payload = json.loads(journal_path.read_text(encoding="utf-8"))
    if (
        not isinstance(payload, dict)
        or payload.get("version") != 1
        or not isinstance(payload.get("had_previous_files"), bool)
        or not isinstance(payload.get("target_database_sha256"), str)
        or not __import__("re").fullmatch(r"[a-f0-9]{64}", payload["target_database_sha256"])
    ):
        raise RuntimeError("ApplicationRestoreJournalInvalid")

    def safe_child(name: object, prefix: str, suffix: str):
        if (
            not isinstance(name, str)
            or name != __import__("pathlib").Path(name).name
            or not name.startswith(prefix)
            or not name.endswith(suffix)
        ):
            raise RuntimeError("ApplicationRestoreJournalPathInvalid")
        result = (parent / name).resolve()
        if result.parent != parent:
            raise RuntimeError("ApplicationRestoreJournalPathInvalid")
        return result

    staging = safe_child(
        payload.get("staging_name"),
        f".{file_root.name}.",
        ".staging",
    )
    previous_files = safe_child(
        payload.get("previous_files_name"),
        f".{file_root.name}.",
        ".previous",
    )
    rollback_snapshot = safe_child(
        payload.get("rollback_snapshot_name"),
        f".{database.name}.",
        ".rollback",
    )

    target_database_is_active = False
    try:
        current = _inspect_database_snapshot(database)
        target_database_is_active = (
            current["sha256"] == payload["target_database_sha256"]
        )
    except Exception:
        target_database_is_active = False

    if target_database_is_active:
        # The DB swap completed, so the new file tree must also be active.
        if not file_root.is_dir() or file_root.is_symlink():
            raise RuntimeError("ApplicationRestoreFileTreeMissing")
    else:
        # The DB is still old (or was interrupted); restore the previous file
        # tree and use the DB rollback snapshot if the current DB is invalid.
        database_is_valid = False
        try:
            _inspect_database_snapshot(database)
            database_is_valid = True
        except Exception:
            database_is_valid = False
        if not database_is_valid and rollback_snapshot.is_file():
            restore_database_snapshot(rollback_snapshot, database)
        if payload["had_previous_files"]:
            if previous_files.is_dir() and not previous_files.is_symlink():
                if file_root.exists():
                    import shutil
                    if file_root.is_dir() and not file_root.is_symlink():
                        shutil.rmtree(file_root)
                    else:
                        file_root.unlink()
                os.replace(previous_files, file_root)
            elif not file_root.is_dir():
                raise RuntimeError("ApplicationRestorePreviousFilesMissing")
        elif file_root.exists():
            import shutil
            if file_root.is_dir() and not file_root.is_symlink():
                shutil.rmtree(file_root)
            else:
                file_root.unlink()

    if staging.exists():
        import shutil
        if staging.is_dir() and not staging.is_symlink():
            shutil.rmtree(staging)
        else:
            staging.unlink()
    rollback_snapshot.unlink(missing_ok=True)
    journal_path.unlink(missing_ok=True)
    directory_fd = os.open(parent, os.O_RDONLY)
    try:
        os.fsync(directory_fd)
    finally:
        os.close(directory_fd)
    return True


def restore_application_backup(
    archive_path: str | os.PathLike[str],
    database_path: str | os.PathLike[str],
    files_directory: str | os.PathLike[str],
) -> str:
    """Validate the complete app bundle, then journal and restore SQLite/files."""
    archive = __import__("pathlib").Path(archive_path).expanduser().resolve()
    database = __import__("pathlib").Path(database_path).expanduser().resolve()
    file_root = __import__("pathlib").Path(files_directory).expanduser().resolve()
    parent = file_root.parent
    parent.mkdir(parents=True, exist_ok=True)
    staging = parent / f".{file_root.name}.{uuid.uuid4().hex}.staging"
    snapshot = parent / f".{database.name}.{uuid.uuid4().hex}.snapshot"
    rollback_snapshot = parent / f".{database.name}.{uuid.uuid4().hex}.rollback"
    previous_files = parent / f".{file_root.name}.{uuid.uuid4().hex}.previous"
    journal_path = database.with_name(f".{database.name}.app-restore-journal.json")
    journal_written = False

    try:
        if journal_path.exists():
            raise ValueError("A previous application restore needs recovery before another restore")
        if not archive.is_file() or not 1 <= archive.stat().st_size <= MAX_APPLICATION_BACKUP_BYTES:
            raise ValueError("Application backup file size is invalid")
        staging.mkdir(mode=0o700)
        with zipfile.ZipFile(archive, mode="r") as bundle:
            infos = bundle.infolist()
            names = _preflight_application_backup_entries(infos)
            if bundle.testzip() is not None:
                raise ValueError("Application backup ZIP integrity check failed")

            manifest_bytes = bundle.read("manifest.json")
            if len(manifest_bytes) > 2 * 1024 * 1024:
                raise ValueError("Application backup manifest is too large")
            manifest = json.loads(manifest_bytes.decode("utf-8"))
            if (
                not isinstance(manifest, dict)
                or manifest.get("format") != _APPLICATION_BACKUP_FORMAT
                or not isinstance(manifest.get("files"), list)
                or len(manifest["files"]) > MAX_APPLICATION_BACKUP_FILES
                or manifest.get("file_count") != len(manifest["files"])
            ):
                raise ValueError("Application backup manifest is invalid")

            database_info = next(item for item in infos if item.filename == "database.sqlite")
            if not 1 <= database_info.file_size <= 128 * 1024 * 1024:
                raise ValueError("Application backup database size is invalid")
            with bundle.open("database.sqlite") as source, snapshot.open("xb") as target:
                while True:
                    chunk = source.read(1024 * 1024)
                    if not chunk:
                        break
                    target.write(chunk)
                target.flush()
                os.fsync(target.fileno())
            os.chmod(snapshot, 0o600)
            database_metadata = _inspect_database_snapshot(snapshot)
            if (
                database_metadata["sha256"] != manifest.get("database_sha256")
                or database_metadata["schema_revision"] != manifest.get("schema_revision")
                or database_metadata["size"] != manifest.get("database_size")
            ):
                raise ValueError("Application backup database does not match its manifest")

            connection = sqlite3.connect(
                f"file:{snapshot.as_posix()}?mode=ro",
                uri=True,
                timeout=5,
            )
            try:
                rows = connection.execute(
                    """
                    SELECT storage_key, size_bytes, sha256
                    FROM local_files
                    ORDER BY storage_key
                    """
                ).fetchall()
            finally:
                connection.close()

            manifest_by_key = {}
            for item in manifest["files"]:
                if not isinstance(item, dict):
                    raise ValueError("Application backup file manifest entry is invalid")
                key = item.get("storage_key")
                if (
                    not isinstance(key, str)
                    or not __import__("re").fullmatch(r"[a-f0-9]{32}", key)
                    or key in manifest_by_key
                ):
                    raise ValueError("Application backup file key is invalid")
                manifest_by_key[key] = item

            database_files = {key: (size, checksum) for key, size, checksum in rows}
            if set(manifest_by_key) != set(database_files):
                raise ValueError("Application backup file set does not match database metadata")
            expected_names = {"database.sqlite", "manifest.json"} | {
                f"files/{key}" for key in database_files
            }
            if set(names) != expected_names:
                raise ValueError("Application backup contains unexpected entries")

            total_file_bytes = 0
            for key, (size, checksum) in database_files.items():
                item = manifest_by_key[key]
                if (
                    isinstance(item.get("size_bytes"), bool)
                    or item.get("size_bytes") != size
                    or item.get("sha256") != checksum
                    or not 1 <= size <= 10 * 1024 * 1024
                ):
                    raise ValueError("Application backup file metadata is inconsistent")
                info = bundle.getinfo(f"files/{key}")
                if info.file_size != size:
                    raise ValueError("Application backup file size is inconsistent")
                total_file_bytes += size
                if total_file_bytes + database_metadata["size"] > MAX_APPLICATION_BACKUP_BYTES:
                    raise ValueError("Application backup exceeds the configured size limit")
                digest = hashlib.sha256()
                target_path = staging / key
                with bundle.open(info) as source, target_path.open("xb") as target:
                    while True:
                        chunk = source.read(1024 * 1024)
                        if not chunk:
                            break
                        digest.update(chunk)
                        target.write(chunk)
                    target.flush()
                    os.fsync(target.fileno())
                os.chmod(target_path, 0o600)
                if digest.hexdigest() != checksum:
                    raise ValueError("Application backup file checksum failed")

        # The app must stop FastAPI/SQLite before this function is called.
        database_had_previous = database.exists()
        if database_had_previous:
            export_database_snapshot(database, rollback_snapshot)
        had_previous_files = file_root.exists()
        if had_previous_files and (not file_root.is_dir() or file_root.is_symlink()):
            raise ValueError("Current local file directory is invalid")

        _write_application_restore_journal(
            journal_path,
            {
                "version": 1,
                "target_database_sha256": database_metadata["sha256"],
                "had_previous_files": had_previous_files,
                "staging_name": staging.name,
                "previous_files_name": previous_files.name,
                "rollback_snapshot_name": rollback_snapshot.name,
            },
        )
        journal_written = True

        if had_previous_files:
            os.replace(file_root, previous_files)
        os.replace(staging, file_root)
        database_restore_metadata = json.loads(
            restore_database_snapshot(snapshot, database)
        )
        if database_restore_metadata["sha256"] != database_metadata["sha256"]:
            raise RuntimeError("Restored database checksum does not match the validated snapshot")

        recovery_copy_created = (
            had_previous_files
            or database_restore_metadata.get("recovery_copy_created", False)
        )
        rollback_snapshot.unlink(missing_ok=True)
        journal_path.unlink(missing_ok=True)
        directory_fd = os.open(parent, os.O_RDONLY)
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
        return json.dumps({
            "restored": True,
            "schema_revision": database_metadata["schema_revision"],
            "sha256": database_metadata["sha256"],
            "file_count": len(database_files),
            "file_bytes": total_file_bytes,
            "recovery_copy_created": recovery_copy_created,
        }, separators=(",", ":"))
    except Exception:
        if journal_written:
            # Resolve any interruption-like partial state using the same
            # startup recovery procedure before returning an error.
            recover_interrupted_application_restore(database, file_root)
        else:
            if staging.exists():
                import shutil
                shutil.rmtree(staging, ignore_errors=True)
            snapshot.unlink(missing_ok=True)
            rollback_snapshot.unlink(missing_ok=True)
        raise


def restore_database_snapshot(
    snapshot_path: str | os.PathLike[str],
    database_path: str | os.PathLike[str],
) -> str:
    """Validate a snapshot, preserve a consistent rollback copy, then replace SQLite."""
    source_path = __import__("pathlib").Path(snapshot_path).expanduser().resolve()
    database = __import__("pathlib").Path(database_path).expanduser().resolve()
    metadata = _inspect_database_snapshot(source_path)
    database.parent.mkdir(parents=True, exist_ok=True)
    temporary_path = database.with_name(
        f".{database.name}.{uuid.uuid4().hex}.restore"
    )
    previous_path = database.with_name(
        f"{database.name}.pre-restore-{uuid.uuid4().hex[:12]}"
    )
    rollback_path = database.with_name(
        f".{database.name}.{uuid.uuid4().hex}.rollback"
    )

    try:
        with source_path.open("rb") as source, temporary_path.open("xb") as target:
            while True:
                chunk = source.read(1024 * 1024)
                if not chunk:
                    break
                target.write(chunk)
            target.flush()
            os.fsync(target.fileno())
        os.chmod(temporary_path, 0o600)
        _inspect_database_snapshot(temporary_path)

        recovery_copy_created = False
        if database.exists():
            # Use SQLite's backup API so a still-present WAL is included in the
            # recovery snapshot. Never make a raw copy of only the main DB file.
            original = sqlite3.connect(str(database), timeout=5)
            recovery = None
            try:
                checkpoint = original.execute("PRAGMA wal_checkpoint(FULL)").fetchone()
                if checkpoint and int(checkpoint[0]) != 0:
                    raise ValueError("The live database is busy and cannot be backed up safely")
                recovery = sqlite3.connect(str(previous_path), timeout=5)
                original.backup(recovery, pages=256, sleep=0.01)
                recovery.commit()
            finally:
                if recovery is not None:
                    recovery.close()
                original.close()
            _inspect_database_snapshot(previous_path)
            os.chmod(previous_path, 0o600)
            recovery_copy_created = True

        # At this point the rollback snapshot is durable and validated. The
        # SQLAlchemy store must already be closed by the Kotlin host.
        for suffix in ("-wal", "-shm"):
            sidecar = __import__("pathlib").Path(f"{database}{suffix}")
            if sidecar.exists():
                sidecar.unlink()

        if database.exists():
            os.replace(database, rollback_path)
        try:
            os.replace(temporary_path, database)
        except Exception:
            if rollback_path.exists():
                os.replace(rollback_path, database)
            raise

        rollback_path.unlink(missing_ok=True)
        directory_fd = os.open(database.parent, os.O_RDONLY)
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)
        metadata["recovery_copy_created"] = recovery_copy_created
        return json.dumps(metadata, separators=(",", ":"))
    except Exception:
        temporary_path.unlink(missing_ok=True)
        if rollback_path.exists() and not database.exists():
            os.replace(rollback_path, database)
        raise


def _chat_http_error(exc: Exception) -> HTTPException:
    if isinstance(exc, (ConversationScopeConflict, IdempotencyConflict)):
        return HTTPException(status_code=409, detail="Conversation request conflicts with its existing state")
    if isinstance(exc, ValueError):
        message = str(exc)
        if message == "Conversation not found":
            return HTTPException(status_code=404, detail="Conversation not found")
        if message.startswith("Project not found"):
            return HTTPException(status_code=404, detail="Project not found")
        if "No configured cloud AI provider" in message or "credentials" in message:
            return HTTPException(status_code=503, detail="No configured cloud AI provider is available")
        return HTTPException(status_code=422, detail="Invalid conversation message request")

    match = _MODEL_GATEWAY_FAILURE.fullmatch(str(exc))
    if match is not None:
        detail = {
            "authentication_or_permission": "مفتاح API غير صالح أو لا يملك صلاحية استخدام النموذج.",
            "rate_limited": "رفض المزوّد الطلب بسبب حد الاستخدام أو معدل الطلبات. تحقق من الحصة ثم أعد المحاولة.",
            "insufficient_balance": "لا توجد حصة أو رصيد كافٍ لدى المزوّد.",
            "timeout": "انتهت مهلة المزوّد قبل إكمال الرد.",
            "network_error": "تعذر الاتصال بالمزوّد. تحقق من الإنترنت أو إعدادات نقطة الاتصال.",
            "provider_server_error": "المزوّد يواجه عطلاً مؤقتاً.",
            "invalid_response": "أرسل المزوّد استجابة غير متوافقة مع واجهة الدردشة.",
            "configuration": "تعذر تهيئة المزوّد المحدد.",
            "request_error": "رفض المزوّد طلب الدردشة. تحقق من صلاحيات المفتاح والنموذج.",
            "no_route": "لم يتم العثور على مزوّد ونموذج متاحين لإكمال الطلب.",
        }.get(match.group(1))
        if detail is not None:
            return HTTPException(status_code=502, detail=detail)

    return HTTPException(status_code=502, detail="Cloud AI provider request failed")


def create_app(database_path: str, auth_token: str, migrations_path: str) -> FastAPI:
    resolved_database = Path(database_path).expanduser().resolve()
    resolved_files = resolved_database.parent / "rhm_files"
    recover_interrupted_application_restore(resolved_database, resolved_files)
    if not isinstance(auth_token, str) or len(auth_token) < 32:
        raise ValueError("AndroidLocalTokenInvalid")

    store = AndroidCoreStore(database_path, migrations_path)
    store.initialize()
    agent_control_plane = AndroidAgentControlPlane(store)
    agent_control_plane.recover_interrupted_runs()
    agent_executor = AndroidReadOnlyAgentExecutor(store, agent_control_plane)
    local_file_store = AndroidLocalFileStore(
        store,
        Path(database_path).expanduser().resolve().parent / "rhm_files",
    )

    local_file_store.reconcile_orphaned_blobs(owner_id=ANDROID_LOCAL_OWNER_ID)

    @asynccontextmanager
    async def lifespan(_app: FastAPI):
        try:
            yield
        finally:
            store.close()

    app = FastAPI(
        title="RHM Android Local API",
        version="0.1.0",
        docs_url=None,
        redoc_url=None,
        openapi_url=None,
        lifespan=lifespan,
    )
    app.state.core_store = store
    app.state.agent_control_plane = agent_control_plane
    app.state.agent_executor = agent_executor
    app.state.local_file_store = local_file_store

    @app.middleware("http")
    async def enforce_loopback(request: Request, call_next):
        peer = request.client.host if request.client else None
        host = request.url.hostname
        if not _is_loopback(peer) or not _is_loopback(host):
            return JSONResponse(
                status_code=403,
                content={"detail": "Local connections only"},
            )
        return await call_next(request)

    def require_local_token(
        authorization: str | None = Header(default=None, alias="Authorization"),
    ) -> None:
        if not authorization:
            raise HTTPException(
                status_code=401,
                detail="Bearer token required",
                headers={"WWW-Authenticate": "Bearer"},
            )
        scheme, separator, supplied = authorization.partition(" ")
        if (
            not separator
            or scheme.lower() != "bearer"
            or not supplied
            or not hmac.compare_digest(supplied, auth_token)
        ):
            raise HTTPException(
                status_code=401,
                detail="Invalid bearer token",
                headers={"WWW-Authenticate": "Bearer"},
            )

    class ProjectIn(BaseModel):
        model_config = ConfigDict(extra="forbid")
        name: str = Field(min_length=1, max_length=200)
        description: str | None = Field(default=None, max_length=10_000)

    class ProjectOut(BaseModel):
        model_config = ConfigDict(extra="forbid")
        id: str
        name: str
        description: str | None
        status: str
        created_at: str
        updated_at: str

    class ProjectPatch(BaseModel):
        model_config = ConfigDict(extra="forbid")
        name: str | None = Field(default=None, min_length=1, max_length=200)
        description: str | None = Field(default=None, max_length=10_000)
        status: Literal["active", "archived"] | None = None

    class TaskIn(BaseModel):
        model_config = ConfigDict(extra="forbid")
        title: str = Field(min_length=1, max_length=300)
        project_name: str | None = Field(default=None, max_length=200)
        description: str | None = Field(default=None, max_length=10_000)
        priority: Literal["low", "normal", "high", "urgent"] = "normal"

    class TaskOut(BaseModel):
        model_config = ConfigDict(extra="forbid")
        id: str
        project_id: str | None
        title: str
        description: str | None
        status: str
        priority: str
        created_at: str
        updated_at: str

    class TaskPatch(BaseModel):
        model_config = ConfigDict(extra="forbid")
        status: Literal["open", "in_progress", "done", "cancelled"] | None = None
        priority: Literal["low", "normal", "high", "urgent"] | None = None
        title: str | None = Field(default=None, min_length=1, max_length=300)
        description: str | None = Field(default=None, max_length=10_000)

    class MemoryIn(BaseModel):
        model_config = ConfigDict(extra="forbid")
        content: str = Field(min_length=1, max_length=20_000)
        kind: Literal["semantic", "episodic", "procedural", "preference", "fact"] = "semantic"
        importance: float = Field(default=0.5, ge=0, le=1)
        confidence: float = Field(default=0.5, ge=0, le=1)
        project_name: str | None = Field(default=None, max_length=200)
        source: str = Field(default="user", min_length=1, max_length=64)
        metadata: dict[str, object] = Field(default_factory=dict)
        expires_at: datetime | None = None

    class MemoryPatch(BaseModel):
        model_config = ConfigDict(extra="forbid")
        content: str | None = Field(default=None, min_length=1, max_length=20_000)
        kind: Literal["semantic", "episodic", "procedural", "preference", "fact"] | None = None
        importance: float | None = Field(default=None, ge=0, le=1)
        confidence: float | None = Field(default=None, ge=0, le=1)
        source: str | None = Field(default=None, min_length=1, max_length=64)
        expires_at: datetime | None = None

    class ConversationIn(BaseModel):
        model_config = ConfigDict(extra="forbid")
        title: str = Field(default="محادثة جديدة", min_length=1, max_length=120)

    class ConversationMessageIn(BaseModel):
        model_config = ConfigDict(extra="forbid")
        prompt: str = Field(min_length=1, max_length=20_000)
        request_id: UUID
        project_name: str | None = Field(default=None, max_length=200)
        preferred_provider: str | None = Field(default=None, min_length=1, max_length=64, pattern=r"^[a-z][a-z0-9_-]*$")
        preferred_model: str | None = Field(default=None, min_length=1, max_length=128)
        allow_cloud_fallback: bool = False

    class ConversationPatch(BaseModel):
        model_config = ConfigDict(extra="forbid")
        title: str = Field(min_length=1, max_length=120)

    class ConfirmIn(BaseModel):
        model_config = ConfigDict(extra="forbid")
        confirm: bool

    class ActivityOut(BaseModel):
        model_config = ConfigDict(extra="forbid")
        id: str
        event_type: str
        actor: str
        action: str
        entity_type: str | None
        entity_id: str | None
        created_at: str
        payload: dict[str, object]

    class AgentProfileIn(BaseModel):
        model_config = ConfigDict(extra="forbid")
        name: str = Field(min_length=1, max_length=120)
        role: str = Field(min_length=1, max_length=80)
        instructions: str = Field(min_length=12, max_length=12_000)
        description: str = Field(default="", max_length=2_000)
        provider: str | None = Field(default=None, min_length=1, max_length=64)
        model: str | None = Field(default=None, min_length=1, max_length=128)
        capabilities: list[str] = Field(default_factory=list, max_length=64)
        allowed_tools: list[str] = Field(default_factory=list, max_length=64)
        max_steps: int = Field(default=12, ge=1, le=100)
        timeout_seconds: int = Field(default=300, ge=1, le=86_400)
        max_delegation_depth: int = Field(default=0, ge=0, le=5)

    class AgentEnabledIn(BaseModel):
        model_config = ConfigDict(extra="forbid")
        enabled: bool

    class AgentProjectGrantIn(BaseModel):
        model_config = ConfigDict(extra="forbid")
        capabilities: list[str] = Field(default_factory=list, max_length=64)
        allowed_tools: list[str] = Field(default_factory=list, max_length=64)
        confirm: bool

    class AgentRunIn(BaseModel):
        model_config = ConfigDict(extra="forbid")
        agent_id: str = Field(min_length=1, max_length=128)
        project_id: UUID
        title: str = Field(min_length=1, max_length=200)
        prompt: str = Field(min_length=1, max_length=20_000)

    class AgentPlanTaskIn(BaseModel):
        model_config = ConfigDict(extra="forbid")
        task_id: str = Field(min_length=1, max_length=128)
        agent_id: str = Field(min_length=1, max_length=128)
        description: str = Field(min_length=1, max_length=4000)
        depends_on: list[str] = Field(default_factory=list, max_length=19)

    class AgentPlanIn(BaseModel):
        model_config = ConfigDict(extra="forbid")
        project_id: UUID
        title: str = Field(min_length=1, max_length=200)
        tasks: list[AgentPlanTaskIn] = Field(min_length=1, max_length=20)

    class AgentApprovalIn(BaseModel):
        model_config = ConfigDict(extra="forbid")
        run_id: str = Field(min_length=1, max_length=128)
        summary: str = Field(min_length=1, max_length=2_000)
        operation_name: str = Field(min_length=1, max_length=128)
        operation_arguments: dict[str, object] = Field(default_factory=dict)
        requested_capabilities: list[str] = Field(default_factory=list, max_length=64)
        requested_tools: list[str] = Field(default_factory=list, max_length=64)

    class AgentApprovalDecisionIn(BaseModel):
        model_config = ConfigDict(extra="forbid")
        decision: Literal["approved", "rejected", "cancelled"]
        note: str | None = Field(default=None, max_length=2_000)
        confirm: bool

    @app.get("/mobile/health", dependencies=[Depends(require_local_token)])
    def mobile_health():
        return {"status": "ok", "service": "rhm-android-fastapi"}

    @app.get("/health")
    def health():
        return {
            "status": "ok",
            "service": "rhm-android-fastapi",
            "storage": "sqlite",
        }

    @app.get("/api/v1/runtime", dependencies=[Depends(require_local_token)])
    def runtime_status():
        return {
            "status": "ok",
            "service": "rhm-android-fastapi",
            "python": __import__("sys").version.split()[0],
            "fastapi": fastapi.__version__,
            "uvicorn": uvicorn.__version__,
            "storage": "sqlite",
            "core_schema_revision": store.schema_revision,
        }

    @app.get("/api/v1/storage/health", dependencies=[Depends(require_local_token)])
    def storage_health():
        return {"status": "ok" if store.storage_health() else "unavailable"}

    @app.post("/files", dependencies=[Depends(require_local_token)])
    async def upload_local_file(request: Request):
        encoded_file_name = request.headers.get("x-rhm-file-name")
        file_name = unquote(encoded_file_name) if encoded_file_name else None
        media_type = request.headers.get("content-type", "").split(";", 1)[0].strip().lower()
        if not file_name or len(file_name) > 500:
            raise HTTPException(status_code=422, detail="File name is invalid")
        if media_type not in {
            "application/pdf",
            "text/plain",
            "image/png",
            "image/jpeg",
            "image/webp",
        }:
            raise HTTPException(status_code=415, detail="File media type is not supported")

        project_header = request.headers.get("x-rhm-project-id")
        project_id = None
        if project_header:
            try:
                project_id = UUID(project_header)
            except ValueError:
                raise HTTPException(status_code=422, detail="Project ID is invalid") from None

        chunks = []
        total = 0
        async for chunk in request.stream():
            total += len(chunk)
            if total > MAX_FILE_BYTES:
                raise HTTPException(status_code=413, detail="File exceeds the 10 MiB upload limit")
            chunks.append(chunk)
        payload = b"".join(chunks)
        try:
            return local_file_store.upload(
                original_name=file_name,
                media_type=media_type,
                data=payload,
                project_id=project_id,
                owner_id=ANDROID_LOCAL_OWNER_ID,
            )
        except ValueError:
            raise HTTPException(status_code=422, detail="File validation failed") from None

    @app.get("/files", dependencies=[Depends(require_local_token)])
    def list_local_files(
        project_id: UUID | None = None,
        limit: int = Query(default=50, ge=1, le=100),
        offset: int = Query(default=0, ge=0, le=100_000),
    ):
        return local_file_store.list(
            project_id=project_id,
            limit=limit,
            offset=offset,
            owner_id=ANDROID_LOCAL_OWNER_ID,
        )

    @app.get("/files/{file_id}", dependencies=[Depends(require_local_token)])
    def get_local_file_metadata(file_id: UUID):
        item = local_file_store.get(
            file_id,
            owner_id=ANDROID_LOCAL_OWNER_ID,
        )
        if item is None:
            raise HTTPException(status_code=404, detail="File not found")
        return item

    @app.get("/files/{file_id}/content", dependencies=[Depends(require_local_token)])
    def download_local_file(file_id: UUID):
        try:
            item = local_file_store.open_path(
                file_id,
                owner_id=ANDROID_LOCAL_OWNER_ID,
            )
        except ValueError:
            raise HTTPException(status_code=409, detail="Stored file integrity check failed") from None
        if item is None:
            raise HTTPException(status_code=404, detail="File not found")
        file_path, metadata = item
        return FileResponse(
            file_path,
            media_type=metadata["media_type"],
            filename=metadata["name"],
            content_disposition_type="attachment",
        )

    @app.delete("/files/{file_id}", dependencies=[Depends(require_local_token)])
    def delete_local_file(file_id: UUID, payload: ConfirmIn):
        if not payload.confirm:
            raise HTTPException(status_code=400, detail="Explicit confirmation required")
        try:
            deleted = local_file_store.delete(
                file_id,
                confirmed=True,
                owner_id=ANDROID_LOCAL_OWNER_ID,
            )
        except ValueError:
            raise HTTPException(status_code=400, detail="File deletion confirmation required") from None
        if not deleted:
            raise HTTPException(status_code=404, detail="File not found")
        return {"deleted": True, "file_id": str(file_id)}

    @app.get(
        "/agents",
        dependencies=[Depends(require_local_token)],
    )
    def list_agents():
        return agent_control_plane.list_profiles(owner_id=ANDROID_LOCAL_OWNER_ID)

    @app.post("/agents", dependencies=[Depends(require_local_token)])
    def create_agent(payload: AgentProfileIn):
        return agent_control_plane.create_profile(
            agent_id=str(uuid.uuid4()),
            name=payload.name,
            role=payload.role,
            instructions=payload.instructions,
            description=payload.description,
            provider=payload.provider,
            model=payload.model,
            capabilities=payload.capabilities,
            allowed_tools=payload.allowed_tools,
            max_steps=payload.max_steps,
            timeout_seconds=payload.timeout_seconds,
            max_delegation_depth=payload.max_delegation_depth,
            owner_id=ANDROID_LOCAL_OWNER_ID,
        )

    @app.patch("/agents/{agent_id}/enabled", dependencies=[Depends(require_local_token)])
    def set_agent_enabled(agent_id: str, payload: AgentEnabledIn):
        item = agent_control_plane.set_profile_enabled(
            agent_id,
            enabled=payload.enabled,
            owner_id=ANDROID_LOCAL_OWNER_ID,
        )
        if item is None:
            raise HTTPException(status_code=404, detail="Agent profile not found")
        return item

    @app.post(
        "/agents/{agent_id}/projects/{project_id}/grant",
        dependencies=[Depends(require_local_token)],
    )
    def grant_agent_project(
        agent_id: str,
        project_id: UUID,
        payload: AgentProjectGrantIn,
    ):
        if not payload.confirm:
            raise HTTPException(status_code=400, detail="Explicit confirmation required")
        try:
            return agent_control_plane.grant_project(
                agent_id,
                project_id,
                capabilities=payload.capabilities,
                allowed_tools=payload.allowed_tools,
                owner_id=ANDROID_LOCAL_OWNER_ID,
            )
        except ValueError:
            raise HTTPException(status_code=422, detail="Agent project grant is invalid") from None

    @app.get(
        "/agents/{agent_id}/projects/{project_id}/grant",
        dependencies=[Depends(require_local_token)],
    )
    def get_agent_project_grant(agent_id: str, project_id: UUID):
        item = agent_control_plane.get_project_grant(
            agent_id,
            project_id,
            owner_id=ANDROID_LOCAL_OWNER_ID,
        )
        if item is None:
            raise HTTPException(status_code=404, detail="Agent project grant not found")
        return item

    @app.delete(
        "/agents/{agent_id}/projects/{project_id}/grant",
        dependencies=[Depends(require_local_token)],
    )
    def revoke_agent_project_grant(
        agent_id: str,
        project_id: UUID,
        payload: ConfirmIn,
    ):
        if not payload.confirm:
            raise HTTPException(status_code=400, detail="Explicit confirmation required")
        deleted = agent_control_plane.revoke_project_grant(
            agent_id,
            project_id,
            owner_id=ANDROID_LOCAL_OWNER_ID,
        )
        if not deleted:
            raise HTTPException(status_code=404, detail="Agent project grant not found")
        return {"revoked": True, "agent_id": agent_id, "project_id": str(project_id)}

    @app.get("/agent-plans", dependencies=[Depends(require_local_token)])
    def list_agent_plans(
        project_id: UUID | None = None,
        limit: int = Query(default=50, ge=1, le=100),
        offset: int = Query(default=0, ge=0, le=100_000),
    ):
        return agent_control_plane.list_plans(
            owner_id=ANDROID_LOCAL_OWNER_ID,
            project_id=project_id,
            limit=limit,
            offset=offset,
        )

    @app.post("/agent-plans", dependencies=[Depends(require_local_token)])
    def create_agent_plan(payload: AgentPlanIn):
        try:
            return agent_control_plane.create_plan(
                plan_id=str(uuid.uuid4()),
                project_id=payload.project_id,
                title=payload.title,
                tasks=[task.model_dump() for task in payload.tasks],
                owner_id=ANDROID_LOCAL_OWNER_ID,
            )
        except ValueError:
            raise HTTPException(
                status_code=422,
                detail="Agent task plan is invalid or references an unauthorized agent",
            ) from None

    @app.get("/agent-plans/{plan_id}", dependencies=[Depends(require_local_token)])
    def get_agent_plan(plan_id: str):
        item = agent_control_plane.get_plan(
            plan_id,
            owner_id=ANDROID_LOCAL_OWNER_ID,
        )
        if item is None:
            raise HTTPException(status_code=404, detail="Agent plan not found")
        return item

    @app.get("/agent-runs", dependencies=[Depends(require_local_token)])
    def list_agent_runs(
        project_id: UUID | None = None,
        agent_id: str | None = Query(default=None, max_length=128),
        limit: int = Query(default=50, ge=1, le=100),
        offset: int = Query(default=0, ge=0, le=100_000),
    ):
        return agent_control_plane.list_runs(
            owner_id=ANDROID_LOCAL_OWNER_ID,
            project_id=project_id,
            agent_id=agent_id,
            limit=limit,
            offset=offset,
        )

    @app.post("/agent-runs", dependencies=[Depends(require_local_token)])
    def create_agent_run(payload: AgentRunIn):
        try:
            return agent_control_plane.create_run(
                run_id=str(uuid.uuid4()),
                agent_id=payload.agent_id,
                project_id=payload.project_id,
                title=payload.title,
                prompt=payload.prompt,
                owner_id=ANDROID_LOCAL_OWNER_ID,
            )
        except ValueError:
            raise HTTPException(status_code=422, detail="Agent run could not be planned") from None

    @app.get("/agent-runs/{run_id}", dependencies=[Depends(require_local_token)])
    def get_agent_run(run_id: str):
        item = agent_control_plane.get_run(run_id, owner_id=ANDROID_LOCAL_OWNER_ID)
        if item is None:
            raise HTTPException(status_code=404, detail="Agent run not found")
        return item

    @app.post("/agent-runs/{run_id}/execute", dependencies=[Depends(require_local_token)])
    def execute_agent_run(run_id: str, payload: ConfirmIn):
        try:
            return agent_executor.execute(
                run_id,
                confirmed=payload.confirm,
                owner_id=ANDROID_LOCAL_OWNER_ID,
            )
        except KeyError:
            raise HTTPException(status_code=404, detail="Agent run not found") from None
        except AgentExecutionBusy:
            raise HTTPException(status_code=409, detail="Another Android agent run is active") from None
        except (AgentExecutionDenied, PermissionError):
            raise HTTPException(status_code=403, detail="Read-only agent execution is not authorized") from None
        except (ValueError, RuntimeError):
            raise HTTPException(status_code=409, detail="Agent run cannot be executed") from None

    @app.post("/agent-runs/{run_id}/cancel", dependencies=[Depends(require_local_token)])
    def cancel_agent_run(run_id: str, payload: ConfirmIn):
        try:
            item = agent_control_plane.cancel_run(
                run_id,
                confirmed=payload.confirm,
                owner_id=ANDROID_LOCAL_OWNER_ID,
            )
        except ValueError:
            raise HTTPException(status_code=409, detail="Agent run cannot be cancelled") from None
        if item is None:
            raise HTTPException(status_code=404, detail="Agent run not found")
        return item

    @app.get("/agent-approvals", dependencies=[Depends(require_local_token)])
    def list_agent_approvals(
        status: str | None = Query(default=None, max_length=32),
        limit: int = Query(default=50, ge=1, le=100),
        offset: int = Query(default=0, ge=0, le=100_000),
    ):
        try:
            return agent_control_plane.list_approvals(
                owner_id=ANDROID_LOCAL_OWNER_ID,
                status=status,
                limit=limit,
                offset=offset,
            )
        except ValueError:
            raise HTTPException(status_code=422, detail="Approval filter is invalid") from None

    @app.post("/agent-approvals", dependencies=[Depends(require_local_token)])
    def create_agent_approval(payload: AgentApprovalIn):
        try:
            return agent_control_plane.create_approval(
                approval_id=str(uuid.uuid4()),
                run_id=payload.run_id,
                summary=payload.summary,
                operation_name=payload.operation_name,
                operation_arguments=payload.operation_arguments,
                requested_capabilities=payload.requested_capabilities,
                requested_tools=payload.requested_tools,
                owner_id=ANDROID_LOCAL_OWNER_ID,
            )
        except ValueError:
            raise HTTPException(status_code=422, detail="Approval request is invalid") from None

    @app.post(
        "/agent-approvals/{approval_id}/decision",
        dependencies=[Depends(require_local_token)],
    )
    def decide_agent_approval(approval_id: str, payload: AgentApprovalDecisionIn):
        try:
            item = agent_control_plane.decide_approval(
                approval_id,
                decision=payload.decision,
                note=payload.note,
                confirmed=payload.confirm,
                owner_id=ANDROID_LOCAL_OWNER_ID,
            )
        except ValueError:
            raise HTTPException(status_code=409, detail="Approval decision is invalid") from None
        if item is None:
            raise HTTPException(status_code=404, detail="Approval not found")
        return item

    @app.get(
        "/activity",
        response_model=list[ActivityOut],
        dependencies=[Depends(require_local_token)],
    )
    @app.get(
        "/api/v1/activity",
        response_model=list[ActivityOut],
        dependencies=[Depends(require_local_token)],
    )
    def activity(
        event_type: str | None = Query(default=None, min_length=1, max_length=64),
        entity_type: str | None = Query(default=None, min_length=1, max_length=64),
        limit: int = Query(default=50, ge=1, le=100),
        offset: int = Query(default=0, ge=0, le=100_000),
    ):
        return store.list_activity_events(
            event_type=event_type,
            entity_type=entity_type,
            limit=limit,
            offset=offset,
        )

    @app.get("/projects", dependencies=[Depends(require_local_token)])
    @app.get(
        "/api/v1/projects",
        response_model=list[ProjectOut],
        dependencies=[Depends(require_local_token)],
    )
    def projects(limit: int = Query(default=50, ge=1, le=100)):
        return store.list_projects(limit=limit)

    @app.get("/projects/page", dependencies=[Depends(require_local_token)])
    @app.get("/api/v1/projects/page", dependencies=[Depends(require_local_token)])
    def project_page(
        limit: int = Query(default=50, ge=1, le=100),
        before: str | None = Query(default=None, max_length=512),
    ):
        try:
            return store.list_projects_page(limit=limit, before=before)
        except ValueError:
            raise HTTPException(status_code=422, detail="Invalid project page cursor or limit") from None

    @app.post("/projects", dependencies=[Depends(require_local_token)])
    @app.post(
        "/api/v1/projects",
        response_model=ProjectOut,
        dependencies=[Depends(require_local_token)],
    )
    def create_project(payload: ProjectIn):
        return store.create_project(payload.name.strip(), payload.description)

    @app.patch("/projects/{project_id}", dependencies=[Depends(require_local_token)])
    @app.patch(
        "/api/v1/projects/{project_id}",
        response_model=ProjectOut,
        dependencies=[Depends(require_local_token)],
    )
    def update_project(project_id: UUID, payload: ProjectPatch):
        changes = payload.model_dump(exclude_unset=True)
        if not changes:
            raise HTTPException(status_code=422, detail="At least one project field is required")
        try:
            item = store.update_project(project_id, changes)
        except ValueError as error:
            if str(error) == "Project name already exists":
                raise HTTPException(status_code=409, detail="Project name already exists") from None
            raise HTTPException(status_code=422, detail="Invalid project update") from None
        if item is None:
            raise HTTPException(status_code=404, detail="Project not found")
        return item

    @app.get(
        "/projects/{project_name}/context",
        dependencies=[Depends(require_local_token)],
    )
    @app.get(
        "/api/v1/projects/{project_name}/context",
        dependencies=[Depends(require_local_token)],
    )
    def project_context(
        project_name: str,
        memory_limit: int = Query(default=8, ge=1, le=20),
    ):
        try:
            return store.get_project_context(
                project_name,
                memory_limit=memory_limit,
            )
        except ValueError:
            raise HTTPException(status_code=404, detail="Project not found") from None

    @app.get("/tasks", dependencies=[Depends(require_local_token)])
    @app.get(
        "/api/v1/tasks",
        response_model=list[TaskOut],
        dependencies=[Depends(require_local_token)],
    )
    def tasks(
        project_name: str | None = Query(default=None, max_length=200),
        limit: int = Query(default=50, ge=1, le=100),
    ):
        return store.list_tasks(project_name=project_name, limit=limit)

    @app.get("/tasks/page", dependencies=[Depends(require_local_token)])
    @app.get("/api/v1/tasks/page", dependencies=[Depends(require_local_token)])
    def task_page(
        project_name: str | None = Query(default=None, max_length=200),
        limit: int = Query(default=50, ge=1, le=100),
        before: str | None = Query(default=None, max_length=512),
    ):
        try:
            return store.list_tasks_page(
                project_name=project_name,
                limit=limit,
                before=before,
            )
        except ValueError:
            raise HTTPException(status_code=422, detail="Invalid task page cursor or limit") from None

    @app.post("/tasks", dependencies=[Depends(require_local_token)])
    @app.post(
        "/api/v1/tasks",
        response_model=TaskOut,
        dependencies=[Depends(require_local_token)],
    )
    def create_task(payload: TaskIn):
        try:
            return store.create_task(
                title=payload.title.strip(),
                project_name=payload.project_name,
                description=payload.description,
                priority=payload.priority,
            )
        except ValueError:
            raise HTTPException(status_code=404, detail="Project not found") from None

    @app.patch("/tasks/{task_id}", dependencies=[Depends(require_local_token)])
    @app.patch(
        "/api/v1/tasks/{task_id}",
        dependencies=[Depends(require_local_token)],
    )
    def update_task(task_id: UUID, payload: TaskPatch):
        changes = payload.model_dump(exclude_unset=True)
        if not changes:
            raise HTTPException(status_code=422, detail="At least one task field is required")
        try:
            item = store.update_task(task_id, changes)
        except ValueError:
            raise HTTPException(status_code=422, detail="Invalid task update") from None
        if item is None:
            raise HTTPException(status_code=404, detail="Task not found")
        return item

    @app.delete("/tasks/{task_id}", dependencies=[Depends(require_local_token)])
    @app.delete(
        "/api/v1/tasks/{task_id}",
        dependencies=[Depends(require_local_token)],
    )
    def delete_task(task_id: UUID, payload: ConfirmIn):
        if not payload.confirm:
            raise HTTPException(status_code=400, detail="Explicit confirmation required")
        if not store.delete_task(task_id):
            raise HTTPException(status_code=404, detail="Task not found")
        return {"deleted": True, "id": str(task_id)}


    @app.get(
        "/conversations",
        dependencies=[Depends(require_local_token)],
    )
    @app.get(
        "/api/v1/conversations",
        dependencies=[Depends(require_local_token)],
    )
    def conversations(limit: int = Query(default=50, ge=1, le=100)):
        return store.list_conversations(limit=limit)

    @app.post(
        "/conversations",
        status_code=201,
        dependencies=[Depends(require_local_token)],
    )
    @app.post(
        "/api/v1/conversations",
        status_code=201,
        dependencies=[Depends(require_local_token)],
    )
    def create_conversation(payload: ConversationIn):
        return store.create_conversation(payload.title.strip())

    @app.patch(
        "/conversations/{conversation_id}",
        dependencies=[Depends(require_local_token)],
    )
    @app.patch(
        "/api/v1/conversations/{conversation_id}",
        dependencies=[Depends(require_local_token)],
    )
    def rename_conversation(conversation_id: UUID, payload: ConversationPatch):
        item = store.rename_conversation(conversation_id, payload.title.strip())
        if item is None:
            raise HTTPException(status_code=404, detail="Conversation not found")
        return item

    @app.delete(
        "/conversations/{conversation_id}",
        dependencies=[Depends(require_local_token)],
    )
    @app.delete(
        "/api/v1/conversations/{conversation_id}",
        dependencies=[Depends(require_local_token)],
    )
    def delete_conversation(conversation_id: UUID, payload: ConfirmIn):
        if not payload.confirm:
            raise HTTPException(status_code=400, detail="Explicit confirmation required")
        try:
            deleted = store.delete_conversation(conversation_id)
        except ConversationTurnInProgress:
            raise HTTPException(
                status_code=409,
                detail="A response is being generated for this conversation.",
            ) from None
        if not deleted:
            raise HTTPException(status_code=404, detail="Conversation not found")
        return {"deleted": True, "id": str(conversation_id)}

    @app.get(
        "/conversations/{conversation_id}/messages",
        dependencies=[Depends(require_local_token)],
    )
    @app.get(
        "/api/v1/conversations/{conversation_id}/messages",
        dependencies=[Depends(require_local_token)],
    )
    def conversation_messages(
        conversation_id: UUID,
        limit: int = Query(default=50, ge=1, le=100),
        before: str | None = Query(default=None, min_length=1, max_length=256),
    ):
        try:
            page = store.list_conversation_messages(
                conversation_id, limit=limit, before=before
            )
        except ValueError:
            raise HTTPException(status_code=422, detail="Invalid message cursor") from None
        if page is None:
            raise HTTPException(status_code=404, detail="Conversation not found")
        return page


    @app.get("/providers", dependencies=[Depends(require_local_token)])
    @app.get("/api/v1/providers", dependencies=[Depends(require_local_token)])
    def providers():
        return {"providers": store.list_providers()}

    @app.post(
        "/conversations/{conversation_id}/messages",
        dependencies=[Depends(require_local_token)],
    )
    @app.post(
        "/api/v1/conversations/{conversation_id}/messages",
        dependencies=[Depends(require_local_token)],
    )
    def send_conversation_message(
        conversation_id: UUID,
        payload: ConversationMessageIn,
    ):
        try:
            return store.conversation_chat(
                conversation_id,
                payload.prompt,
                payload.request_id,
                project_name=payload.project_name,
                preferred_provider=payload.preferred_provider,
                preferred_model=payload.preferred_model,
                allow_cloud_fallback=payload.allow_cloud_fallback,
            )
        except Exception as exc:
            # Provider/network/database errors must not escape with credentials,
            # prompts, URLs or internal exception text in the HTTP response.
            raise _chat_http_error(exc) from None

    @app.post(
        "/conversations/{conversation_id}/messages/stream",
        dependencies=[Depends(require_local_token)],
    )
    @app.post(
        "/api/v1/conversations/{conversation_id}/messages/stream",
        dependencies=[Depends(require_local_token)],
    )
    def stream_conversation_message(
        conversation_id: UUID,
        payload: ConversationMessageIn,
        request: Request,
    ):
        async def events():
            # Keep SQLAlchemy Session and Core's synchronous stream generator on
            # one worker. A separate disconnect poll closes the provider
            # response while next() is blocked on network I/O.
            executor = ThreadPoolExecutor(
                max_workers=1, thread_name_prefix="rhm-chat-stream"
            )
            cancellation = StreamCancellation()
            stream = iter(store.stream_conversation_chat(
                conversation_id,
                payload.prompt,
                payload.request_id,
                project_name=payload.project_name,
                preferred_provider=payload.preferred_provider,
                preferred_model=payload.preferred_model,
                allow_cloud_fallback=payload.allow_cloud_fallback,
                cancellation=cancellation,
            ))
            finished = object()
            pending_next = None

            def next_item():
                try:
                    return next(stream)
                except StopIteration:
                    return finished

            loop = asyncio.get_running_loop()
            try:
                while True:
                    if await request.is_disconnected():
                        cancellation.cancel()
                        break
                    pending_next = loop.run_in_executor(executor, next_item)
                    disconnected = False
                    while not pending_next.done():
                        await asyncio.sleep(0.05)
                        if await request.is_disconnected():
                            cancellation.cancel()
                            disconnected = True
                            break
                    if disconnected:
                        try:
                            await asyncio.wait_for(
                                asyncio.shield(pending_next),
                                timeout=5.0,
                            )
                        except (asyncio.TimeoutError, StreamCancelled, RuntimeError):
                            pass
                        break
                    try:
                        item = await pending_next
                    except StreamCancelled:
                        break
                    pending_next = None
                    if item is finished:
                        break
                    data = json.dumps(
                        item["data"], ensure_ascii=False, separators=(",", ":")
                    )
                    yield f"event: {item['event']}\ndata: {data}\n\n"
            except StreamCancelled:
                # Normal control flow for an explicit client cancellation.
                pass
            except (ValueError, RuntimeError) as exc:
                error = _chat_http_error(exc)
                data = json.dumps({"detail": error.detail}, ensure_ascii=False)
                yield f"event: error\ndata: {data}\n\n"
            except Exception:
                data = json.dumps(
                    {"detail": "Unable to complete the streaming chat request."},
                    ensure_ascii=False,
                )
                yield f"event: error\ndata: {data}\n\n"
            finally:
                cancellation.cancel()
                try:
                    if pending_next is not None and not pending_next.done():
                        try:
                            await asyncio.wait_for(
                                asyncio.shield(pending_next),
                                timeout=5.0,
                            )
                        except (asyncio.TimeoutError, StreamCancelled, RuntimeError):
                            # Never make FastAPI's event loop wait forever for a
                            # provider transport that ignores connection close.
                            pass
                    close_future = loop.run_in_executor(executor, stream.close)
                    try:
                        await asyncio.wait_for(
                            asyncio.shield(close_future),
                            timeout=5.0,
                        )
                    except (asyncio.TimeoutError, StreamCancelled, RuntimeError):
                        # The worker may still be unwinding; shutdown is explicitly
                        # non-blocking so disconnect cleanup cannot stall the app.
                        pass
                finally:
                    executor.shutdown(wait=False, cancel_futures=True)

        return StreamingResponse(
            events(),
            media_type="text/event-stream",
            headers={
                "Cache-Control": "no-cache",
                "X-Accel-Buffering": "no",
                "Connection": "keep-alive",
            },
        )

    @app.get("/memories", dependencies=[Depends(require_local_token)])
    @app.get(
        "/api/v1/memories",
        dependencies=[Depends(require_local_token)],
    )
    def memories(
        project_name: str | None = Query(default=None, max_length=200),
        include_expired: bool = Query(default=False),
        limit: int = Query(default=50, ge=1, le=100),
        offset: int = Query(default=0, ge=0, le=10_000),
    ):
        try:
            return store.list_memories(
                project_name=project_name,
                include_expired=include_expired,
                limit=limit,
                offset=offset,
            )
        except ValueError:
            raise HTTPException(status_code=404, detail="Project not found") from None

    @app.get("/memories/search", dependencies=[Depends(require_local_token)])
    @app.get(
        "/api/v1/memories/search",
        dependencies=[Depends(require_local_token)],
    )
    def search_memories(
        q: str = Query(min_length=1, max_length=400),
        limit: int = Query(default=10, ge=1, le=100),
    ):
        return store.search_memories(q, limit=limit)

    @app.post("/memories", dependencies=[Depends(require_local_token)])
    @app.post(
        "/api/v1/memories",
        dependencies=[Depends(require_local_token)],
    )
    def create_memory(payload: MemoryIn):
        import json as json_module

        if len(payload.metadata) > 50 or len(
            json_module.dumps(payload.metadata, ensure_ascii=False)
        ) > 8_192:
            raise HTTPException(status_code=422, detail="Memory metadata is too large")
        try:
            return store.create_memory(
                content=payload.content.strip(),
                kind=payload.kind,
                importance=payload.importance,
                confidence=payload.confidence,
                project_name=payload.project_name,
                source=payload.source.strip(),
                metadata=payload.metadata,
                expires_at=payload.expires_at,
            )
        except ValueError as exc:
            status_code = 404 if str(exc).startswith("Project not found") else 422
            raise HTTPException(
                status_code=status_code,
                detail="Project not found" if status_code == 404 else "Invalid memory input",
            ) from None

    @app.get("/memories/{memory_id}", dependencies=[Depends(require_local_token)])
    @app.get(
        "/api/v1/memories/{memory_id}",
        dependencies=[Depends(require_local_token)],
    )
    def get_memory(memory_id: UUID):
        item = store.get_memory(memory_id)
        if item is None:
            raise HTTPException(status_code=404, detail="Memory not found")
        return item

    @app.patch("/memories/{memory_id}", dependencies=[Depends(require_local_token)])
    @app.patch(
        "/api/v1/memories/{memory_id}",
        dependencies=[Depends(require_local_token)],
    )
    def update_memory(memory_id: UUID, payload: MemoryPatch):
        changes = payload.model_dump(exclude_unset=True)
        if not changes:
            raise HTTPException(status_code=422, detail="No memory fields supplied")
        for field, value in changes.items():
            if value is None and field != "expires_at":
                raise HTTPException(status_code=422, detail="Memory fields cannot be null")
        if "content" in changes:
            changes["content"] = changes["content"].strip()
        if "source" in changes and changes["source"] is not None:
            changes["source"] = changes["source"].strip()
        try:
            item = store.update_memory(memory_id, changes)
        except ValueError:
            raise HTTPException(
                status_code=409,
                detail="Memory conflicts with an existing item or is invalid",
            ) from None
        if item is None:
            raise HTTPException(status_code=404, detail="Memory not found")
        return item

    @app.delete("/memories/{memory_id}", dependencies=[Depends(require_local_token)])
    @app.delete(
        "/api/v1/memories/{memory_id}",
        dependencies=[Depends(require_local_token)],
    )
    def remove_memory(
        memory_id: UUID,
        payload: ConfirmIn,
        confirm: bool = Query(default=False),
    ):
        if not confirm or not payload.confirm:
            raise HTTPException(status_code=400, detail="Explicit confirmation required")
        if not store.delete_memory(memory_id):
            raise HTTPException(status_code=404, detail="Memory not found")
        return {"deleted": True, "id": str(memory_id)}

    return app


class _EmbeddedServer:
    def __init__(self) -> None:
        self.lock = threading.RLock()
        self.server: uvicorn.Server | None = None
        self.thread: threading.Thread | None = None
        self.store: AndroidCoreStore | None = None
        self.failure_code: str | None = None
        self.host = SERVER_HOST
        self.port = SERVER_PORT

    def _run(self, server: uvicorn.Server) -> None:
        try:
            server.run()
        except Exception as exc:
            # Never surface exception text: it may contain paths or request data.
            with self.lock:
                self.failure_code = type(exc).__name__
        finally:
            # A worker can exit without a stop request (for example, an
            # unexpected Uvicorn failure). Detach and close its store here so
            # provider keys are cleared immediately and SQLite is disposed.
            store = None
            with self.lock:
                if self.server is server:
                    store = self.store
                    self.store = None
                    self.server = None
                    if self.thread is threading.current_thread():
                        self.thread = None
            if store is not None:
                try:
                    store.close()
                except Exception:
                    # Do not leak exception details into logs or status.
                    with self.lock:
                        self.failure_code = self.failure_code or "RuntimeStoreCleanupFailed"

    def start(
        self,
        database_path: str,
        auth_token: str,
        migrations_path: str,
        host: str = SERVER_HOST,
        port: int = SERVER_PORT,
    ) -> dict:
        if host != SERVER_HOST:
            raise ValueError("AndroidServerHostMustBeLoopback")
        if isinstance(port, bool) or not isinstance(port, int) or not 0 <= port <= 65535:
            raise ValueError("AndroidServerPortInvalid")

        with self.lock:
            if self.thread is not None and self.thread.is_alive():
                if self.server is not None and self.server.started:
                    return self.status()
                raise RuntimeError(self.failure_code or "AndroidServerStarting")

            # A previous worker may have exited unexpectedly. Dispose its
            # engine and clear Python-side credentials before replacing the app.
            stale_store = self.store
            self.store = None
            if stale_store is not None:
                stale_store.close()

            self.failure_code = None
            app = create_app(database_path, auth_token, migrations_path)
            self.store = app.state.core_store
            config = uvicorn.Config(
                app,
                host=SERVER_HOST,
                port=port,
                loop="asyncio",
                http="h11",
                lifespan="on",
                access_log=False,
                proxy_headers=False,
                log_level="error",
                timeout_keep_alive=5,
                limit_concurrency=32,
                backlog=64,
            )
            server = uvicorn.Server(config)
            self.server = server
            self.host = SERVER_HOST
            self.port = port
            self.thread = threading.Thread(
                target=self._run,
                args=(server,),
                name="rhm-embedded-fastapi",
                daemon=True,
            )
            self.thread.start()

        deadline = time.monotonic() + STARTUP_TIMEOUT_SECONDS
        while time.monotonic() < deadline:
            if server.started:
                return self.status()
            thread = self.thread
            if thread is None or not thread.is_alive():
                raise RuntimeError(self.failure_code or "AndroidServerExitedDuringStartup")
            time.sleep(0.05)

        server.should_exit = True
        thread = self.thread
        if thread is not None:
            thread.join(timeout=2)
        raise TimeoutError("AndroidServerStartupTimedOut")

    def status(self) -> dict:
        with self.lock:
            running = bool(
                self.server is not None
                and self.server.started
                and self.thread is not None
                and self.thread.is_alive()
            )
            port = self.port
            if running and self.server is not None:
                servers = getattr(self.server, "servers", None) or []
                if servers and servers[0].sockets:
                    port = int(servers[0].sockets[0].getsockname()[1])
            revision = (
                self.store.schema_revision
                if running and self.store is not None
                else "unavailable"
            )
            return {
                "status": "running" if running else "stopped",
                "host": self.host,
                "port": port,
                "storage": "sqlite",
                "core_schema_revision": revision,
            }

    def stop(self) -> dict:
        with self.lock:
            server = self.server
            thread = self.thread
            should_join = bool(
                server is not None and thread is not None and thread.is_alive()
            )
            if should_join:
                server.should_exit = True

        if should_join and thread is not None and server is not None:
            thread.join(timeout=STOP_TIMEOUT_SECONDS)
            if thread.is_alive():
                server.force_exit = True
                thread.join(timeout=2)
            if thread.is_alive():
                raise TimeoutError("AndroidServerStopTimedOut")

        # Also dispose the store if startup failed and the worker exited early.
        with self.lock:
            store = self.store
            self.server = None
            self.thread = None
            self.store = None
            self.failure_code = None
        if store is not None:
            store.close()
        return self.status()


_RUNTIME = _EmbeddedServer()



def configure_cloud_providers_json(credentials_json: str) -> str:
    if _RUNTIME.store is None:
        raise RuntimeError("AndroidServerNotRunning")
    try:
        credentials = json.loads(credentials_json)
    except (TypeError, ValueError):
        raise ValueError("InvalidProviderConfiguration") from None
    configured = _RUNTIME.store.configure_cloud_providers(credentials)
    return json.dumps(configured, separators=(",", ":"))


def configure_dynamic_providers_json(profiles_json: str) -> str:
    if _RUNTIME.store is None:
        raise RuntimeError("AndroidServerNotRunning")
    try:
        payload = json.loads(profiles_json)
        profiles = payload.get("providers") if isinstance(payload, dict) else None
    except (TypeError, ValueError):
        raise ValueError("InvalidDynamicProviderConfiguration") from None
    if not isinstance(profiles, list):
        raise ValueError("InvalidDynamicProviderConfiguration")
    configured = _RUNTIME.store.configure_dynamic_providers(profiles)
    return json.dumps({"configured": len(configured), "providers": configured}, separators=(",", ":"))


def configure_provider_routing_policy_json(policy_json: str) -> str:
    if _RUNTIME.store is None:
        raise RuntimeError("AndroidServerNotRunning")
    try:
        policy = json.loads(policy_json)
    except (TypeError, ValueError):
        raise ValueError("InvalidProviderRoutingPolicy") from None
    if (
        not isinstance(policy, dict)
        or set(policy) != {"cloud_fallback_enabled"}
        or type(policy["cloud_fallback_enabled"]) is not bool
    ):
        raise ValueError("InvalidProviderRoutingPolicy")
    configured = _RUNTIME.store.configure_provider_routing_policy(policy)
    return json.dumps(configured, separators=(",", ":"))


def start_server(database_path: str, auth_token: str, migrations_path: str) -> str:
    return json.dumps(
        _RUNTIME.start(database_path, auth_token, migrations_path),
        separators=(",", ":"),
    )


def stop_server() -> str:
    return json.dumps(_RUNTIME.stop(), separators=(",", ":"))


def server_status_json() -> str:
    return json.dumps(_RUNTIME.status(), separators=(",", ":"))
