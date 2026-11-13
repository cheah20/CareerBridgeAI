import secrets
import shutil
import socket
from pathlib import Path
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

from app.demo.cluster import Cluster
from app.demo.guard import SHIM_URL
from app.demo.postgrest import Catalog, Refused, RpcCatalog, RPCS, select_query
from app.demo.server import create_app, identity
from app.demo import storage


@pytest.fixture
def cluster(tmp_path, monkeypatch):
    missing = [name for name in ("initdb", "pg_ctl", "psql") if not shutil.which(name)]
    if missing:
        pytest.skip("Real Postgres integration requires missing executables: " + ", ".join(missing))
    import psycopg
    original = socket.socket.connect
    def local_only(sock, address):
        if sock.family != socket.AF_UNIX:
            raise AssertionError("Integration tests permit only the private Postgres socket.")
        return original(sock, address)
    monkeypatch.setattr(socket.socket, "connect", local_only)
    tmp_path.chmod(0o700)
    cluster = Cluster(tmp_path)
    cluster.start()
    try:
        yield cluster
    finally:
        cluster.stop()


@pytest.fixture
def demo(cluster):
    publishable, service = secrets.token_urlsafe(48), secrets.token_urlsafe(48)
    app = create_app(cluster.connect, publishable, service)
    with TestClient(app, raise_server_exceptions=False) as client:
        yield cluster, client, publishable, service


def headers(key, access=None):
    return {"apikey": key, "Authorization": "Bearer " + (access or key)}


def test_real_auth_lifecycle_rls_and_service_boundary(demo):
    cluster, client, public, service = demo
    password = secrets.token_urlsafe(24)
    response = client.post("/auth/v1/signup", headers=headers(public), json={"email": "first@example.test", "password": password})
    assert response.status_code == 200
    session = response.json()
    uid = session["user"]["id"]
    assert session["token_type"] == "bearer"
    assert session["expires_in"] == 300
    assert client.get("/auth/v1/user", headers=headers(public, session["access_token"])).json()["id"] == uid
    assert client.post("/auth/v1/token?grant_type=password", headers=headers(public), json={"email": "first@example.test", "password": secrets.token_urlsafe(24)}).status_code == 400
    other = client.post("/auth/v1/signup", headers=headers(public), json={"email": "second@example.test", "password": password}).json()
    own = client.get("/rest/v1/profiles", params={"id": "eq." + uid, "select": "id"}, headers=headers(public, session["access_token"]))
    assert own.json() == [{"id": uid}]
    foreign = client.get("/rest/v1/profiles", params={"id": "eq." + uid, "select": "id"}, headers=headers(public, other["access_token"]))
    assert foreign.json() == []
    assert client.patch("/rest/v1/profiles?id=eq." + uid, headers=headers(public, session["access_token"]), json={"role": "admin"}).status_code == 400
    assert client.post("/auth/v1/admin/users", headers=headers(public), json={"email": "admin@example.test", "password": password}).status_code == 400
    assert client.post("/auth/v1/signup", headers=headers(public), json={"email": "admin@example.test", "password": password, "data": {"role": "admin"}}).status_code == 400
    rotated = client.post("/auth/v1/token?grant_type=refresh_token", headers=headers(public), json={"refresh_token": session["refresh_token"]})
    assert rotated.status_code == 200
    assert client.post("/auth/v1/token?grant_type=refresh_token", headers=headers(public), json={"refresh_token": session["refresh_token"]}).status_code == 400
    assert client.post("/auth/v1/logout?scope=local", headers=headers(public, rotated.json()["access_token"])).status_code == 204
    assert client.post("/auth/v1/token?grant_type=refresh_token", headers=headers(public), json={"refresh_token": rotated.json()["refresh_token"]}).status_code == 400
    with cluster.connect() as connection:
        with identity(connection, "authenticated", uid):
            assert connection.execute("select auth.uid()").fetchone()[0] is not None
        assert connection.execute("select auth.uid()").fetchone()[0] is None
        assert connection.execute("select current_user").fetchone()[0] == "postgres"
        assert RPCS <= set(RpcCatalog(connection).functions)


