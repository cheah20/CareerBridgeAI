import json
from datetime import UTC, datetime

from app.db import supabase as db
from app.llm import client as llm


def read(actor, view, limit=50, offset=0):
    return db.rpc("admin_read", actor=str(actor), view_name=view, page_size=limit, page_offset=offset)


def usage_this_month(now=None):
    month = (now or datetime.now(UTC)).strftime("%Y-%m")
    totals = {"month": month, "requests": 0, "errors": 0, "prompt_tokens": 0, "completion_tokens": 0,
              "available": True}
    try:
        if not llm.USAGE_LOG.exists():
            return {"month": month, "available": False}
        with llm.USAGE_LOG.open(encoding="utf-8") as stream:
            for line in stream:
                row = json.loads(line)
                if not isinstance(row, dict):
                    raise ValueError()
                if str(row.get("timestamp", "")).startswith(month):
                    if row.get("status") in ("ok", "error"):
                        totals["requests"] += 1
                    if row.get("status") == "error":
                        totals["errors"] += 1
                    for name in ("prompt_tokens", "completion_tokens"):
                        value = row.get(name, 0)
                        if type(value) is not int or value < 0:
                            raise ValueError()
                        totals[name] += value
    except (OSError, ValueError, TypeError):
        return {"month": month, "available": False}
    return totals
