import asyncio
import json
import os
import secrets
import socket
import stat
import time
from uuid import uuid4

import jwt
import pytest

from app.demo.auth import Auth, ISSUER, password_hash
from app.demo.guard import API_URL, SHIM_URL, child_environment, local_url, private_directory
from app.demo.postgrest import Catalog, Refused, RpcCatalog, RPCS, select_query, write_query
from app.demo.storage import bounded_bytes, object_path


@pytest.fixture(autouse=True)
def no_network(monkeypatch):
    def refused(*args, **kwargs):
        raise AssertionError("Protocol tests cannot open network connections.")
    monkeypatch.setattr(socket.socket, "connect", refused)
    monkeypatch.setattr(socket, "create_connection", refused)


@pytest.fixture
def catalog():
    result = Catalog.__new__(Catalog)
    result.columns = {
        "applications": {"id", "job_id", "seeker_id", "status", "applied_at"},
        "profiles": {"id", "role", "account_status"},
        "jobs": {"id", "title", "company_id"},
        "agent_runs": {"id", "status", "steps_used"},
    }
    result.embedding = True
    return result


@pytest.mark.parametrize("bad", [
    "https://example.test", "http://localhost:54321", "http://127.0.0.1:54321/",
    "http://127.0.0.1:54321?next=remote", "http://127.0.0.1:54321/#x",
    "http://user@127.0.0.1:54321", "http://127.0.0.1:8000", "http://[::1]:54321",
])
def test_loopback_guard_refuses_alternatives(bad):
    assert local_url(SHIM_URL, SHIM_URL) == SHIM_URL
    assert local_url(API_URL, API_URL) == API_URL
    with pytest.raises(ValueError):
        local_url(bad, SHIM_URL)


def test_private_state_and_inherited_credentials(tmp_path, monkeypatch):
    tmp_path.chmod(0o700)
    assert private_directory(tmp_path) == tmp_path
    for name in ("SUPABASE_SECRET_KEY", "DEEPSEEK_API_KEY", "PGHOST", "PGSERVICE", "HTTP_PROXY", "MAIL_SMTP_PASSWORD", "PYTHONPATH"):
        monkeypatch.setenv(name, secrets.token_urlsafe(24))
    result = child_environment(tmp_path)
    assert set(result) <= {"PATH", "LANG", "LC_ALL", "SYSTEMROOT", "DEMO_MODE", "DEMO_STATE", "PYTHONNOUSERSITE"}
    tmp_path.chmod(0o755)
    with pytest.raises(ValueError):
        private_directory(tmp_path)
    tmp_path.chmod(0o700)
    link = tmp_path / "link"
    link.symlink_to(tmp_path, target_is_directory=True)
    with pytest.raises(ValueError):
        private_directory(link)
    with pytest.raises(ValueError):
        private_directory(link / "nested", create=True)
    assert not (tmp_path / "nested").exists()


def test_values_never_become_sql(catalog):
    poison = "x'); drop table profiles; --"
    query = select_query(catalog, "jobs", {"title": "eq." + poison, "select": "id,title", "order": "title.desc,id", "limit": "4", "offset": "2"})
    assert poison not in query.sql
    assert query.values == (poison, 4, 2)
    assert 'a."title" desc,a."id" asc' in query.sql
    query = write_query(catalog, "jobs", "POST", {}, [{"title": poison}, {"title": "Fictional job"}])
    assert poison not in query.sql
    assert json.loads(query.values[0])[0]["title"] == poison


@pytest.mark.parametrize("params", [
    {"unknown": "eq.x"}, {"id": "neq.x"}, {"id": "in.(x,,y)"},
    {"id": "is.true"}, {"or": "(id.eq.x)"}, {"select": "profiles(*)"},
    {"order": "id.desc.nullsfirst"}, {"limit": "-1"}, {"offset": "1;select 1"},
    {"jobs.company_id": "eq." + str(uuid4())}, {"select": 'id); drop table jobs'},
])
def test_query_refusals(catalog, params):
    with pytest.raises(Refused):
        select_query(catalog, "jobs", params)
    with pytest.raises(Refused):
        select_query(catalog, "auth.users", {})


