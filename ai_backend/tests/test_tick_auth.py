import time
from types import SimpleNamespace

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi import HTTPException

from app.agents import activity, worker
from app.core import tick_auth
from app.core.config import get_settings
from app.main import app


@pytest.fixture
def oidc(monkeypatch):
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    other = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    settings = get_settings().model_copy(update={
        "tick_oidc_audience": "careerbridge-tick",
        "tick_oidc_repository": "example/careerbridge",
        "tick_oidc_workflow_ref": "example/careerbridge/.github/workflows/agent-tick.yml@refs/heads/main",
        "tick_oidc_ref": "refs/heads/main",
    })
    looked_up = []

    class Keys:
        def get_signing_key(self, kid):
            looked_up.append(kid)
            if kid != "local-signing-key":
                raise jwt.PyJWKClientError()
            return SimpleNamespace(key=key.public_key())

    monkeypatch.setattr(tick_auth, "signing_keys", lambda: Keys())

    def token(changes=None, missing=None, headers=None, wrong_key=False, algorithm="RS256"):
        now = int(time.time())
        claims = {
            "iss": tick_auth.ISSUER, "aud": settings.tick_oidc_audience,
            "sub": "repo:example/careerbridge:ref:refs/heads/main", "iat": now, "nbf": now, "exp": now + 300,
            "repository": settings.tick_oidc_repository, "workflow_ref": settings.tick_oidc_workflow_ref,
            "ref": settings.tick_oidc_ref,
        }
        claims.update(changes or {})
        if missing:
            claims.pop(missing)
        return jwt.encode(claims, other if wrong_key else key, algorithm=algorithm,
                          headers={"kid": "local-signing-key", **(headers or {})})

    return settings, token, looked_up


def test_valid_signature_and_claims(oidc):
    settings, token, looked_up = oidc
    assert tick_auth.verify(token(), settings)["repository"] == settings.tick_oidc_repository
    assert looked_up == ["local-signing-key"]


@pytest.mark.parametrize("claim", ["iss", "aud", "exp", "iat", "nbf", "sub", "repository", "workflow_ref", "ref"])
def test_missing_claim(oidc, claim):
    settings, token, _ = oidc
    with pytest.raises(HTTPException) as error:
        tick_auth.verify(token(missing=claim), settings)
    assert error.value.status_code == 401


@pytest.mark.parametrize("changes", [
    {"iss": "https://example.test"}, {"aud": "other"}, {"repository": "other/careerbridge"},
    {"workflow_ref": "example/careerbridge/.github/workflows/other.yml@refs/heads/main"},
    {"ref": "refs/heads/other"}, {"exp": 1}, {"exp": int(time.time()) + 3600},
    {"nbf": int(time.time()) + 300}, {"iat": int(time.time()) + 300}, {"sub": ""},
])
def test_wrong_claim(oidc, changes):
    settings, token, _ = oidc
    with pytest.raises(HTTPException) as error:
        tick_auth.verify(token(changes=changes), settings)
    assert error.value.status_code == 401


def test_wrong_signature(oidc):
    settings, token, _ = oidc
    with pytest.raises(HTTPException):
        tick_auth.verify(token(wrong_key=True), settings)


@pytest.mark.parametrize("headers", [{"jku": "https://example.test/key"}, {"x5u": "https://example.test/key"},
                                     {"jwk": {}}, {"crit": []}, {"kid": "unknown"}])
def test_key_selection(oidc, headers):
    settings, token, looked_up = oidc
    with pytest.raises(HTTPException):
        tick_auth.verify(token(headers=headers), settings)
    assert looked_up == (["unknown"] if headers == {"kid": "unknown"} else [])


def test_wrong_algorithm(oidc):
    settings, token, looked_up = oidc
    with pytest.raises(HTTPException):
        tick_auth.verify(token(algorithm="RS512"), settings)
    assert looked_up == []


def test_unconfigured(oidc):
    settings, token, looked_up = oidc
    with pytest.raises(HTTPException) as error:
        tick_auth.verify(token(), settings.model_copy(update={"tick_oidc_repository": ""}))
    assert error.value.status_code == 503
    assert looked_up == []


def test_tick_requires_oidc(client, monkeypatch, oidc, tmp_path):
    monkeypatch.setattr(activity, "ACTIVITY_FILE", tmp_path / "activity.jsonl")
    settings, token, _ = oidc
    calls = []
    monkeypatch.setattr(worker, "run_tick", lambda: calls.append(True) or {"claimed": 0})
    app.dependency_overrides[get_settings] = lambda: settings
    try:
        assert client.post("/internal/tick").status_code == 401
        assert client.post("/internal/tick", headers={"Authorization": "Bearer " + token(wrong_key=True)}).status_code == 401
        assert calls == []
        response = client.post("/internal/tick", headers={"Authorization": "Bearer " + token()})
        assert response.status_code == 200
        assert response.json() == {"claimed": 0}
        assert calls == [True]
    finally:
        app.dependency_overrides.pop(get_settings, None)


def test_key_client_uses_fixed_github_location(monkeypatch):
    locations = []
    tick_auth.signing_keys.cache_clear()
    monkeypatch.setattr(jwt, "PyJWKClient", lambda url, **kwargs: locations.append(url) or object())
    try:
        tick_auth.signing_keys()
        assert locations == ["https://token.actions.githubusercontent.com/.well-known/jwks"]
    finally:
        tick_auth.signing_keys.cache_clear()


def test_supabase_admin_login_cannot_call_internal_tick(client, monkeypatch, oidc, tmp_path):
    from uuid import uuid4

    from tests.conftest import make_token

    settings, _, looked_up = oidc
    calls = []
    monkeypatch.setattr(activity, "ACTIVITY_FILE", tmp_path / "activity.jsonl")
    monkeypatch.setattr(worker, "run_tick", lambda: calls.append(True) or {})
    app.dependency_overrides[get_settings] = lambda: settings
    try:
        response = client.post("/internal/tick", headers={"Authorization": "Bearer " + make_token(uuid4())})
        assert response.status_code == 401
        assert calls == [] and looked_up == []
    finally:
        app.dependency_overrides.pop(get_settings, None)
