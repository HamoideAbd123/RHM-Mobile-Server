"""Owner-scoped app-private file storage for the embedded Android runtime.

Only a small allowlist of passive document/image types is accepted. File
contents are stored under generated opaque keys; user filenames are metadata
only and never become filesystem paths.
"""

from __future__ import annotations

import hashlib
import os
import re
import uuid
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

from sqlalchemy import text

from rhm.core.audit import record_event
from rhm.models.project import Project

ANDROID_LOCAL_OWNER_ID = "android-local-owner-v1"
MAX_FILE_BYTES = 10 * 1024 * 1024

_ALLOWED = {
    "application/pdf": {".pdf"},
    "text/plain": {".txt", ".md", ".csv", ".json"},
    "image/png": {".png"},
    "image/jpeg": {".jpg", ".jpeg"},
    "image/webp": {".webp"},
}
_NAME_CONTROL = re.compile(r"[\x00-\x1f\x7f]")


def _safe_original_name(value: str, media_type: str) -> str:
    if not isinstance(value, str):
        raise ValueError("File name is invalid")
    if len(value) > 500 or _NAME_CONTROL.search(value):
        raise ValueError("File name is invalid")
    if "/" in value or "\\" in value or value in {"", ".", ".."}:
        raise ValueError("File name cannot contain a path")
    name = value.strip()
    if not name or len(name) > 180:
        raise ValueError("File name length is invalid")
    suffix = Path(name).suffix.lower()
    allowed_extensions = _ALLOWED.get(media_type)
    if allowed_extensions is None or suffix not in allowed_extensions:
        raise ValueError("File extension does not match an allowed media type")
    lowered = name.lower()
    if lowered.endswith((".html", ".htm", ".svg", ".xml", ".js", ".apk", ".dex", ".so", ".sh", ".py", ".exe")):
        raise ValueError("Active or executable files are not accepted")
    return name


def _validate_content(data: bytes, media_type: str) -> None:
    if not isinstance(data, bytes) or not 1 <= len(data) <= MAX_FILE_BYTES:
        raise ValueError("File size must be between 1 byte and 10 MiB")
    if media_type == "application/pdf":
        if not data.startswith(b"%PDF-"):
            raise ValueError("PDF signature is invalid")
        return
    if media_type == "image/png":
        if not data.startswith(b"\x89PNG\r\n\x1a\n"):
            raise ValueError("PNG signature is invalid")
        return
    if media_type == "image/jpeg":
        if not data.startswith(b"\xff\xd8\xff"):
            raise ValueError("JPEG signature is invalid")
        return
    if media_type == "image/webp":
        if len(data) < 12 or data[:4] != b"RIFF" or data[8:12] != b"WEBP":
            raise ValueError("WebP signature is invalid")
        return
    if media_type == "text/plain":
        if b"\x00" in data[:8192]:
            raise ValueError("Binary content is not accepted as text")
        try:
            decoded = data.decode("utf-8-sig")
        except UnicodeDecodeError:
            raise ValueError("Text files must use UTF-8 encoding") from None
        probe = decoded.lstrip()[:512].lower()
        if probe.startswith(("<!doctype html", "<html", "<svg", "<?xml")):
            raise ValueError("Markup documents are not accepted as plain text")
        return
    raise ValueError("Media type is not supported")


