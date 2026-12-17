"""Embedded FastAPI server for the Android local-runtime experiment.

The listener is hard-bound to 127.0.0.1. The public health route reveals only
liveness; all Core routes require a per-process bearer token.
"""

import asyncio
import hmac
import ipaddress
import json
import threading
from concurrent.futures import ThreadPoolExecutor
import time
from contextlib import asynccontextmanager
from datetime import datetime
from typing import Literal
from uuid import UUID

import fastapi
import uvicorn
from fastapi import Depends, FastAPI, Header, HTTPException, Query, Request
from fastapi.responses import JSONResponse, StreamingResponse
from pydantic import BaseModel, ConfigDict, Field

from rhm_android_core import AndroidCoreStore
from rhm.core.chat import ConversationScopeConflict, IdempotencyConflict

SERVER_HOST = "127.0.0.1"
SERVER_PORT = 8765
STARTUP_TIMEOUT_SECONDS = 20.0
STOP_TIMEOUT_SECONDS = 8.0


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


def create_app(database_path: str, auth_token: str, migrations_path: str) -> FastAPI:
    if not isinstance(auth_token, str) or len(auth_token) < 32:
        raise ValueError("AndroidLocalTokenInvalid")

    store = AndroidCoreStore(database_path, migrations_path)
    store.initialize()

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

    @app.get("/projects", dependencies=[Depends(require_local_token)])
    @app.get(
        "/api/v1/projects",
        response_model=list[ProjectOut],
        dependencies=[Depends(require_local_token)],
    )
    def projects(limit: int = Query(default=50, ge=1, le=100)):
        return store.list_projects(limit=limit)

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
        if not store.delete_conversation(conversation_id):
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
        return HTTPException(status_code=502, detail="Cloud AI provider request failed")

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
            # one worker. Starlette may otherwise call next() on different threads.
            executor = ThreadPoolExecutor(
                max_workers=1, thread_name_prefix="rhm-chat-stream"
            )
            stream = iter(store.stream_conversation_chat(
                conversation_id,
                payload.prompt,
                payload.request_id,
                project_name=payload.project_name,
                preferred_provider=payload.preferred_provider,
                preferred_model=payload.preferred_model,
                allow_cloud_fallback=payload.allow_cloud_fallback,
            ))
            finished = object()

            def next_item():
                try:
                    return next(stream)
                except StopIteration:
                    return finished

            loop = asyncio.get_running_loop()
            try:
                while True:
                    if await request.is_disconnected():
                        break
                    item = await loop.run_in_executor(executor, next_item)
                    if item is finished:
                        break
                    data = json.dumps(
                        item["data"], ensure_ascii=False, separators=(",", ":")
                    )
                    yield f"event: {item['event']}\ndata: {data}\n\n"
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
                try:
                    await loop.run_in_executor(executor, stream.close)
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


def start_server(database_path: str, auth_token: str, migrations_path: str) -> str:
    return json.dumps(
        _RUNTIME.start(database_path, auth_token, migrations_path),
        separators=(",", ":"),
    )


def stop_server() -> str:
    return json.dumps(_RUNTIME.stop(), separators=(",", ":"))


def server_status_json() -> str:
    return json.dumps(_RUNTIME.status(), separators=(",", ":"))
