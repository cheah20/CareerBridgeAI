import json
import secrets
import shutil
from pathlib import Path

from app.demo.auth import Auth


def extra_seekers(connection):
    auth = Auth()
    for name in ("fictional-maple", "fictional-willow"):
        auth.create_user(connection, {"email": name + "@example.test", "password": secrets.token_urlsafe(24),
                                      "data": {"role": "job_seeker"}})


def catalog(state):
    folder = state / "runtime" / "catalog"
    folder.mkdir(parents=True, exist_ok=True, mode=0o700)
    role = {"id": "python-developer", "title": "Python Developer",
            "field": "Information & Communication Technology", "aka": ["Fictional Python Workshop"],
            "postings": {"total": 0}, "skills": {"essential": ["Python", "SQL"],
                "optional": [], "tools": [], "soft": [], "market_core": [], "market_common": []}}
    source = Path(__file__).resolve().parents[2] / "data" / "catalog"
    if (source / "roles.json").is_file() and (source / "roles_map.json").is_file():
        shutil.copyfile(source / "roles.json", folder / "roles.json")
        shutil.copyfile(source / "roles_map.json", folder / "roles_map.json")
        return
    (folder / "roles.json").write_text(json.dumps({"roles": [role]}))
