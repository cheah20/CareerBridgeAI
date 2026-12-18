import pytest

from app.db import supabase as db
from tests.test_jobs_api import journey, uid


@pytest.fixture
def proof(journey, monkeypatch):
    database, call, _, company, _, _, _, _, _ = journey
    original = database.rpc

    def rpc(name, args):
        if name == "set_company_proof":
            database.require("company_members", company_id=args["company"], user_id=args["actor"])
            row = database.require("companies", id=args["company"])
            previous = row.get("proof_document_path")
            row["proof_document_path"] = args["path"]
            return {"previous": previous}
        if name == "record_company_proof_view":
            database.require("companies", id=args["company"])
            database.audit.append({"company_id": args["company"]})
            return {"recorded": True}
        return original(name, args)

    monkeypatch.setattr(database, "rpc", rpc)
    return database, call, company


def test_upload_view_replace_and_isolation(proof, client):
    database, call, company = proof
    upload = f"/recruiter/company/proof?company_id={company}"
    view = f"/admin/companies/{company}/proof"
    file = {"file": ("proof.pdf", b"%PDF-1.7 synthetic proof", "application/pdf")}
    assert client.post(upload, files=file).status_code == 401
    assert client.get(view).status_code == 401
    for role, expected in (("foreign", 404), ("job_seeker", 403), ("admin", 403)):
        assert call("POST", upload, role, files=file).status_code == expected
    for role in ("foreign", "recruiter", "job_seeker", "other"):
        assert call("GET", view, role).status_code == 403
    assert call("GET", view, "admin").status_code == 404
    assert not any("/storage/" in path for _, path, _ in database.calls)
    assert call("POST", upload, files=file).json() == {"uploaded": True}
    path = database.tables["companies"][0]["proof_document_path"]
    assert path.startswith(company + "/") and path.endswith(".pdf")
    storage = [(method, path, kw) for method, path, kw in database.calls if "/storage/" in path]
    assert storage[0][0:2] == ("POST", "/storage/v1/object/company-documents/" + path)
    assert storage[0][2]["content"] == file["file"][1]
    response = call("GET", view, "admin")
    assert response.status_code == 200
    assert response.headers["cache-control"] == "no-store"
    assert response.headers["content-type"] == "application/pdf"
    assert database.audit[-1] == {"company_id": company}
    assert call("GET", f"/admin/companies/{uid()}/proof", "admin").status_code == 404
    assert call("POST", upload, files=file).status_code == 200
    assert database.tables["companies"][0]["proof_document_path"] != path
    assert any(method == "DELETE" and url.endswith(path) for method, url, _ in database.calls)
    database.tables["company_members"].clear()
    assert call("POST", upload, files=file).status_code == 404


@pytest.mark.parametrize("data,mime", [(b"<html>proof</html>", "text/html"),
    (b"%PDF-1.7", "image/png"), (b"", "application/pdf"),
    (b"RIFF0000WEBPsynthetic", "image/webp"),
    (b"x" * (5 * 1024 * 1024 + 1), "application/pdf")],
    ids=["html", "mismatched", "empty", "webp", "oversize"])
def test_invalid_upload_never_reaches_storage(proof, data, mime):
    database, call, company = proof
    response = call("POST", f"/recruiter/company/proof?company_id={company}", files={"file": ("proof.pdf", data, mime)})
    assert response.status_code == 400
    assert not any("/storage/" in path or path.endswith("set_company_proof") for _, path, _ in database.calls)


def test_audit_failure_never_returns_file(proof, monkeypatch):
    database, call, company = proof
    database.tables["companies"][0]["proof_document_path"] = f"{company}/{uid()}.pdf"
    original = database.rpc

    def rpc(name, args):
        if name == "record_company_proof_view":
            raise db.StoreUnavailable("unavailable")
        return original(name, args)

    monkeypatch.setattr(database, "rpc", rpc)
    assert call("GET", f"/admin/companies/{company}/proof", "admin").status_code == 503


