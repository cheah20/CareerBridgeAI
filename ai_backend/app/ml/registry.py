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


METRICS = ("accuracy", "precision_macro", "recall_macro", "f1_macro", "top3_accuracy")
DEFAULT_PIPELINE = "Resume career categories"


def needs_reason(current: dict[str, Any] | None, target: dict[str, Any]) -> bool:
    before = (current or {}).get("metrics") or {}
    after = target.get("metrics") or {}
    metrics = dict.fromkeys((*METRICS, *before, *after))
    return any(
        type(before.get(key)) not in (float, int)
        or type(after.get(key)) not in (float, int)
        or after[key] < before[key]
        for key in metrics
    )


def summary(registry: dict[str, Any] | None = None) -> dict[str, Any]:
    registry = registry or load()
    versions = []
    for entry in registry["versions"]:
        dataset = entry.get("dataset") or {}
        size = entry.get("dataset_size") or {}
        count = size.get("train", 0) + size.get("test", 0) if "train" in size and "test" in size else None
        versions.append({
            "version": entry["version"], "status": entry["status"],
            "pipeline": entry.get("pipeline") or DEFAULT_PIPELINE,
            "algorithm": entry.get("algorithm"), "created_at": entry.get("created_at"),
            "dataset": dataset.get("name"), "dataset_size": count,
            "dataset_licence": dataset.get("licence"), "dataset_source": dataset.get("source"),
            "dataset_split": "; ".join(f"{key.capitalize()}: {size[key]}" for key in ("train", "test", "validation") if key in size) or None,
            "dataset_updated_at": dataset.get("updated_at"),
            "metrics": entry.get("metrics") or {},
            "features": entry.get("features"), "notes": entry.get("notes"),
        })
    return {"deployed": registry["deployed"], "rollback_to": rollback_target(registry), "versions": versions}