def test_salary_filter_accepts_only_the_maximum_then_minimum_expression(catalog):
    catalog.columns["jobs"].update(("salary_min", "salary_max"))
    expression = "(salary_max.gte.3500.50,and(salary_max.is.null,salary_min.gte.3500.50))"
    query = select_query(catalog, "jobs", {"or": expression})
    assert "coalesce(a.salary_max, a.salary_min) >= %s::numeric" in query.sql
    assert query.values == ("3500.50",)
    with pytest.raises(Refused):
        select_query(catalog, "jobs", {"or": expression.replace("salary_min.gte.3500.50", "salary_min.gte.0")})


def test_inner_embedding_and_filters(catalog):
    company = str(uuid4())
    query = select_query(catalog, "applications", {"select": "id,jobs!inner(company_id)", "jobs.company_id": "eq." + company,
                                                "status": "in.(applied,shortlisted)", "applied_at": "not.is.null"})
    assert "inner join public.jobs j on j.id = a.job_id" in query.sql
    assert query.values == (company, "applied", "shortlisted")
    assert 'a."applied_at" is not null' in query.sql
    catalog.embedding = False
    with pytest.raises(Refused):
        select_query(catalog, "applications", {"select": "jobs!inner(company_id)"})


@pytest.mark.parametrize("method,table,params,body", [
    ("DELETE", "jobs", {"id": "eq.x"}, {}), ("PATCH", "jobs", {"id": "eq.x"}, {"title": "Fictional"}),
    ("PATCH", "profiles", {}, {"role": "admin"}), ("POST", "profiles", {}, {"role": "admin"}),
    ("POST", "jobs", {}, [{"title": "a"}, {"id": "b"}]), ("POST", "jobs", {}, []),
    ("POST", "jobs", {"id": "eq.x"}, {"title": "Fictional"}),
    ("PATCH", "profiles", {"id": "eq.x"}, {"unknown": True}),
])
def test_write_refusals(catalog, method, table, params, body):
    with pytest.raises(Refused):
        write_query(catalog, table, method, params, body)


def test_rpc_allowlist_matches_reviewed_names():
    assert RPCS == set("""
    admin_change_user admin_maintenance admin_read search_admin_users apply_admin_rule
    apply_to_job approve_application_request auto_report_allowed backup_counts
    change_admin_alert change_application_status claim_agent_task claim_application_emails claim_helper_digest_mail
    complete_agent_task complete_mission_step complete_practice_skill complete_resume_upload
    confirm_coach_plan contact_preparation_allowed delete_seeker_resume deliver_recruiter_notifications
    draft_preparation_request edit_admin_rule edit_helper_preference enqueue_helper_drafts
    enqueue_job_scout file_bug_report file_bug_report_with_subject finish_application_email
    finish_helper_digest_mail helper_oversight manage_company_job notify_patrol_rule_required
    pending_auto_reports pending_helper_notice_owners prepare_helper_digests prepare_helper_nudges
    publish_helper_notice queue_application_email read_admin_agent_traces read_applicant_names
    read_company_auto_reports read_helper_drafts read_helper_today read_recruiter_notifications
    read_seeker_notifications recommended_jobs record_company_proof_view record_model_change
    reject_application rejection_trends reply_application_request request_account_deletion
    reserve_resume retry_agent_task review_checked_job review_company
    save_application_request save_coach_run save_company_job save_company_profile
    save_recruitment_run save_seeker_profile scout_task_source seeker_email_settings
    seeker_reminder_settings seeker_skill_coverage set_company_auto_reports set_company_proof
    set_job_helper_settings share_application_request start_application_preparation submit_company_job
    talent_pool triage_bug_report undo_helper_preference withdraw_application
    report_job take_down_job restore_job dismiss_job_reports record_export record_assistant_run
    """.split())


@pytest.mark.parametrize("name", ["unknown", "pg_sleep", "apply_to_job;drop table jobs"])
def test_rpc_allowlist_does_not_expand(name):
    catalog = RpcCatalog.__new__(RpcCatalog)
    catalog.functions = {name: ([], 0, False, False, False)}
    with pytest.raises(Refused, match="^unsupported_rpc$"):
        catalog.query(name, {})


