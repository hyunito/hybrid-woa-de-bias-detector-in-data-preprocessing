import os
import secrets
import time
from contextlib import asynccontextmanager
from threading import Lock
from fastapi import FastAPI, Header, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field
from starlette.exceptions import HTTPException as StarletteHTTPException
from starlette.staticfiles import StaticFiles
import uvicorn

from config import BACKEND_DIR

from routers.dashboard import router as dashboard_router
from routers.configuration import router as configuration_router
from routers.audit import ACTIVE_AUDIT_SESSIONS, router as audit_router
from routers.history import router as history_router
from routers.result import router as result_router
from routers.settings import router as settings_router

FRONTEND_DIST_DIR = os.path.abspath(
    os.path.join(BACKEND_DIR, "..", "frontend", "dist")
)
HEARTBEAT_TIMEOUT_SECONDS = 75
APP_CLIENT_HEARTBEATS = {}
APP_CLIENT_HEARTBEATS_LOCK = Lock()


class AppHeartbeat(BaseModel):
    client_id: str = Field(min_length=1, max_length=128)


@asynccontextmanager
async def lifespan(_):
    yield
    for session in list(ACTIVE_AUDIT_SESSIONS.values()):
        await session.terminate()


class SPAStaticFiles(StaticFiles):
    async def get_response(self, path, scope):
        try:
            return await super().get_response(path, scope)
        except StarletteHTTPException as exc:
            request_path = path.lstrip("/")
            full_request_path = scope.get("path", "").lstrip("/")
            if (
                exc.status_code != 404
                or request_path == "api"
                or request_path.startswith(("api/", "ws/"))
                or full_request_path == "api"
                or full_request_path.startswith(("api/", "ws/"))
            ):
                raise
            return await super().get_response("index.html", scope)


app = FastAPI(
    title="PROBA - Provenance-based Bias Auditor API",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(dashboard_router)
app.include_router(configuration_router)
app.include_router(audit_router)
app.include_router(history_router)
app.include_router(result_router)
app.include_router(settings_router)


@app.post("/api/app/heartbeat", include_in_schema=False)
def register_app_heartbeat(heartbeat: AppHeartbeat):
    with APP_CLIENT_HEARTBEATS_LOCK:
        APP_CLIENT_HEARTBEATS[heartbeat.client_id] = time.monotonic()
    return {"status": "active"}


@app.post("/api/app/heartbeat/close", include_in_schema=False)
def close_app_heartbeat(heartbeat: AppHeartbeat):
    with APP_CLIENT_HEARTBEATS_LOCK:
        APP_CLIENT_HEARTBEATS.pop(heartbeat.client_id, None)
    return {"status": "closed"}


@app.get("/api/app/heartbeat/status", include_in_schema=False)
def app_heartbeat_status():
    now = time.monotonic()
    with APP_CLIENT_HEARTBEATS_LOCK:
        expired = [
            client_id
            for client_id, last_seen in APP_CLIENT_HEARTBEATS.items()
            if now - last_seen > HEARTBEAT_TIMEOUT_SECONDS
        ]
        for client_id in expired:
            del APP_CLIENT_HEARTBEATS[client_id]
        return {"active": bool(APP_CLIENT_HEARTBEATS)}


@app.post("/api/app/shutdown", include_in_schema=False)
def request_app_shutdown(
    request_token: str = Header(default="", alias="X-PROBA-Shutdown-Token"),
):
    shutdown_token = os.environ.get("PROBA_SHUTDOWN_TOKEN", "")
    if not shutdown_token or not secrets.compare_digest(request_token, shutdown_token):
        raise HTTPException(status_code=403, detail="Invalid shutdown token.")
    server = getattr(app.state, "uvicorn_server", None)
    if server is None:
        raise HTTPException(status_code=503, detail="Server shutdown is unavailable.")
    server.should_exit = True
    return {"status": "shutting_down"}


if os.path.isdir(FRONTEND_DIST_DIR):
    app.mount(
        "/",
        SPAStaticFiles(directory=FRONTEND_DIST_DIR, html=True),
        name="frontend",
    )

if __name__ == "__main__":
    server = uvicorn.Server(
        uvicorn.Config(
            app,
            host="127.0.0.1",
            port=8000,
        )
    )
    app.state.uvicorn_server = server
    server.run()
