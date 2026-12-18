"""safe request activity for the brain."""

import logging
import re
import time
import uuid

from starlette.datastructures import Headers, MutableHeaders
from starlette.responses import JSONResponse

from app.agents import activity
from app.db import supabase as db

logger = logging.getLogger(__name__)

_PRIVATE_PATHS = {"/me", "/bug-reports", "/account/deletion-request"}


def _record_error(status: int, protected: bool) -> None:
    event = "request_failed" if status >= 500 else "request_refused"
    event_id = str(uuid.uuid4())
    logger.warning("%s id=%s status=%s count=1", event, event_id, status)
    if not protected:
        return
    try:
        db.insert("admin_audit_events", {"id": event_id, "event": event})
    except Exception:
        logger.warning("audit_unavailable count=1")


class TraceMiddleware:
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.app(scope, receive, send)
        # 1. Pick a request id
        incoming = Headers(scope=scope).get("x-request-id", "")
        request_id = incoming if re.fullmatch(r"[A-Za-z0-9_-]{1,64}", incoming) else uuid.uuid4().hex
        if scope["path"].startswith(("/seeker/", "/recruiter/", "/admin/", "/internal/")):
            request_id = uuid.uuid4().hex
        started = time.perf_counter()
        status, error, sent = 500, "", False

        # 2. Add the id and no-store headers to each response
        async def traced_send(message):
            nonlocal status, sent
            if message["type"] == "http.response.start":
                status = message["status"]
                sent = True
                headers = MutableHeaders(scope=message)
                headers["X-Request-ID"] = request_id
                if (scope["path"].startswith(("/seeker/", "/recruiter/", "/admin/", "/internal/"))
                        or scope["path"] in _PRIVATE_PATHS):
                    headers["Cache-Control"] = "no-store"
            await send(message)

        # 3. Run the app and turn a crash into a 500
        try:
            await self.app(scope, receive, traced_send)
        except Exception as exc:
            error = type(exc).__name__
            status = 500
            if sent:
                raise
            await JSONResponse({"error": {"code": "internal_error",
                                         "message": "Something went wrong. Please try again."}},
                               status_code=500)(scope, receive, traced_send)
        finally:
            # 4. Record failures and pick the interface for the activity log
            route = getattr(scope.get("route"), "path", None)
            if status >= 400:
                protected = bool(route and route.startswith(("/seeker/", "/recruiter/", "/admin/", "/internal/")))
                _record_error(status, protected)
            path = route
            if route and scope["path"] not in {"/health", "/favicon.ico", "/testing/agents/demo", "/testing/agents/system"}:
                interface = "shared"
                if path == "/seeker" or path.startswith("/seeker/"):
                    interface = "job_seeker"
                elif (path in {"/testing/analyse", "/testing/tasks", "/testing/tasks/{task_id}", "/testing/catalog",
                               "/testing/agents/coach", "/testing/agents/runs/{run_id}/candidate"}
                      or path.startswith("/testing/logbook")):
                    interface = "job_seeker"
                elif path in {"/testing/agents/recruitment", "/testing/agents/runs/{run_id}/approve",
                              "/testing/agents/runs/{run_id}/expire"}:
                    interface = "recruiter"
                elif path == "/recruiter" or path.startswith("/recruiter/"):
                    interface = "recruiter"
                elif path == "/admin" or path.startswith("/admin/"):
                    interface = "admin"
                try:
                    activity.record(interface, path, "failed" if status >= 500 else "refused" if status >= 400 else "ok",
                                    error if status >= 500 else "", request_id=request_id,
                                    ms=round((time.perf_counter() - started) * 1000, 2))
                except Exception:
                    pass
