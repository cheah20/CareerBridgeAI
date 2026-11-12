import hmac
from contextlib import contextmanager

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, Response

from app.demo.auth import Auth
from app.demo.guard import APP_URL, SHIM_URL, local_url
from app.demo.postgrest import Catalog, Refused, RpcCatalog, select_query, write_query
from app.demo import storage
from app.demo.errors import sql_error_code


@contextmanager
def identity(connection, role, subject=""):
    from psycopg.pq import TransactionStatus
    if connection.info.transaction_status != TransactionStatus.IDLE:
        raise Refused("transaction_already_open")
    if role not in {"anon", "authenticated", "service_role"}:
        raise Refused("invalid_role")
    with connection.transaction():
        connection.execute("set local role " + role)
        connection.execute("select set_config('request.jwt.claim.sub', %s, true)", (subject,))
        connection.execute("select set_config('request.jwt.claims', json_build_object('sub', %s::text, 'role', %s::text)::text, true)", (subject, role))
        yield


def create_app(connect, publishable, service, url=SHIM_URL):
    local_url(url, SHIM_URL)
    if not publishable or not service or hmac.compare_digest(publishable, service):
        raise ValueError("Distinct generated demo credentials are required.")
    auth = Auth()
    with connect() as connection:
        catalog, rpcs = Catalog(connection), RpcCatalog(connection)
    app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
    app.add_middleware(CORSMiddleware, allow_origins=[APP_URL], allow_methods=["GET", "POST", "PATCH", "DELETE"],
                       allow_headers=["*"], expose_headers=["X-Supabase-Api-Version"])

    @app.middleware("http")
    async def bounded_errors(request, call_next):
        try:
            return await call_next(request)
        except Exception as error:
            return JSONResponse({"msg": "Local demo operation failed.", "code": sql_error_code(error)}, status_code=400,
                                headers={"X-Supabase-Api-Version": "2024-01-01", **(
                                    {"Access-Control-Allow-Origin": APP_URL} if request.headers.get("origin") == APP_URL else {})})

    @app.exception_handler(Refused)
    async def refused(request, error):
        return JSONResponse({"msg": "Local demo request refused.", "code": str(error)}, status_code=400,
                            headers={"X-Supabase-Api-Version": "2024-01-01"})

    def caller(request):
        key = request.headers.get("apikey", "")
        bearer = request.headers.get("authorization", "").removeprefix("Bearer ")
        if hmac.compare_digest(key, service) and hmac.compare_digest(bearer, service):
            return "service_role", "", None
        if not hmac.compare_digest(key, publishable):
            raise Refused("invalid_api_key")
        if not bearer or hmac.compare_digest(bearer, publishable):
            return "anon", "", None
        claims = auth.claims(bearer)
        return "authenticated", claims["sub"], claims

    async def body(request):
        raw = await storage.bounded_bytes(request.stream(), 2 * 1024 * 1024)
        import json
        try:
            result = json.loads(raw)
        except (ValueError, UnicodeDecodeError):
            raise Refused("invalid_json") from None
        return result

    def parameters(request):
        pairs = list(request.query_params.multi_items())
        if len(dict(pairs)) != len(pairs):
            raise Refused("duplicate_parameters")
        return dict(pairs)

    @app.get("/health")
    def health():
        return {"status": "local-demo"}

    @app.get("/auth/v1/.well-known/jwks.json")
    def jwks():
        return auth.jwks()

    @app.api_route("/auth/v1/{operation}", methods=["GET", "POST"])
    async def authentication(operation, request: Request):
        role, subject, claims = caller(request)
        params = parameters(request)
        with connect() as connection:
            if operation == "user" and request.method == "GET" and claims and not params:
                return auth.user(connection, subject)
            if operation == "logout" and request.method == "POST" and claims and set(params) <= {"scope"}:
                auth.logout(connection, claims, params.get("scope", "global"))
                return Response(status_code=204)
            if operation not in {"token", "signup"} or request.method != "POST":
                raise Refused("unsupported_auth_operation")
            data = await body(request)
            if not isinstance(data, dict):
                raise Refused("invalid_auth_body")
            if operation == "signup" and not params:
                user = auth.create_user(connection, data)
                return auth.session(connection, user["id"])
            if operation == "token" and set(params) == {"grant_type"}:
                if params["grant_type"] == "password":
                    return auth.login(connection, data)
                if params["grant_type"] == "refresh_token":
                    return auth.refresh(connection, data)
            raise Refused("unsupported_auth_operation")

    @app.post("/auth/v1/admin/users")
    async def admin_user(request: Request):
        if caller(request)[0] != "service_role" or parameters(request):
            raise Refused("service_required")
        data = await body(request)
        if not isinstance(data, dict):
            raise Refused("invalid_auth_body")
        with connect() as connection:
            return auth.create_user(connection, data, service=True)

    @app.post("/rest/v1/rpc/{name}")
    async def rpc(name, request: Request):
        role, subject, claims = caller(request)
        if role != "service_role" or parameters(request):
            raise Refused("service_required")
        query = rpcs.query(name, await body(request))
        with connect() as connection, identity(connection, role, subject):
            return connection.execute(query.sql, query.values).fetchone()[0]

    @app.api_route("/rest/v1/{table}", methods=["GET", "POST", "PATCH"])
    async def rest(table, request: Request):
        role, subject, claims = caller(request)
        params = parameters(request)
        if request.method != "GET" and role != "service_role":
            raise Refused("service_required")
        query = (select_query(catalog, table, params) if request.method == "GET" else
                 write_query(catalog, table, request.method, params, await body(request)))
        if request.method != "GET" and request.headers.get("prefer", "") not in {"", "return=representation"}:
            raise Refused("unsupported_preference")
        with connect() as connection, identity(connection, role, subject):
            result = connection.execute(query.sql, query.values).fetchone()[0]
        return result

    @app.api_route("/storage/v1/object/{bucket}/{path:path}", methods=["POST", "GET", "DELETE"])
    async def objects(bucket, path, request: Request):
        if caller(request)[0] != "service_role" or parameters(request):
            raise Refused("service_required")
        storage.object_path(bucket, path)
        with connect() as connection:
            if request.method == "GET":
                data, mime = storage.download(connection, bucket, path)
                return Response(data, media_type=mime)
            if request.method == "DELETE":
                storage.remove(connection, bucket, path)
                return {"status": "removed"}
            maximum, mime = storage.limits(connection, bucket, request.headers.get("content-type", ""))
            data = await storage.bounded_bytes(request.stream(), maximum)
            upsert = request.headers.get("x-upsert", "false")
            if upsert not in {"true", "false"}:
                raise Refused("unsupported_upsert")
            storage.upload(connection, bucket, path, data, mime, upsert == "true")
            return {"Key": bucket + "/" + path}

    return app
