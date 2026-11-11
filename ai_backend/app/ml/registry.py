"""Model versions: which models exist, how they scored, which one is deployed."""

import json
from datetime import UTC, datetime
from typing import Any

from app.ml.catalog import MODELS_DIR, REGISTRY_FILE

CHANGES_FILE = MODELS_DIR / "deployments.jsonl"


def load() -> dict[str, Any]:
    if REGISTRY_FILE.exists():
        return json.loads(REGISTRY_FILE.read_text(encoding="utf-8"))
    return {"deployed": None, "versions": []}


def save(registry: dict[str, Any]) -> None:
    MODELS_DIR.mkdir(parents=True, exist_ok=True)
    REGISTRY_FILE.write_text(json.dumps(registry, indent=2), encoding="utf-8")


def next_version(registry: dict[str, Any]) -> str:
    return f"v{len(registry['versions']) + 1}"


def deployed_entry(registry: dict[str, Any]) -> dict[str, Any] | None:
    return next((v for v in registry["versions"] if v["version"] == registry["deployed"]), None)


def has(registry: dict[str, Any], version: str) -> bool:
    return any(v["version"] == version for v in registry["versions"])


def rollback_target(registry: dict[str, Any]) -> str | None:
    earlier = [v["version"] for v in registry["versions"] if v["status"] == "previous"]
    return earlier[-1] if earlier else None


def set_deployed(registry: dict[str, Any], version: str) -> None:
    """Deploy one version; the previous one stays available for rollback."""
    if not has(registry, version):
        raise ValueError(f"Unknown model version: {version}")
    for entry in registry["versions"]:
        if entry["version"] == version:
            entry["status"] = "deployed"
        elif entry["status"] == "deployed":
            entry["status"] = "previous"
    registry["deployed"] = version


def change(registry: dict[str, Any], action: str, version: str) -> None:
    previous = registry["deployed"]
    set_deployed(registry, version)
    save(registry)
    MODELS_DIR.mkdir(parents=True, exist_ok=True)
    with CHANGES_FILE.open("a", encoding="utf-8") as f:
        f.write(json.dumps({"timestamp": datetime.now(UTC).isoformat(timespec="seconds"),
                            "action": action, "version": version, "previous": previous}) + "\n")


def summary(registry: dict[str, Any] | None = None) -> dict[str, Any]:
    registry = registry or load()
    return {"deployed": registry["deployed"], "rollback_to": rollback_target(registry), "versions": [
        {"version": v["version"], "status": v["status"], "algorithm": v.get("algorithm"), "created_at": v.get("created_at"),
         "dataset": (v.get("dataset") or {}).get("name"), "metrics": v.get("metrics") or {}} for v in registry["versions"]]}