def test_rpc_single_evaluation_and_defaults():
    catalog = RpcCatalog.__new__(RpcCatalog)
    catalog.functions = {"apply_to_job": ([("actor", "uuid"), ("note", "text")], 1, False, True, False)}
    actor = str(uuid4())
    query = catalog.query("apply_to_job", {"actor": actor})
    assert query.sql.count('public."apply_to_job"(') == 1
    assert "materialized" in query.sql
    assert query.values == (actor,)
    assert '"note"' not in query.sql
    query = catalog.query("apply_to_job", {"actor": actor, "note": None})
    assert query.values == (actor, None)
    for body in ({}, {"actor": actor, "extra": True}, []):
        with pytest.raises(Refused):
            catalog.query("apply_to_job", body)


@pytest.mark.parametrize("path", ["../resume.pdf", "a/../b", "/root", "a//b", "a/./b", "a\\b", "a/%2e%2e/b", "a\x00b", "a/", ""])
def test_storage_refuses_unsafe_paths(path):
    with pytest.raises(Refused):
        object_path("resumes", path)
    assert object_path("resumes", "owner/resume.pdf") == "owner/resume.pdf"
    with pytest.raises(Refused):
        object_path("other", "owner/resume.pdf")


def test_stream_limit_checks_before_accepting_extra_byte():
    async def chunks():
        yield b"123"
        yield b"45"
    assert asyncio.run(bounded_bytes(chunks(), 5)) == b"12345"
    with pytest.raises(Refused, match="object_too_large"):
        asyncio.run(bounded_bytes(chunks(), 4))


def test_signing_keys_and_session_refusals():
    auth = Auth()
    now = int(time.time())
    claims = {"sub": str(uuid4()), "session_id": str(uuid4()), "aud": "authenticated", "role": "authenticated",
              "iss": ISSUER, "exp": now + 300}
    def token(value, key=None):
        return jwt.encode(value, key or auth.key, algorithm="ES256", headers={"kid": auth.kid})
    assert auth.claims(token(claims))["sub"] == claims["sub"]
    assert auth.jwks()["keys"][0]["kid"] == auth.kid
    assert "d" not in auth.jwks()["keys"][0]
    for change in ({"exp": now - 1}, {"iss": "https://example.test/auth/v1"}, {"aud": "anon"},
                   {"role": "service_role"}, {"sub": "invalid"}, {"session_id": "invalid"}):
        with pytest.raises(Refused):
            auth.claims(token({**claims, **change}))
    with pytest.raises(Refused):
        auth.claims(token(claims, Auth().key))
    password, salt = secrets.token_urlsafe(24), secrets.token_bytes(16)
    assert password_hash(password, salt) == password_hash(password, salt)
    assert password_hash(password, salt) != password_hash(password, secrets.token_bytes(16))


def test_signup_refuses_admin_and_real_addresses_before_database_access():
    auth = Auth()
    for body in ({"email": "person@example.test", "password": secrets.token_urlsafe(24), "data": {"role": "admin"}},
                 {"email": "person@example.com", "password": secrets.token_urlsafe(24)},
                 {"email": "person@example.test", "password": ""}):
        with pytest.raises(Refused):
            auth.create_user(None, body)


def test_demo_settings_ignore_inherited_values_and_forbidden_files(tmp_path, monkeypatch):
    import builtins
    import io
    from pathlib import Path
    from app.demo.runtime import settings
    from app.demo.run import generated, save
    tmp_path.chmod(0o700)
    config = generated()
    save(tmp_path / "runtime.json", config)
    monkeypatch.setenv("DEMO_MODE", "1")
    monkeypatch.setenv("DEMO_STATE", str(tmp_path))
    for name, value in {"SUPABASE_URL": "https://example.test", "SUPABASE_SECRET_KEY": secrets.token_urlsafe(32),
                        "MAIL_PROVIDER": "smtp", "DEEPSEEK_API_KEY": secrets.token_urlsafe(32),
                        "LLM_MONTHLY_BUDGET_USD": "1", "LLM_DAILY_REQUESTS_PER_USER": "5"}.items():
        monkeypatch.setenv(name, value)
    original_open, original_io_open = builtins.open, io.open
    def guarded(original):
        def read(path, *args, **kwargs):
            if not isinstance(path, int):
                candidate = Path(path)
                assert not candidate.name.startswith(".env")
                assert "ai_backend/data/" not in str(candidate)
            return original(path, *args, **kwargs)
        return read
    monkeypatch.setattr(builtins, "open", guarded(original_open))
    monkeypatch.setattr(io, "open", guarded(original_io_open))
    result = settings()
    assert result.supabase_url == SHIM_URL
    assert result.supabase_secret_key == config["service"]
    assert result.deepseek_api_key == ""
    assert result.mail_provider == ""
    assert result.llm_daily_requests_per_user == 0
    assert result.llm_monthly_budget_usd == 0
    config["supabase_url"] = "https://example.test"
    save(tmp_path / "runtime.json", config)
    with pytest.raises(ValueError):
        settings()


