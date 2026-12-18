"""Admin brain: a live, read-only map of what the system did."""

import json
import secrets
from datetime import datetime
from functools import cache
from pathlib import Path
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import HTMLResponse

from app.agents import brain
from app.core.config import get_settings
from app.core.security import require_super_admin

PAGE = Path(__file__).resolve().parent.parent / "agents" / "brain.html"


@cache
def template() -> str:
    # Read the page once. Only the nonce and config change per request.
    return PAGE.read_text(encoding="utf-8")


# Who can open the brain page
brain_viewer = require_super_admin
router = APIRouter(tags=["admin brain"])


@router.get("/admin/brain", dependencies=[Depends(brain_viewer)])
def graph(since: datetime | None = None) -> dict:
    return brain.graph(since)


@router.get("/admin/brain/runs/{run}", dependencies=[Depends(brain_viewer)])
def run_detail(run: UUID) -> dict:
    found = brain.detail(str(run))
    if found is None:
        raise HTTPException(404, "Run not found.")
    return found


@router.get("/brain", include_in_schema=False)
def page() -> HTMLResponse:
    settings = get_settings()
    nonce = secrets.token_urlsafe(16)
    supabase = settings.supabase_url.rstrip("/")
    # Only the public sign-in key is sent to the browser.
    config = json.dumps({"supabase": supabase, "key": settings.supabase_publishable_key}).replace("<", "\\u003c")
    html = template().replace("__NONCE__", nonce).replace("__CONFIG__", config)
    return HTMLResponse(html, headers={
        "Cache-Control": "no-store",
        "Content-Security-Policy": (
            f"default-src 'none'; script-src 'nonce-{nonce}'; style-src 'nonce-{nonce}'; "
            f"connect-src 'self' {supabase}; img-src 'self' data:; base-uri 'none'; form-action 'none'; "
            "frame-ancestors 'none'"),
        "X-Content-Type-Options": "nosniff",
        "Referrer-Policy": "no-referrer",
        "X-Frame-Options": "DENY",
    })