def test_real_storage_atomic_replacement_and_delete_rollback(cluster):
    with cluster.connect() as connection:
        storage.upload(connection, "resumes", "fictional/resume.pdf", b"old", "application/pdf", False)
    with pytest.raises(RuntimeError):
        with cluster.connect() as connection:
            storage.upload(connection, "resumes", "fictional/resume.pdf", b"replacement", "application/pdf", True)
            raise RuntimeError("force rollback")
    with cluster.connect() as connection:
        assert storage.download(connection, "resumes", "fictional/resume.pdf")[0] == b"old"
    with pytest.raises(RuntimeError):
        with cluster.connect() as connection:
            storage.remove(connection, "resumes", "fictional/resume.pdf")
            raise RuntimeError("force rollback")
    with cluster.connect() as connection:
        assert storage.download(connection, "resumes", "fictional/resume.pdf")[0] == b"old"
        with pytest.raises(Refused):
            storage.upload(connection, "company-documents", "fictional/resume.docx", b"bytes", "application/vnd.openxmlformats-officedocument.wordprocessingml.document", False)
        maximum, mime = storage.limits(connection, "resumes", "Application/PDF; charset=utf-8")
        assert maximum == 10485760 and mime == "application/pdf"
        with pytest.raises(Refused):
            storage.upload(connection, "resumes", "fictional/resume.pdf", b"x" * (maximum + 1), mime, True)
        assert storage.download(connection, "resumes", "fictional/resume.pdf")[0] == b"old"
        storage.remove(connection, "resumes", "fictional/resume.pdf")
        with pytest.raises(Refused):
            storage.download(connection, "resumes", "fictional/resume.pdf")


def test_real_sql_rpc_shapes_and_one_evaluation(cluster):
    with cluster.connect() as connection:
        catalog = RpcCatalog(connection)
        assert catalog.query("backup_counts", {}).sql.count('public."backup_counts"(') == 1
        query = catalog.query("backup_counts", {})
        connection.commit()
        with identity(connection, "service_role"):
            assert isinstance(connection.execute(query.sql, query.values).fetchone()[0], dict)


def test_fixture_replay_and_standing_rule_counterexamples(cluster, monkeypatch):
    from app.demo.auth import Auth
    from app.demo.fixtures import extra_seekers
    from app.agents import job_check

    monkeypatch.setattr(job_check, "_skills", lambda: ["Python", "SQL"])
    auth = Auth()
    with cluster.connect() as connection:
        users = {}
        for role in ("seeker", "recruiter", "admin"):
            user = auth.create_user(connection, {"email": role + "@example.test", "password": secrets.token_urlsafe(24),
                                                "user_metadata": {"role": "job_seeker" if role == "seeker" else role}}, service=True)
            users[role] = user["id"]
        connection.execute("update public.profiles set role='admin' where id=%s", (users["admin"],))
        company = connection.execute("insert into public.companies(name,created_by) values ('Fictional Baseline',%s) returning id", (users["recruiter"],)).fetchone()[0]
        connection.execute("insert into public.company_members(company_id,user_id,member_role) values (%s,%s,'owner')", (company, users["recruiter"]))
        connection.execute("""insert into public.jobs(company_id,created_by,title,work_type,work_mode,experience_level)
                              values (%s,%s,'Fictional Baseline','full_time','remote','entry')""", (company, users["recruiter"]))
        catalog = RpcCatalog(connection)
        query = catalog.query("reserve_resume", {"actor": users["seeker"], "filename": "fictional.pdf", "mime": "application/pdf", "size_bytes": 3})
        connection.commit()
        with identity(connection, "service_role"):
            resume = connection.execute(query.sql, query.values).fetchone()[0]
        storage.upload(connection, "resumes", resume["storage_path"], b"pdf", "application/pdf", False)
        connection.commit()
        query = catalog.query("complete_resume_upload", {"actor": users["seeker"], "resume": resume["id"]})
        with identity(connection, "service_role"):
            connection.execute(query.sql, query.values)
        extra_seekers(connection)
    cluster.sql_file(Path(__file__).parents[1] / "app" / "demo" / "fixtures.sql")
    with cluster.connect() as connection:
        counts = connection.execute("""select
          (select count(*) from public.companies), (select count(*) from public.jobs),
          (select count(*) from public.profiles where role='job_seeker'),
          (select count(*) from public.applications), (select count(*) from public.helper_drafts),
          (select count(*) from public.helper_digests)""").fetchone()
        assert counts == (2, 8, 3, 6, 1, 1)
        companies = connection.execute(
            "select registration_no, industry, location, website from public.companies order by registration_no"
        ).fetchall()
        assert [row[0] for row in companies] == ["FICT-0001", "FICT-0002"]
        assert all(all(value and value.strip() for value in row) for row in companies)
        assert all(row[3].endswith(".example.test") for row in companies)
        jobs = connection.execute(
            "select description, location, work_mode, application_deadline >= current_date from public.jobs"
        ).fetchall()
        assert all(description and location and mode and open_date for description, location, mode, open_date in jobs)
        drafts = connection.execute(
            "select title, description, location, work_mode, required_skills, application_deadline from public.jobs"
        ).fetchall()
        checks = [job_check.check(job_check.JobDraft(
            title=title, description=description, location=location, work_mode=mode,
            required_skills=skills, closing_date=deadline,
        ))["findings"] for title, description, location, mode, skills, deadline in drafts]
        assert sum(not findings for findings in checks) == 6
        assert sum([finding["field"] for finding in findings] == ["description"] for findings in checks) == 2
        assert connection.execute("select count(*) from public.application_requests where shared_at is null").fetchone()[0] == 1
        assert connection.execute("select count(*) from public.application_requests where shared_at is not null").fetchone()[0] == 1
        rule = connection.execute("select id from public.admin_standing_rules where scope='approval'").fetchone()[0]
        assert connection.execute("select (private.current_contact_rule()).id").fetchone()[0] == rule
        connection.execute("update public.admin_standing_rules set expires_at=now()-interval '1 second' where id=%s", (rule,))
        with pytest.raises(Exception, match="rule_required"):
            with connection.transaction():
                connection.execute("select private.current_contact_rule()")
        connection.execute("update public.admin_standing_rules set expires_at=now()+interval '1 day',enabled=false where id=%s", (rule,))
        with pytest.raises(Exception, match="rule_required"):
            with connection.transaction():
                connection.execute("select private.current_contact_rule()")
        connection.execute("delete from public.admin_standing_rules where id=%s", (rule,))
        with pytest.raises(Exception, match="rule_required"):
            with connection.transaction():
                connection.execute("select private.current_contact_rule()")
        # a second membership proves the recruiter list shows only their own companies
        picker = connection.execute("insert into public.companies(name, verification_status) values ('Fictional Juniper Studio', 'pending') returning id").fetchone()[0]
        connection.execute("insert into public.company_members(company_id, user_id) values (%s, %s)", (picker, users["recruiter"]))
        memberships = select_query(Catalog(connection), "company_members", {
            "select": "companies(id,name,verification_status)", "user_id": "eq." + users["recruiter"]})
        connection.commit()
        with identity(connection, "authenticated", users["recruiter"]):
            names = {row["companies"]["name"] for row in connection.execute(memberships.sql, memberships.values).fetchone()[0]}
            assert names == {"Fictional Lantern Workshop", "Fictional Juniper Studio"}
            assert "Fictional Cloudberry Studio" not in names
        with identity(connection, "authenticated", users["seeker"]):
            assert connection.execute(memberships.sql, memberships.values).fetchone()[0] == []
        # foreign organization embedding remains empty under recruiter rls
        other_company = str(connection.execute("select id from public.companies where name=%s", ("Fictional Cloudberry Studio",)).fetchone()[0])
        foreign_job = connection.execute("select id from public.jobs where company_id=%s", (other_company,)).fetchone()[0]
        foreign_seeker = connection.execute("select id from auth.users where email='fictional-maple@example.test'").fetchone()[0]
        connection.execute("insert into public.applications(job_id,seeker_id) values (%s,%s)", (foreign_job, foreign_seeker))
        query = select_query(Catalog(connection), "applications", {"select": "id,jobs!inner(company_id)", "jobs.company_id": "eq." + other_company})
        connection.commit()
        with identity(connection, "service_role"):
            assert len(connection.execute(query.sql, query.values).fetchone()[0]) == 1
        with identity(connection, "authenticated", users["recruiter"]):
            assert connection.execute(query.sql, query.values).fetchone()[0] == []