def test_frontend_configuration_contains_no_backend_credentials(tmp_path, monkeypatch):
    from app.demo import run
    monkeypatch.setattr(run, "CONFIG", tmp_path / "config" / "demo.json")
    data = run.generated()
    run.frontend_config(data)
    public = json.loads(run.CONFIG.read_text())
    assert data["service"] not in run.CONFIG.read_text()
    assert public["SUPABASE_PUBLISHABLE_KEY"] == data["publishable"]
    assert public["DEMO_MODE"] == "true"
    assert stat.S_IMODE(run.CONFIG.stat().st_mode) == 0o600
    assert {value["role"] for value in json.loads(public["DEMO_ACCOUNTS"])} == {"seeker", "recruiter", "admin"}


def test_backend_demo_import_never_reads_settings_or_private_data(tmp_path):
    import subprocess
    import sys
    from pathlib import Path
    from app.demo.run import generated, save
    from app.demo.fixtures import catalog
    tmp_path.chmod(0o700)
    save(tmp_path / "runtime.json", generated())
    catalog(tmp_path)
    script = '''
import builtins
import io
import os
import socket
from pathlib import Path

def guarded(original):
    def read(path, *args, **kwargs):
        if not isinstance(path, int):
            candidate = Path(path)
            if candidate.name.startswith(".env") or "ai_backend/data/" in str(candidate):
                raise AssertionError("forbidden file access")
        return original(path, *args, **kwargs)
    return read
builtins.open = guarded(builtins.open)
io.open = guarded(io.open)
os.open = guarded(os.open)
def refused(*args, **kwargs):
    raise AssertionError("unexpected network request")
socket.socket.connect = refused
socket.create_connection = refused
from app.main import app
from app.core.config import get_settings
from app.ml.catalog import DATA_DIR, MODELS_DIR
assert get_settings().supabase_url == "http://127.0.0.1:54321"
assert str(DATA_DIR).startswith(os.environ["DEMO_STATE"] + "/")
assert str(MODELS_DIR).startswith(os.environ["DEMO_STATE"] + "/")
assert app is not None
'''
    result = subprocess.run([sys.executable, "-B", "-c", script], cwd=Path(__file__).parents[1],
                            env=child_environment(tmp_path), capture_output=True, text=True, timeout=60)
    assert result.returncode == 0, result.stderr


def test_database_errors_return_only_known_structural_codes():
    from types import SimpleNamespace
    from app.demo.errors import sql_error_code
    assert sql_error_code(SimpleNamespace(diag=SimpleNamespace(message_primary="rule_required"))) == "rule_required"
    assert sql_error_code(SimpleNamespace(diag=SimpleNamespace(message_primary="private input payload"))) == "operation_failed"
    assert sql_error_code(ValueError("private input payload")) == "operation_failed"


