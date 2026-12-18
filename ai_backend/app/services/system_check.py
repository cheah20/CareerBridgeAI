from importlib.util import find_spec

import httpx

from app.core.config import get_settings
from app.db import supabase as db
from app.ml import registry


def run() -> list[dict]:
    s = get_settings()
    return [
        _row("api", "API health", "API", _api, s),
        _row("database", "Database", "API", _database, s),
        _row("model", "Deployed ML model", "AI", _model, s),
        _row("deepseek", "DeepSeek reachable", "AI", _deepseek, s),
        _row("jooble", "Jooble key configured", "API", _jooble, s),
        _row("ocr", "OCR available", "AI", _ocr, s),
    ]


def _row(key, label, tag, check, s):
    try:
        detail = check(s)
        return {"key": key, "label": label, "tag": tag, "status": "pass", "detail": detail, "error": None}
    except Exception as err:
        # Show only short messages or the exception type, never a URL or key.
        text = str(err) if isinstance(err, CheckFailed) else f"{type(err).__name__}: check failed."
        return {"key": key, "label": label, "tag": tag, "status": "fail", "detail": None, "error": text}


class CheckFailed(Exception):
    pass


def _api(s):
    return f"{s.app_name} {s.app_version}"


def _database(s):
    try:
        db.select("profiles", select="id", limit="1")
    except (db.StoreUnavailable, db.Refused):
        raise CheckFailed("The database did not answer the read-only test query.") from None
    return "Read-only query answered."


def _model(s):
    reg = registry.load()
    entry = registry.deployed_entry(reg) if reg["deployed"] else None
    if entry is None:
        raise CheckFailed("No model version is deployed.")
    return f"{entry.get('algorithm') or 'Model'} {entry['version']}"


def _deepseek(s):
    if not s.deepseek_api_key:
        raise CheckFailed("DEEPSEEK_API_KEY is not set.")
    # Listing models is free, unlike a chat call, and five seconds is enough.
    res = httpx.get(f"{s.deepseek_base_url.rstrip('/')}/models", timeout=5,
                    headers={"Authorization": f"Bearer {s.deepseek_api_key}"})
    # 401 and 403 mean the configured key was refused.
    if res.status_code in (401, 403):
        raise CheckFailed("DeepSeek refused the configured key.")
    if res.status_code >= 400:
        raise CheckFailed(f"DeepSeek answered with status {res.status_code}.")
    return "DeepSeek answered."


def _jooble(s):
    if not s.jooble_api_key:
        raise CheckFailed("JOOBLE_API_KEY is not set.")
    return "Key is set. No request was made."


def _ocr(s):
    if find_spec("rapidocr") is None:
        raise CheckFailed("The rapidocr package is not installed.")
    return "rapidocr is installed."
