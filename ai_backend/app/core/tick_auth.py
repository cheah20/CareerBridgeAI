from functools import lru_cache
from typing import Annotated

import jwt
from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.core.config import Settings, get_settings

ISSUER = "https://token.actions.githubusercontent.com"
JWKS_URL = "https://token.actions.githubusercontent.com/.well-known/jwks"
_bearer = HTTPBearer(auto_error=False)


@lru_cache
def signing_keys():
    return jwt.PyJWKClient(JWKS_URL, cache_jwk_set=True, lifespan=300, timeout=10)


def verify(token: str, settings: Settings) -> dict:
    # 1. Require the OIDC settings
    expected = {
        "repository": settings.tick_oidc_repository,
        "workflow_ref": settings.tick_oidc_workflow_ref,
        "ref": settings.tick_oidc_ref,
    }
    if not settings.tick_oidc_audience or not all(expected.values()):
        raise HTTPException(503, "Scheduled checks are not configured.")
    try:
        # 2. Validate the token header
        header = jwt.get_unverified_header(token)
        if (header.get("alg") != "RS256" or not isinstance(header.get("kid"), str)
                or not header["kid"] or any(k in header for k in ("jku", "x5u", "jwk", "crit"))):
            raise jwt.InvalidTokenError()
        # 3. Verify the signature, issuer and audience
        key = signing_keys().get_signing_key(header["kid"])
        claims = jwt.decode(
            token, key.key, algorithms=["RS256"], issuer=ISSUER,
            audience=settings.tick_oidc_audience,
            options={"require": ["iss", "aud", "exp", "iat", "nbf", "sub", *expected], "strict_aud": True},
        )
        # 4. Match the repository and workflow. Token life must be 600 seconds or less.
        if (any(claims[k] != value for k, value in expected.items())
                or any(type(claims[k]) is not int for k in ("iat", "nbf", "exp"))
                or not 0 < claims["exp"] - claims["iat"] <= 600
                or not isinstance(claims["sub"], str) or not claims["sub"]):
            raise jwt.InvalidTokenError()
        return claims
    except (jwt.PyJWTError, ValueError, TypeError):
        raise HTTPException(401, "Scheduled check authentication failed.",
                            headers={"WWW-Authenticate": "Bearer"}) from None


def require_tick(
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer)],
    settings: Annotated[Settings, Depends(get_settings)],
):
    if credentials is None:
        raise HTTPException(401, "Scheduled check authentication required.")
    return verify(credentials.credentials, settings)