def test_catalog_rpc_shapes_execute_once(cluster):
    with cluster.connect() as connection:
        connection.execute("create sequence demo.rpc_calls")
        connection.execute("create type demo.fixture_row as (id integer, label text)")
        cases = [
            ("boolean", "perform nextval('demo.rpc_calls'); return true;", True),
            ("integer[]", "perform nextval('demo.rpc_calls'); return array[2,3];", [2, 3]),
            ("jsonb", "perform nextval('demo.rpc_calls'); return '{\"fictional\":true}'::jsonb;", {"fictional": True}),
            ("demo.fixture_row", "perform nextval('demo.rpc_calls'); return row(2,'fictional')::demo.fixture_row;", {"id": 2, "label": "fictional"}),
            ("setof integer", "perform nextval('demo.rpc_calls'); return next 2; return next 3; return;", [2, 3]),
            ("setof demo.fixture_row", "perform nextval('demo.rpc_calls'); return next row(2,'fictional')::demo.fixture_row; return;", [{"id": 2, "label": "fictional"}]),
            ("table(id integer, label text)", "perform nextval('demo.rpc_calls'); return query select 2,'fictional'::text;", [{"id": 2, "label": "fictional"}]),
            ("void", "perform nextval('demo.rpc_calls'); return;", None),
        ]
        for index, (result_type, statement, expected) in enumerate(cases, start=1):
            connection.execute("drop function public.backup_counts()")
            connection.execute("create function public.backup_counts() returns " + result_type +
                               " language plpgsql volatile as $$ begin " + statement + " end $$")
            query = RpcCatalog(connection).query("backup_counts", {})
            assert connection.execute(query.sql, query.values).fetchone()[0] == expected
            assert connection.execute("select last_value from demo.rpc_calls").fetchone()[0] == index
