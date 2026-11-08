"""safe request activity for the brain."""

import re
import time
import uuid

from starlette.datastructures import Headers, MutableHeaders
from starlette.responses import JSONResponse

from app.agents import activity


class TraceMiddleware:
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.app(scope, receive, send)
        incoming = Headers(scope=scope).get("x-request-id", "")
        request_id = incoming if re.fullmatch(r"[A-Za-z0-9_-]{1,64}", incoming) else uuid.uuid4().hex
        started = time.perf_counter()
        status, error, sent = 500, "", False

        async def traced_send(message):
            nonlocal status, sent
            if message["type"] == "http.response.start":
                status = message["status"]
                sent = True
                MutableHeaders(scope=message)["X-Request-ID"] = request_id
            await send(message)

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
            route = getattr(scope.get("route"), "path", None)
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