def test_demo_seed_refuses_foreign_credentials_and_nonnumeric_urls(tmp_path, monkeypatch):
    from app.cli.seed_demo import validate
    from app.demo.run import generated, save
    tmp_path.chmod(0o700)
    data = generated()
    save(tmp_path / "runtime.json", data)
    for name, value in {"DEMO_MODE": "1", "DEMO_STATE": str(tmp_path), "DEMO_ENVIRONMENT": "local-demo",
                        "DEMO_SUPABASE_URL": SHIM_URL, "SUPABASE_URL": SHIM_URL,
                        "SUPABASE_SECRET_KEY": data["service"], "SUPABASE_PUBLISHABLE_KEY": data["publishable"]}.items():
        monkeypatch.setenv(name, value)
    for account in data["accounts"]:
        monkeypatch.setenv("DEMO_" + account["role"].upper() + "_PASSWORD", account["password"])
    assert len(validate()) == 3
    monkeypatch.setenv("SUPABASE_SECRET_KEY", secrets.token_urlsafe(48))
    with pytest.raises(ValueError):
        validate()
    monkeypatch.setenv("SUPABASE_SECRET_KEY", data["service"])
    for address in ("http://localhost:54321", "http://127.0.0.1:54322", "https://example.test"):
        monkeypatch.setenv("SUPABASE_URL", address)
        with pytest.raises(ValueError):
            validate()


def test_named_embeddings_are_left_joins_and_table_scoped(catalog):
    application = select_query(catalog, "applications", {"select": "id,jobs(title,companies(name))", "seeker_id": "eq.synthetic"})
    assert "left join public.jobs" in application.sql
    assert "left join public.companies" in application.sql
    assert "inner join" not in application.sql
    assert application.values == ("synthetic",)
    catalog.columns["company_members"] = {"user_id", "company_id"}
    query = select_query(catalog, "company_members", {"select": "companies(id,name,verification_status)", "user_id": "eq.synthetic"})
    assert "left join public.companies" in query.sql
    assert query.values == ("synthetic",)
    catalog.columns["jobs"].add("company_id")
    job = select_query(catalog, "jobs", {"select": "id,companies(name)", "id": "eq.synthetic"})
    assert "left join public.companies" in job.sql
    assert "jsonb_build_object('name', c.name)" in job.sql
    assert job.values == ("synthetic",)
    checked_job = select_query(catalog, "jobs", {"select": "id,companies(name,verification_status)"})
    assert "c.verification_status" in checked_job.sql
    for table, projection in (("profiles", "companies(name)"), ("jobs", "jobs(title,companies(name))"), ("applications", "companies(id,name,verification_status)"),
                              ("applications", "jobs(title,companies(*))")):
        with pytest.raises(Refused):
            select_query(catalog, table, {"select": projection})


def test_reset_rebuilds_configuration_and_starts_services(tmp_path, monkeypatch):
    from app.demo import run
    state = tmp_path / "state"
    state.mkdir(mode=0o700)
    config = tmp_path / "frontend.json"
    previous = run.generated()
    run.save(state / "runtime.json", previous)
    (state / "old-record").write_text("discard")
    config.write_text("discard")
    monkeypatch.setattr(run, "STATE", state)
    monkeypatch.setattr(run, "CONFIG", config)
    monkeypatch.setattr(run.sys, "argv", ["demo", "reset"])
    monkeypatch.setattr(run, "prerequisites", lambda: None)
    monkeypatch.setattr(run.shutil, "which", lambda name: "/usr/bin/" + name)
    ports = []
    monkeypatch.setattr(run, "available", ports.append)
    launches = []

    class Process:
        def poll(self):
            return None

    def launch(command, **kwargs):
        launches.append((command, kwargs))
        return Process()

    monkeypatch.setattr(run.subprocess, "Popen", launch)
    monkeypatch.setattr(run, "control", lambda command: "running")
    checks = []
    monkeypatch.setattr(run, "ready", lambda: checks.append(True))
    assert run.main() == 0
    assert not (state / "old-record").exists()
    current = run.validate_data(run.private_json(state / "runtime.json"))
    assert current != previous
    assert json.loads(config.read_text())["DEMO_MODE"] == "true"
    assert ports == [54321, 8000]
    assert len(launches) == 1
    assert launches[0][0][-3:] == ["-m", "app.demo.run", "serve"]
    assert launches[0][1]["env"]["DEMO_STATE"] == str(state)
    assert checks == [True]


