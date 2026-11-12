import secrets
import json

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
    (folder / "roles.json").write_text(json.dumps({"roles": [role]}))
