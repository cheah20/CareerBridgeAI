import logging

from fastapi import HTTPException

from app.agents.store import StaleRun
from app.core import scope
from app.db import recruiter_store
from app.db import supabase as db

logger = logging.getLogger(__name__)


def run(batch: int = 5) -> int:
    done = 0
    for row in db.rpc("pending_auto_reports", batch_size=batch):
        def allowed() -> bool:
            return bool(db.rpc("auto_report_allowed", actor=row["actor"], company=row["company_id"], version=row["version"]))

        try:
            # acts as the member who turned it on; membership and the setting version are checked again
            with scope.use(scope.Scope(row["actor"], "recruiter")):
                if not allowed():
                    continue
                recruiter_store.prepare_rules_report(row["application_id"], row["company_id"], allowed, row["version"])
            done += 1
        except (db.Refused, HTTPException, StaleRun, ValueError):
            logger.warning("auto_report_failed count=1")
    return done