def test_reset_reports_startup_failure_and_removes_unusable_config(tmp_path, monkeypatch, capsys):
    from app.demo import run
    state = tmp_path / "state"
    state.mkdir(mode=0o700)
    run.save(state / "runtime.json", run.generated())
    config = tmp_path / "frontend.json"
    monkeypatch.setattr(run, "STATE", state)
    monkeypatch.setattr(run, "CONFIG", config)
    monkeypatch.setattr(run.sys, "argv", ["demo", "reset"])
    monkeypatch.setattr(run, "prerequisites", lambda: None)
    monkeypatch.setattr(run.shutil, "which", lambda name: "/usr/bin/" + name)
    monkeypatch.setattr(run, "available", lambda port: None)
    monkeypatch.setattr(run, "control", lambda command: pytest.fail("A stopped child cannot be ready."))
    monkeypatch.setattr(run, "ready", lambda: pytest.fail("A stopped child cannot be ready."))

    class FailedProcess:
        def poll(self):
            return 1

    monkeypatch.setattr(run.subprocess, "Popen", lambda *args, **kwargs: FailedProcess())
    assert run.main() == 1
    assert not config.exists()
    output = capsys.readouterr()
    assert "start and check local services" in output.err
    assert "Local demo ready" not in output.out


def test_clean_catalog_and_working_synthetic_models(tmp_path, monkeypatch):
    from copy import deepcopy
    from app.demo.fixtures import catalog, models, ROLES
    import joblib
    from pathlib import Path

    source = Path(os.environ.get("CATALOG_DIR") or Path(__file__).parents[1] / "data/catalog") / "roles.json"
    original = Path.open

    def clean_only(path, *args, **kwargs):
        assert path.resolve() == source.resolve() or "ai_backend/data/" not in str(path)
        assert not path.name.startswith(".env")
        return original(path, *args, **kwargs)

    monkeypatch.setattr(Path, "open", clean_only)
    catalog(tmp_path)
    first = (tmp_path / "runtime/catalog/roles.json").read_text()
    catalog(tmp_path)
    assert (tmp_path / "runtime/catalog/roles.json").read_text() == first
    roles = json.loads(first)["roles"]
    public = json.loads(source.read_text(encoding="utf-8"))["roles"]
    names = {name.lower() for role in public for name in (role["id"], role["title"], *role["aka"])}
    assert {role["title"] for role in roles[len(public):]} == {title for title, *_ in ROLES if title.lower() not in names}
    from app.agents import job_check, recruit_tools
    from app.matching import roles as role_catalog
    monkeypatch.setattr(role_catalog, "CATALOG_FILE", tmp_path / "runtime/catalog/roles.json")
    monkeypatch.setattr(recruit_tools, "_catalog_skills", [])
    role_catalog.load_roles.cache_clear()
    try:
        expected = deepcopy(public)
        for title, _, skills, _ in ROLES:
            role = role_catalog.find_role(title)
            draft = job_check.JobDraft(required_skills=skills)
            assert all(finding["field"] != "required_skills" for finding in job_check.check(draft)["findings"])
            if title.lower() in names:
                index = roles.index(role)
                groups = public[index]["skills"]
                known = {item["name"].lower() for group in ("essential", "tools", "market_core", "market_common")
                         for item in groups.get(group) or [] if isinstance(item, dict) and item.get("name")}
                additions = [{"name": skill, "weight": 1} for skill in skills if skill.lower() not in known]
                if additions:
                    expected_groups = expected[index]["skills"]
                    expected_groups["essential"] = (groups.get("essential") or []) + additions
        assert roles[:len(public)] == expected
        analyst = role_catalog.find_role("Data Analyst")
        assert analyst["skills"]["market_core"]
        assert "SQL" in recruit_tools._skills()
    finally:
        role_catalog.load_roles.cache_clear()
    models(tmp_path)
    registry = json.loads((tmp_path / "models/registry.json").read_text())
    assert registry["deployed"] == "v2"
    assert [entry["status"] for entry in registry["versions"]] == ["previous", "deployed"]
    for entry in registry["versions"]:
        model = joblib.load(tmp_path / "models" / entry["version"] / "model.joblib")
        probabilities = model.predict_proba(["Python SQL projects"])[0]
        assert len(probabilities) == len(model.classes_)
        assert sum(probabilities) == pytest.approx(1)
        assert model.classes_[probabilities.argmax()] == "INFORMATION-TECHNOLOGY"


