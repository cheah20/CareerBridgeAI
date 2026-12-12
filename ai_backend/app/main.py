"""CareerBridge AI backend entry point."""

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.core.config import get_settings

settings = get_settings()

from app.api import admin, agents, agents_demo, brain, health, home, internal, jobs, seeker, testing, users
from app.core.trace import TraceMiddleware
from app.core.errors import register_error_handlers

app = FastAPI(
    title=settings.app_name,
    version=settings.app_version,
    description="Backend API for the AI Resume and Career Recommendation System.",
)

# Lets the Flutter web app (a different origin) call this API from the browser.
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=False,
    allow_methods=["GET", "POST", "PUT", "DELETE"],
    allow_headers=["Authorization", "Content-Type", "X-Request-ID"],
    expose_headers=["X-Request-ID"],
)

app.add_middleware(TraceMiddleware)

register_error_handlers(app)

app.include_router(health.router)
app.include_router(internal.router)
app.include_router(admin.router)
app.include_router(brain.router)
app.include_router(users.router)
app.include_router(home.router)
app.include_router(jobs.public)
app.include_router(jobs.recruiter)
app.include_router(jobs.seeker)
app.include_router(jobs.admin)
app.include_router(seeker.router)
app.include_router(seeker.agent_router)
app.include_router(seeker.admin_router)

if settings.testing_mode:  # local testing only; see app/api/testing.py
    app.include_router(testing.router)
    app.include_router(agents.router)
    app.include_router(agents_demo.router)

    @app.on_event("startup")
    def _warm_up() -> None:
        """Load the OCR engine and the career model in the background so the first analysis is not slow."""
        import threading

        def load() -> None:
            from app.ml.predict import _load, deployed_version
            from app.services.resume_text import _get_ocr
            _get_ocr()
            _load(deployed_version())

        threading.Thread(target=load, daemon=True).start()

    @app.on_event("startup")
    def _start_heartbeat() -> None:
        import sys

        from app.agents import heartbeat
        # tests drive ticks themselves
        if "pytest" not in sys.modules:
            heartbeat.start(settings.agent_heartbeat_seconds)

    @app.on_event("shutdown")
    def _stop_heartbeat() -> None:
        from app.agents import heartbeat
        heartbeat.stop()
