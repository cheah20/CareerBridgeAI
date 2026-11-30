from datetime import UTC, datetime, timedelta
from uuid import NAMESPACE_URL, uuid5

from app.agents import admin_patrol
from app.db import supabase as db
from app.ml import registry

SIGNALS = {
    "failed": ("Agent runs", "critical", "A preparation run failed."),
    "stuck": ("Agent runs", "warning", "A preparation run has had no update for at least 10 minutes."),
    "approval": ("Patrol", "info", "Patrol found a preparation awaiting approval."),
    "prep_late": ("Patrol", "warning", "Patrol found an overdue preparation."),
    "request_errors": ("Patrol", "warning", "Patrol found a failed request."),
    "preparation_failed": ("Preparation tasks", "warning", "A preparation task could not finish."),
    "registry_missing": ("Model registry", "warning", "The registry has no usable live model entry."),
    "registry_metrics": ("Model registry", "warning", "The live model has missing evaluation results."),
}


def _pages(table, **query):
    size = 100
    offset = 0
    while True:
        rows = db.select(table, limit=str(size), offset=str(offset), **query)
        yield from rows
        if len(rows) < size:
            return
        offset += size


def list_alerts():
    rows = {}

    def add(kind, source, version, observed_at):
        alert_id = str(uuid5(NAMESPACE_URL, f"careerbridge/alerts/{kind}/{source}/{version}"))
        rows.setdefault(alert_id, {"id": alert_id, "kind": kind, "observed_at": observed_at, "status": "open"})

    cutoff = (datetime.now(UTC) - timedelta(minutes=10)).isoformat()
    for state, kind in (("failed", "failed"), ("running", "stuck")):
        filters = {"updated_at": f"lt.{cutoff}"} if kind == "stuck" else {}
        for row in _pages("agent_runs", select="id,version,updated_at", status=db.eq(state),
                             order="updated_at.desc,id", **filters):
            add(kind, row["id"], row["version"], row["updated_at"])

    for row in _pages("agent_tasks", select="id,attempts,finished_at", state=db.eq("failed"),
                         order="finished_at.desc,id"):
        add("preparation_failed", row["id"], row["attempts"], row["finished_at"])

    patrol = admin_patrol.status()["last_pass"]
    if patrol is not None:
        for row in patrol["findings"]:
            if row["duty"] in SIGNALS:
                add(row["duty"], row["source"], row["version"], patrol["at"])

    version = None
    try:
        data = registry.load()
        version = data["deployed"]
        deployed = registry.deployed_entry(data)
    except (OSError, ValueError, KeyError, TypeError):
        deployed = None
    if deployed is None:
        add("registry_missing", version, 1, None)
    elif any(type((deployed.get("metrics") or {}).get(key)) not in (int, float) for key in registry.METRICS):
        add("registry_metrics", deployed["version"], 1, deployed.get("created_at"))

    for row in _pages("admin_alert_states", select="id,kind,observed_at,status",
                         order="updated_at.desc,id"):
        rows[row["id"]] = row

    return [
        {**row, "service": SIGNALS[row["kind"]][0], "severity": SIGNALS[row["kind"]][1],
         "summary": SIGNALS[row["kind"]][2]}
        for row in rows.values()
    ]