def test_seeded_analysis_uses_the_signed_in_store_and_real_scores(tmp_path, monkeypatch):
    from io import BytesIO

    import httpx
    from docx import Document

    from app.core import scope
    from app.db import supabase as db
    from app.demo.fixtures import catalog, seed_analysis
    from app.llm.profile_extract import from_dict
    from app.matching import roles
    from app.matching.assess import assess
    from app.matching.fit import LEVEL_LABELS
    from app.services import logbook

    catalog(tmp_path)
    roles.load_roles.cache_clear()
    monkeypatch.setattr(roles, "CATALOG_FILE", tmp_path / "runtime/catalog/roles.json")
    monkeypatch.setattr(logbook, "LOGBOOK_DIR", tmp_path / "forbidden-logbook")
    owner, resume = str(uuid4()), str(uuid4())
    filename = "synthetic-data-analyst.docx"
    mime = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    stored = []
    calls = []

    def send(method, path, **kwargs):
        assert scope.owner() == owner
        calls.append((method, path))
        if path == "/rest/v1/resumes":
            assert kwargs["params"]["owner_id"] == db.eq(owner)
            if method == "PATCH":
                assert kwargs["params"]["id"] == db.eq(resume)
                assert kwargs["json"]["parse_status"] == "completed"
            return httpx.Response(200, json=[])
        if path == "/rest/v1/rpc/reserve_resume":
            assert method == "POST"
            body = kwargs["json"]
            assert body["actor"] == owner and body["filename"] == filename and body["mime"] == mime
            assert body["size_bytes"] > 0
            return httpx.Response(200, json={"id": resume, "storage_path": f"{owner}/{resume}.docx"})
        if path == f"/storage/v1/object/resumes/{owner}/{resume}.docx":
            assert method == "POST" and kwargs["headers"]["Content-Type"] == mime
            document = Document(BytesIO(kwargs["content"]))
            assert any("Synthetic resume" in line.text for line in document.paragraphs)
            return httpx.Response(200)
        if path == "/rest/v1/rpc/complete_resume_upload":
            assert method == "POST" and kwargs["json"] == {"actor": owner, "resume": resume}
            return httpx.Response(200, json={})
        assert path == "/rest/v1/resume_analyses"
        if method == "GET":
            assert kwargs["params"] == {
                "owner_id": db.eq(owner), "resume_id": db.eq(resume), "target_role": "eq.data-analyst",
                "level": "eq.junior", "select": "source_version",
            }
            return httpx.Response(200, json=[])
        assert method == "POST"
        row = kwargs["json"]
        assert row["owner_id"] == owner and row["resume_id"] == resume and row["state"] == "completed"
        stored.append(row["result"])
        return httpx.Response(201, json=[row])

    monkeypatch.setattr(db, "_send", send)
    try:
        seed_analysis(owner)
        assert len(stored) == 1
        entry = stored[0]
        assert entry["marker"] == "Prepared automatically"
        role = roles.find_role("Data Analyst")
        profile = from_dict(entry["profile"])
        result = assess(profile, entry["clean_markdown"], role, "junior")
        details = entry["assessment"]["skills_detail"]
        assert {skill["found"] for skill in details} == {"work", "listed", None}
        assert {skill["found"] for skill in details if skill["core"]} == {"work", "listed", None}
        assert any(skill["found"] is None and skill["gain"] > 0 for skill in details)
        assert any(skill["share"] is not None for skill in details)
        assert entry["assessment"]["score"] == result.score
        assert set(entry["level_scores"]) == set(LEVEL_LABELS)
        assert entry["related_roles"]
        assert calls == [
            ("GET", "/rest/v1/resumes"),
            ("POST", "/rest/v1/rpc/reserve_resume"),
            ("POST", f"/storage/v1/object/resumes/{owner}/{resume}.docx"),
            ("POST", "/rest/v1/rpc/complete_resume_upload"),
            ("PATCH", "/rest/v1/resumes"),
            ("GET", "/rest/v1/resume_analyses"),
            ("POST", "/rest/v1/resume_analyses"),
        ]
        assert scope.current() is None
        assert not logbook.LOGBOOK_DIR.exists()
    finally:
        roles.load_roles.cache_clear()
