import json
import os
import stat
from pathlib import Path

from app.demo.guard import API_URL, APP_URL, SHIM_URL, local_url, private_directory


def private_json(path):
    path = Path(path)
    if path.is_symlink():
        raise ValueError("Demo configuration cannot use symbolic links.")
    info = path.stat()
    if info.st_uid != os.getuid() or not stat.S_ISREG(info.st_mode) or stat.S_IMODE(info.st_mode) != 0o600:
        raise ValueError("Demo configuration must be private and owned by this user.")
    return json.loads(path.read_text())


def configuration():
    if os.environ.get("DEMO_MODE") != "1":
        raise ValueError("Demo entry points require explicit local demo mode.")
    state = private_directory(os.environ.get("DEMO_STATE", ""))
    data = private_json(state / "runtime.json")
    validate_data(data)
    return state, data


def validate_data(data):
    if not isinstance(data, dict):
        raise ValueError("Invalid private demo configuration.")
    for name, expected in (("supabase_url", SHIM_URL), ("api_url", API_URL), ("app_url", APP_URL)):
        local_url(data.get(name, ""), expected)
    if (not isinstance(data.get("publishable"), str) or len(data["publishable"]) < 32
            or not isinstance(data.get("service"), str) or len(data["service"]) < 32
            or data["publishable"] == data["service"]):
        raise ValueError("Generated demo credentials are required.")
    accounts = data.get("accounts")
    if not isinstance(accounts, list) or len(accounts) != 3:
        raise ValueError("Three fictional demo accounts are required.")
    roles = set()
    for account in accounts:
        if (not isinstance(account, dict) or account.get("role") not in {"seeker", "recruiter", "admin"}
                or account.get("email") != account["role"] + "@example.test"
                or not isinstance(account.get("password"), str) or len(account["password"]) < 12):
            raise ValueError("Invalid fictional demo account.")
        roles.add(account["role"])
    if len(roles) != 3:
        raise ValueError("Demo account roles must be distinct.")
    return data


def settings():
    state, data = configuration()
    from app.core.config import Settings

    class DemoSettings(Settings):
        @classmethod
        def settings_customise_sources(cls, settings_cls, init_settings, env_settings, dotenv_settings, file_secret_settings):
            return (init_settings,)

    return DemoSettings(_env_file=None, supabase_url=SHIM_URL,
                        supabase_publishable_key=data["publishable"], supabase_secret_key=data["service"],
                        app_url=APP_URL, cors_origins=[APP_URL], testing_mode=False,
                        agent_heartbeat_seconds=0, deepseek_api_key="", mail_provider="",
                        llm_daily_requests_per_user=0, llm_monthly_budget_usd=0)
