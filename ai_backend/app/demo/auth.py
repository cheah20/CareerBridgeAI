import hashlib
import hmac
import json
import secrets
import time
from uuid import UUID, uuid4

import jwt
from cryptography.hazmat.primitives.asymmetric import ec

from app.demo.guard import SHIM_URL
from app.demo.postgrest import Refused


ISSUER = SHIM_URL + "/auth/v1"


def password_hash(password, salt):
    return hashlib.scrypt(password.encode(), salt=salt, n=16384, r=8, p=1)


def digest(value):
    return hashlib.sha256(value.encode()).digest()


class Auth:
    def __init__(self):
        self.key = ec.generate_private_key(ec.SECP256R1())
        self.kid = str(uuid4())

    def jwks(self):
        key = json.loads(jwt.algorithms.ECAlgorithm.to_jwk(self.key.public_key()))
        key.update(kid=self.kid, alg="ES256", use="sig")
        return {"keys": [key]}

    def claims(self, token):
        try:
            result = jwt.decode(token, self.key.public_key(), algorithms=["ES256"],
                                issuer=ISSUER, audience="authenticated",
                                options={"require": ["sub", "exp", "iss", "aud", "session_id"]})
            UUID(result["sub"])
            UUID(result["session_id"])
            if result.get("role") != "authenticated":
                raise Refused("invalid_session")
            return result
        except (jwt.InvalidTokenError, ValueError, KeyError):
            raise Refused("invalid_session") from None

    def create_user(self, connection, body, service=False):
        email, password = body.get("email"), body.get("password")
        metadata = body.get("user_metadata" if service else "data") or {}
        if (not isinstance(email, str) or len(email) > 254 or not email.endswith("@example.test")
                or not isinstance(password, str) or not 12 <= len(password) <= 1024
                or not isinstance(metadata, dict)):
            raise Refused("invalid_signup")
        role = metadata.get("role", "job_seeker")
        if role not in {"job_seeker", "recruiter"} and not (service and role == "admin"):
            raise Refused("invalid_signup_role")
        # auth metadata never grants admin; promotion remains a backend profile mutation
        safe_metadata = {"role": "job_seeker" if role == "admin" else role,
                         "full_name": "Fictional demo account"}
        user_id, salt = str(uuid4()), secrets.token_bytes(16)
        connection.execute("select pg_advisory_xact_lock(hashtextextended(%s, 0))", (email.lower(),))
        if connection.execute("select id from auth.users where lower(email)=lower(%s)", (email,)).fetchone():
            raise Refused("account_exists")
        connection.execute("insert into auth.users(id,email,raw_user_meta_data) values (%s,%s,%s::jsonb)",
                           (user_id, email.lower(), json.dumps(safe_metadata)))
        connection.execute("insert into demo.passwords(user_id,salt,digest) values (%s,%s,%s)",
                           (user_id, salt, password_hash(password, salt)))
        return self.user(connection, user_id)

    def user(self, connection, user_id):
        row = connection.execute("""
            select u.id, u.email, u.raw_user_meta_data, p.created_at
            from auth.users u join demo.passwords p on p.user_id=u.id where u.id=%s
        """, (user_id,)).fetchone()
        if not row:
            raise Refused("invalid_session")
        created = row[3].isoformat()
        return {"id": str(row[0]), "aud": "authenticated", "role": "authenticated", "email": row[1],
                "app_metadata": {"provider": "email", "providers": ["email"]},
                "user_metadata": row[2], "created_at": created, "updated_at": created,
                "email_confirmed_at": created, "is_anonymous": False}

    def session(self, connection, user_id, session_id=None):
        session_id = session_id or str(uuid4())
        refresh = secrets.token_urlsafe(48)
        connection.execute("""
            insert into demo.sessions(id,user_id,refresh_digest,expires_at)
            values (%s,%s,%s,now()+interval '7 days')
            on conflict (id) do update set refresh_digest=excluded.refresh_digest,
              expires_at=excluded.expires_at
        """, (session_id, user_id, digest(refresh)))
        user = self.user(connection, user_id)
        now = int(time.time())
        access = jwt.encode({"sub": user_id, "aud": "authenticated", "role": "authenticated",
                             "iss": ISSUER, "iat": now, "exp": now + 300,
                             "session_id": session_id, "email": user["email"]},
                            self.key, algorithm="ES256", headers={"kid": self.kid})
        return {"access_token": access, "token_type": "bearer", "expires_in": 300,
                "refresh_token": refresh, "user": user}

    def login(self, connection, body):
        email, password = body.get("email"), body.get("password")
        if not isinstance(email, str) or not isinstance(password, str) or len(password) > 1024:
            raise Refused("invalid_credentials")
        row = connection.execute("""
            select p.user_id,p.salt,p.digest from demo.passwords p
            join auth.users u on u.id=p.user_id where lower(u.email)=lower(%s)
        """, (email,)).fetchone()
        salt = bytes(row[1]) if row else secrets.token_bytes(16)
        expected = bytes(row[2]) if row else secrets.token_bytes(64)
        valid = hmac.compare_digest(password_hash(password, salt), expected)
        if not row or not valid:
            raise Refused("invalid_credentials")
        return self.session(connection, str(row[0]))

    def refresh(self, connection, body):
        refresh = body.get("refresh_token")
        if not isinstance(refresh, str) or not refresh or len(refresh) > 1024:
            raise Refused("invalid_session")
        row = connection.execute("""
            select id,user_id from demo.sessions
            where refresh_digest=%s and expires_at>now() for update
        """, (digest(refresh),)).fetchone()
        if not row:
            raise Refused("invalid_session")
        return self.session(connection, str(row[1]), str(row[0]))

    def logout(self, connection, claims, scope):
        if scope not in {"local", "global", "others"}:
            raise Refused("unsupported_logout_scope")
        if scope == "local":
            connection.execute("delete from demo.sessions where id=%s and user_id=%s",
                               (claims["session_id"], claims["sub"]))
        elif scope == "global":
            connection.execute("delete from demo.sessions where user_id=%s", (claims["sub"],))
        else:
            connection.execute("delete from demo.sessions where user_id=%s and id<>%s",
                               (claims["sub"], claims["session_id"]))
