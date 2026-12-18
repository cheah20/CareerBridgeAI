import html
import logging
import re
from datetime import UTC, date, datetime, timedelta

import httpx

from app.agents.recruit_tools import extract_job_skills
from app.agents.tools import NoArgs, ToolError
from app.core.config import get_settings
from app.db import supabase as db
from app.matching.roles import load_roles
from app.schemas.jobs import jooble_url

logger = logging.getLogger(__name__)
URL = "https://jooble.org/api/"
# The key allows 100 calls a day, and one call per title stays well under.
TITLES = 20
_TAG = re.compile(r"<[^>]+>")
_tried: date | None = None


def clean(text) -> str:
    return " ".join(html.unescape(_TAG.sub(" ", str(text or ""))).split())


def tag(text: str) -> list[str]:
    try:
        found, _ = extract_job_skills({"job": {"description": text}}, NoArgs())
    except ToolError:
        return []
    return found["required"] + found["nice_to_have"]


def _posted(value) -> str | None:
    try:
        return datetime.fromisoformat(str(value)).replace(tzinfo=UTC).isoformat()
    except ValueError:
        return None


def to_row(job: dict) -> dict | None:
    url, title = str(job.get("link") or ""), clean(job.get("title"))[:200]
    if not jooble_url(url) or not title:
        return None
    snippet = clean(job.get("snippet"))[:500]
    return {"source": "jooble", "source_id": str(job.get("id") or "") or None, "url": url, "title": title,
            "company": clean(job.get("company"))[:200] or None, "location": clean(job.get("location"))[:200] or None,
            "snippet": snippet or None, "salary": clean(job.get("salary"))[:100] or None,
            "posted_at": _posted(job.get("updated")), "skills": tag(f"{title}. {snippet}")}


def _due() -> bool:
    latest = db.select("external_jobs", select="last_seen", order="last_seen.desc", limit="1")
    return not latest or datetime.fromisoformat(latest[0]["last_seen"]) < datetime.now(UTC) - timedelta(hours=20)


def fetch() -> dict:
    global _tried
    # 1. Skip when no key, already tried or not due
    key, today = get_settings().jooble_api_key, datetime.now(UTC).date()
    if not key or _tried == today or not _due():
        return {"saved": 0}
    _tried = today
    # 2. Pick the busiest job titles
    titles = [r["title"] for r in sorted(load_roles(), key=lambda r: -r["postings"]["total"])[:TITLES]]
    # 3. Search Jooble for each title
    rows = {}
    with httpx.Client(timeout=10) as http:
        for title in titles:
            try:
                res = http.post(URL + key, json={"keywords": title, "location": "Malaysia", "page": "1"})
                res.raise_for_status()
                jobs = res.json()["jobs"]
            except httpx.HTTPStatusError as err:
                # 403 or 429 = key refused or daily limit spent, so wait until tomorrow.
                logger.warning("jooble_refused status=%s count=1", err.response.status_code)
                break
            except (httpx.HTTPError, ValueError, KeyError, TypeError):
                logger.warning("jooble_failed count=1")
                break
            for job in jobs or []:
                row = to_row(job)
                if row:
                    rows[row["url"]] = row
    # 4. Save the new listings
    if not rows:
        return {"saved": 0}
    return db.rpc("save_external_jobs", rows=list(rows.values()))


def run() -> dict:
    try:
        return fetch()
    except Exception:  # noqa: BLE001  the outside feed must never stop the rest of the tick
        logger.warning("jooble_failed count=1")
        return {"saved": 0}