class AndroidLocalFileStore:
    def __init__(self, core_store, files_directory: str | os.PathLike[str]):
        self._core = core_store
        self._root = Path(files_directory).expanduser().resolve()
        self._root.mkdir(parents=True, exist_ok=True)
        os.chmod(self._root, 0o700)

    def _path_for_key(self, storage_key: str) -> Path:
        if not re.fullmatch(r"[a-f0-9]{32}", storage_key):
            raise ValueError("File storage key is invalid")
        path = (self._root / storage_key).resolve()
        if path.parent != self._root:
            raise ValueError("File path escaped the private storage directory")
        return path

    @staticmethod
    def _metadata(row: Any) -> dict:
        return {
            "file_id": str(row["file_id"]),
            "project_id": _uuid_string(row["project_id"]) if row["project_id"] else None,
            "name": row["original_name"],
            "media_type": row["media_type"],
            "size_bytes": int(row["size_bytes"]),
            "sha256": row["sha256"],
            "created_at": row["created_at"],
            "previewable": row["media_type"] in {
                "text/plain", "image/png", "image/jpeg", "image/webp", "application/pdf"
            },
        }

    def reconcile_orphaned_blobs(
        self,
        *,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> int:
        """Remove completed blob files that have no committed metadata row."""
        with self._core.session() as db:
            rows = db.execute(
                text("SELECT storage_key FROM local_files WHERE owner_id=:owner"),
                {"owner": owner_id},
            ).all()
        referenced = {row[0] for row in rows}
        removed = 0
        for entry in self._root.iterdir():
            if (
                entry.is_file()
                and not entry.is_symlink()
                and re.fullmatch(r"[a-f0-9]{32}", entry.name)
                and entry.name not in referenced
            ):
                entry.unlink(missing_ok=True)
                removed += 1
        return removed

    def upload(
        self,
        *,
        original_name: str,
        media_type: str,
        data: bytes,
        project_id: uuid.UUID | None = None,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict:
        safe_name = _safe_original_name(original_name, media_type)
        _validate_content(data, media_type)
        if project_id is not None:
            with self._core.session() as db:
                if db.get(Project, project_id) is None:
                    raise ValueError("Project not found")

        file_id = uuid.uuid4()
        storage_key = uuid.uuid4().hex
        destination = self._path_for_key(storage_key)
        temporary = self._path_for_key(uuid.uuid4().hex)
        digest = hashlib.sha256(data).hexdigest()
        now = datetime.now(UTC).isoformat()

        try:
            with temporary.open("xb") as output:
                output.write(data)
                output.flush()
                os.fsync(output.fileno())
            os.chmod(temporary, 0o600)
            os.replace(temporary, destination)

            with self._core.session() as db:
                db.execute(
                    text(
                        """
                        INSERT INTO local_files (
                            file_id, owner_id, project_id, original_name,
                            media_type, size_bytes, sha256, storage_key, created_at
                        ) VALUES (
                            :file_id, :owner, :project, :name,
                            :media_type, :size, :sha256, :storage_key, :created
                        )
                        """
                    ),
                    {
                        "file_id": str(file_id),
                        "owner": owner_id,
                        "project": project_id.hex if project_id else None,
                        "name": safe_name,
                        "media_type": media_type,
                        "size": len(data),
                        "sha256": digest,
                        "storage_key": storage_key,
                        "created": now,
                    },
                )
                record_event(
                    db,
                    event_type="file",
                    actor="user",
                    action="file.uploaded",
                    entity_type="file",
                    entity_id=None,
                    payload={
                        "file_id": str(file_id),
                        "name": safe_name,
                        "media_type": media_type,
                        "size_bytes": len(data),
                        "sha256": digest,
                        "project_id": _uuid_string(project_id) if project_id else None,
                    },
                )
                db.commit()
        except Exception:
            temporary.unlink(missing_ok=True)
            destination.unlink(missing_ok=True)
            raise
        return self.get(file_id, owner_id=owner_id)

    def list(
        self,
        *,
        project_id: uuid.UUID | None = None,
        limit: int = 50,
        offset: int = 0,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> list[dict]:
        if not 1 <= limit <= 100 or not 0 <= offset <= 100000:
            raise ValueError("File pagination is invalid")
        query = "SELECT * FROM local_files WHERE owner_id=:owner"
        params: dict[str, Any] = {"owner": owner_id, "limit": limit, "offset": offset}
        if project_id is not None:
            query += " AND project_id=:project"
            params["project"] = project_id.hex
        query += " ORDER BY created_at DESC, file_id LIMIT :limit OFFSET :offset"
        with self._core.session() as db:
            rows = db.execute(text(query), params).mappings().all()
            return [self._metadata(row) for row in rows]

    def get(self, file_id: uuid.UUID, *, owner_id: str = ANDROID_LOCAL_OWNER_ID) -> dict | None:
        with self._core.session() as db:
            row = db.execute(
                text(
                    "SELECT * FROM local_files "
                    "WHERE owner_id=:owner AND file_id=:file_id"
                ),
                {"owner": owner_id, "file_id": str(file_id)},
            ).mappings().first()
            if row is None:
                return None
            return self._metadata(row)

    def open_path(
        self,
        file_id: uuid.UUID,
        *,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> tuple[Path, dict] | None:
        with self._core.session() as db:
            row = db.execute(
                text(
                    "SELECT * FROM local_files "
                    "WHERE owner_id=:owner AND file_id=:file_id"
                ),
                {"owner": owner_id, "file_id": str(file_id)},
            ).mappings().first()
            if row is None:
                return None
            metadata = self._metadata(row)
            path = self._path_for_key(row["storage_key"])
            if not path.is_file() or path.stat().st_size != metadata["size_bytes"]:
                raise ValueError("Stored file is missing or has an invalid size")
            digest = hashlib.sha256()
            with path.open("rb") as handle:
                while True:
                    chunk = handle.read(1024 * 1024)
                    if not chunk:
                        break
                    digest.update(chunk)
            if digest.hexdigest() != metadata["sha256"]:
                raise ValueError("Stored file integrity check failed")
            return path, metadata

    def delete(
        self,
        file_id: uuid.UUID,
        *,
        confirmed: bool,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> bool:
        if not confirmed:
            raise ValueError("Explicit file deletion confirmation is required")
        with self._core.session() as db:
            row = db.execute(
                text(
                    "SELECT * FROM local_files "
                    "WHERE owner_id=:owner AND file_id=:file_id"
                ),
                {"owner": owner_id, "file_id": str(file_id)},
            ).mappings().first()
            if row is None:
                return False
            path = self._path_for_key(row["storage_key"])
            db.execute(
                text(
                    "DELETE FROM local_files "
                    "WHERE owner_id=:owner AND file_id=:file_id"
                ),
                {"owner": owner_id, "file_id": str(file_id)},
            )
            record_event(
                db,
                event_type="file",
                actor="user",
                action="file.deleted",
                entity_type="file",
                payload={
                    "file_id": str(file_id),
                    "name": row["original_name"],
                    "sha256": row["sha256"],
                },
            )
            db.commit()
        path.unlink(missing_ok=True)
        return True


def _uuid_string(value: object) -> str | None:
    if value is None:
        return None
    raw = str(value)
    try:
        return str(uuid.UUID(hex=raw)) if len(raw) == 32 else str(uuid.UUID(raw))
    except (TypeError, ValueError, AttributeError):
        return raw
