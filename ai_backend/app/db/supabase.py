"""The one place that talks to Supabase with the backend key. Callers must pass the owner themselves."""

import logging

import httpx

from app.core.config import get_settings

logger = logging.getLogger(__name__)
BUCKET = "resumes"


class StoreUnavailable(Exception):
    pass


class Refused(Exception):
    """The database said no; `code` is its short reason."""

    def __init__(self, code: str):
        super().__init__(code)
        self.code = code


_client: httpx.Client | None = None


def client() -> httpx.Client:
    global _client
    if _client is None:
        s = get_settings()
        if not s.supabase_secret_key:
            raise StoreUnavailable("no backend key")
        _client = httpx.Client(base_url=s.supabase_url.rstrip("/"), timeout=20,
                               headers={"apikey": s.supabase_secret_key,
                                        "Authorization": f"Bearer {s.supabase_secret_key}"})
    return _client


def _send(method: str, path: str, **kw) -> httpx.Response:
    try:
        response = client().request(method, path, **kw)
    except httpx.HTTPError as exc:
        # never log headers or bodies: they can hold keys and personal data
        logger.warning("supabase %s %s failed: %s", method, path.split("?")[0], type(exc).__name__)
        raise StoreUnavailable(path) from None
    if response.status_code >= 500:
        logger.warning("supabase %s %s gave %s", method, path.split("?")[0], response.status_code)
        raise StoreUnavailable(path)
    if response.status_code >= 400:
        try:
            body = response.json()
        except ValueError:
            body = {}
        raise Refused(str(body.get("message") or body.get("code") or response.status_code)[:80])
    return response


def select(table: str, **params) -> list[dict]:
    return _send("GET", f"/rest/v1/{table}", params=params).json()


def one(table: str, **params) -> dict | None:
    rows = select(table, limit="1", **params)
    return rows[0] if rows else None


def insert(table: str, row: dict | list[dict]) -> list[dict]:
    return _send("POST", f"/rest/v1/{table}", json=row, headers={"Prefer": "return=representation"}).json()


def update(table: str, changes: dict, **filters) -> list[dict]:
    # a change with no filter would touch every row
    if not filters:
        raise ValueError("update needs a filter")
    return _send("PATCH", f"/rest/v1/{table}", params=filters, json=changes,
                 headers={"Prefer": "return=representation"}).json()


def delete(table: str, **filters) -> list[dict]:
    if not filters:
        raise ValueError("delete needs a filter")
    return _send("DELETE", f"/rest/v1/{table}", params=filters, headers={"Prefer": "return=representation"}).json()


def rpc(name: str, **args):
    return _send("POST", f"/rest/v1/rpc/{name}", json=args).json()


def upload(path: str, data: bytes, mime: str) -> None:
    _send("POST", f"/storage/v1/object/{BUCKET}/{path}", content=data,
          headers={"Content-Type": mime, "x-upsert": "true"})


def download(path: str) -> bytes:
    return _send("GET", f"/storage/v1/object/{BUCKET}/{path}").content


def remove(path: str) -> None:
    _send("DELETE", f"/storage/v1/object/{BUCKET}/{path}")


def eq(value) -> str:
    return f"eq.{value}"