@pytest.mark.parametrize("kind,data,mime", [
    ("pdf", b"%PDF-1.7 synthetic proof", "application/pdf"),
    ("png", b"\x89PNG\r\n\x1a\nsynthetic", "image/png"),
    ("jpeg", b"\xff\xd8\xffsynthetic", "image/jpeg"),
])
def test_proof_handlers_keep_storage_private_and_audit_reads(proof, journey, kind, data, mime):
    import asyncio
    from tempfile import SpooledTemporaryFile
    from uuid import UUID

    from starlette.datastructures import Headers, UploadFile

    from app.api import jobs
    from app.core import scope
    from app.schemas.user import UserRole

    database, _, company = proof
    actors = journey[2]
    buffer = SpooledTemporaryFile(max_size=1024 * 1024)
    buffer.write(data)
    buffer.seek(0)
    file = UploadFile(buffer, filename="proof." + kind, headers=Headers({"content-type": mime}))
    with scope.use(scope.Scope(str(actors["recruiter"]), UserRole.RECRUITER)):
        assert asyncio.run(jobs.upload_proof(UUID(company), file)) == {"uploaded": True}
    path = database.tables["companies"][0]["proof_document_path"]
    assert path.startswith(company + "/") and path.endswith("." + kind)
    with scope.use(scope.Scope(str(actors["admin"]), UserRole.ADMIN)):
        response = jobs.view_proof(UUID(company))
    assert response.headers["cache-control"] == "no-store"
    assert response.media_type == mime
    assert database.audit[-1] == {"company_id": company}
    assert all("/company-documents/" in url for _, url, _ in database.calls if "/storage/" in url)
    buffer.seek(0)
    with scope.use(scope.Scope(str(actors["recruiter"]), UserRole.RECRUITER)):
        assert asyncio.run(jobs.upload_proof(UUID(company), file)) == {"uploaded": True}
    assert database.tables["companies"][0]["proof_document_path"] != path
    assert any(method == "DELETE" and url.endswith(path) for method, url, _ in database.calls)
    buffer.close()


def test_proof_handlers_refuse_foreign_membership_invalid_type_and_failed_audit(proof, journey, monkeypatch):
    import asyncio
    from tempfile import SpooledTemporaryFile
    from uuid import UUID

    from fastapi import HTTPException
    from starlette.datastructures import Headers, UploadFile

    from app.api import jobs
    from app.core import scope
    from app.schemas.user import UserRole

    database, _, company = proof
    actors = journey[2]
    with scope.use(scope.Scope(str(actors["foreign"]), UserRole.RECRUITER)):
        with pytest.raises(HTTPException) as refused:
            jobs.proof_company(UUID(company))
        assert refused.value.status_code == 404
    buffer = SpooledTemporaryFile(max_size=1024 * 1024)
    buffer.write(b"<html>not proof</html>")
    buffer.seek(0)
    file = UploadFile(buffer, filename="proof.pdf", headers=Headers({"content-type": "application/pdf"}))
    with scope.use(scope.Scope(str(actors["recruiter"]), UserRole.RECRUITER)):
        with pytest.raises(HTTPException) as refused:
            asyncio.run(jobs.upload_proof(UUID(company), file))
        assert refused.value.status_code == 400
    assert not any("/storage/" in path for _, path, _ in database.calls)
    database.tables["companies"][0]["proof_document_path"] = f"{company}/{uid()}.pdf"
    original = database.rpc

    def rpc(name, args):
        if name == "record_company_proof_view":
            raise db.StoreUnavailable("unavailable")
        return original(name, args)

    monkeypatch.setattr(database, "rpc", rpc)
    with scope.use(scope.Scope(str(actors["admin"]), UserRole.ADMIN)):
        with pytest.raises(db.StoreUnavailable):
            jobs.view_proof(UUID(company))


def test_view_proof_hides_legacy_webp_files(proof, journey):
    from uuid import UUID

    from fastapi import HTTPException

    from app.api import jobs
    from app.core import scope
    from app.schemas.user import UserRole

    database, _, company = proof
    database.tables["companies"][0]["proof_document_path"] = f"{company}/{uid()}.webp"
    with scope.use(scope.Scope(str(journey[2]["admin"]), UserRole.ADMIN)):
        with pytest.raises(HTTPException) as refused:
            jobs.view_proof(UUID(company))
        assert refused.value.status_code == 404
    assert not any("/storage/" in url for _, url, _ in database.calls)


@pytest.mark.parametrize("path", ["other/00000000-0000-4000-8000-000000000001.pdf", "../other/proof.pdf", "{company}/../other/proof.pdf"])
def test_proof_path_refuses_legacy_foreign_and_traversal_values(proof, journey, path):
    from uuid import UUID

    from fastapi import HTTPException

    from app.api import jobs
    from app.core import scope
    from app.schemas.user import UserRole

    database, _, company = proof
    database.tables["companies"][0]["proof_document_path"] = path.format(company=company)
    with scope.use(scope.Scope(str(journey[2]["admin"]), UserRole.ADMIN)):
        with pytest.raises(HTTPException) as refused:
            jobs.view_proof(UUID(company))
        assert refused.value.status_code == 404
    assert not any("/storage/" in url for _, url, _ in database.calls)
