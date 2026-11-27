import argparse
import json
import os
import secrets
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path
from urllib.request import ProxyHandler, HTTPRedirectHandler, build_opener

from app.demo.cluster import Cluster, ROOT, prerequisites
from app.demo.guard import API_URL, APP_URL, SHIM_URL, child_environment, private_directory
from app.demo.runtime import private_json, validate_data


STATE = Path.home() / ".cache" / "careerbridge-demo"
CONFIG = ROOT / "frontend" / "config" / "demo.json"


def save(path, data):
    if path.is_symlink():
        raise ValueError("Demo files cannot use symbolic links.")
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "w") as output:
        json.dump(data, output)
    os.chmod(path, 0o600)


def control(command):
    private_directory(STATE)
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
        client.settimeout(5)
        client.connect(str(STATE / "control.sock"))
        client.sendall(command.encode())
        return client.recv(1024).decode()


def available(port):
    with socket.socket() as probe:
        # closed connections linger after a stop; a live listener still refuses the bind
        probe.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        probe.bind(("127.0.0.1", port))


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise ValueError("Demo readiness cannot follow redirects.")


def ready():
    opener = build_opener(ProxyHandler({}), NoRedirect())
    for url in (SHIM_URL, API_URL):
        with opener.open(url + "/health", timeout=1) as response:
            if response.status != 200:
                raise RuntimeError("Local demo is not ready.")


def generated():
    return {"supabase_url": SHIM_URL, "api_url": API_URL, "app_url": APP_URL,
            "publishable": secrets.token_urlsafe(48), "service": secrets.token_urlsafe(48),
            "accounts": [{"role": role, "email": role + "@example.test", "password": secrets.token_urlsafe(24)}
                         for role in ("seeker", "recruiter", "admin")]}


def frontend_config(data):
    CONFIG.parent.mkdir(parents=True, exist_ok=True)
    save(CONFIG, {"DEMO_MODE": "true", "SUPABASE_URL": SHIM_URL,
                  "API_BASE_URL": API_URL, "SUPABASE_PUBLISHABLE_KEY": data["publishable"],
                  "DEMO_ACCOUNTS": json.dumps(data["accounts"])})


def seed(cluster, data):
    environment = child_environment(STATE)
    environment.update(DEMO_ENVIRONMENT="local-demo", DEMO_SUPABASE_URL=SHIM_URL,
                       SUPABASE_URL=SHIM_URL, SUPABASE_PUBLISHABLE_KEY=data["publishable"],
                       SUPABASE_SECRET_KEY=data["service"])
    for account in data["accounts"]:
        environment["DEMO_" + account["role"].upper() + "_PASSWORD"] = account["password"]
    result = subprocess.run([sys.executable, "-m", "app.cli.seed_demo", "--confirm-demo"],
                            cwd=ROOT / "ai_backend", env=environment, capture_output=True)
    if result.returncode:
        raise RuntimeError("Demo baseline seed failed. Reset before retrying.")
    from app.demo.fixtures import extra_seekers, proofs, seed_analysis
    with cluster.connect() as connection:
        extra_seekers(connection)
    cluster.sql_file(Path(__file__).with_name("fixtures.sql"))
    with cluster.connect() as connection:
        proofs(connection)
        owner = connection.execute("select id from public.profiles where email=%s and role='job_seeker'",
                                   ("seeker@example.test",)).fetchone()[0]
    seed_analysis(owner)


def serve():
    import threading
    import uvicorn
    from app.demo.server import create_app
    from app.demo.runtime import configuration
    state, data = configuration()
    if state != STATE:
        raise ValueError("The launcher requires its fixed private state directory.")
    for port in (54321, 8000):
        available(port)
    cluster = Cluster(STATE)
    fresh = cluster.start()
    from app.demo.fixtures import catalog, models
    servers = []
    threads = []
    endpoint = STATE / "control.sock"
    try:
        catalog(STATE)
        shim = uvicorn.Server(uvicorn.Config(create_app(cluster.connect, data["publishable"], data["service"]),
                                             host="127.0.0.1", port=54321, access_log=False, log_level="error"))
        servers.append(shim)
        thread = threading.Thread(target=shim.run, daemon=True)
        threads.append(thread)
        thread.start()
        deadline = time.monotonic() + 15
        while not shim.started:
            if time.monotonic() > deadline:
                raise RuntimeError("Demo shim did not start.")
            time.sleep(0.05)
        if fresh:
            models(STATE)
            seed(cluster, data)
            save(STATE / "seeded.json", {"complete": True})
        elif not (STATE / "seeded.json").exists():
            raise RuntimeError("Demo seed is incomplete. Reset before retrying.")
        from app.main import app
        backend = uvicorn.Server(uvicorn.Config(app, host="127.0.0.1", port=8000, access_log=False, log_level="error"))
        servers.append(backend)
        thread = threading.Thread(target=backend.run, daemon=True)
        threads.append(thread)
        thread.start()
        if endpoint.exists():
            endpoint.unlink()
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as listener:
            listener.bind(str(endpoint))
            listener.listen()
            while True:
                client, address = listener.accept()
                with client:
                    client.settimeout(5)
                    command = client.recv(32).decode()
                    if command == "stop":
                        client.sendall(b"stopping")
                        break
                    if command == "status":
                        client.sendall(b"running")
                    else:
                        client.sendall(b"refused")
    finally:
        for server in servers:
            server.should_exit = True
        for thread in threads:
            thread.join(timeout=10)
        cluster.stop()
        endpoint.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description="Manage the disposable local demo.")
    parser.add_argument("command", choices=("start", "stop", "status", "reset", "credentials", "tick", "serve"))
    parser.add_argument("--root", default=str(ROOT))
    args = parser.parse_args()
    phase = "validate local configuration"
    process = None
    try:
        if Path(args.root).resolve() != ROOT:
            raise ValueError("The demo root must be this clean export.")
        if args.command == "serve":
            serve()
            return 0
        if args.command in {"stop", "status"}:
            if not STATE.exists() or not (STATE / "control.sock").exists():
                print("stopped")
                return 0
            print(control(args.command))
            return 0
        if args.command == "credentials":
            data = private_json(private_directory(STATE) / "runtime.json")
            for account in data["accounts"]:
                print(account["role"] + ": " + account["email"])
            print("Passwords appear only on the Local demo login banner.")
            return 0
        if args.command == "tick":
            control("status")
            environment = child_environment(STATE)
            result = subprocess.run([sys.executable, "-c", "from app.core.config import get_settings; get_settings(); from app.agents.worker import run_tick; run_tick()"],
                                    cwd=ROOT / "ai_backend", env=environment, capture_output=True)
            if result.returncode:
                raise RuntimeError("Local demo tick failed.")
            print("Local demo tick completed. No external mail is enabled.")
            return 0
        if args.command == "reset":
            phase = "check database prerequisites"
            prerequisites()
            import psycopg
            private_directory(STATE)
            if (STATE / "control.sock").exists():
                try:
                    control("stop")
                except ConnectionRefusedError:
                    if not (STATE / "control.sock").is_socket():
                        raise ValueError("Unrecognized demo control path.") from None
                    (STATE / "control.sock").unlink()
                deadline = time.monotonic() + 20
                while (STATE / "control.sock").exists():
                    if time.monotonic() > deadline:
                        raise RuntimeError("Demo stop did not finish.")
                    time.sleep(0.1)
            if not (STATE / "runtime.json").is_file():
                raise ValueError("Unrecognized demo state. Refusing reset.")
            validate_data(private_json(STATE / "runtime.json"))
            if any(path.is_symlink() for path in STATE.rglob("*")):
                raise ValueError("Demo state contains a symbolic link. Refusing reset.")
            if (STATE / "postgres" / "postmaster.pid").exists():
                Cluster(STATE).stop()
            shutil.rmtree(STATE)
            CONFIG.unlink(missing_ok=True)
            print("Demo state removed. Rebuilding and starting local services. Restart Flutter when ready.")
        phase = "check application prerequisites"
        prerequisites()
        import psycopg
        import importlib.util
        if not shutil.which("flutter") or any(importlib.util.find_spec(name) is None for name in
                                              ("uvicorn", "fastapi", "jwt", "docx", "pydantic_settings", "httpx", "sklearn", "joblib")):
            raise RuntimeError("Missing local demo application prerequisites. Install the demo requirements in this Python environment and make Flutter available.")
        phase = "check local ports"
        for port in (54321, 8000):
            available(port)
        private_directory(STATE, create=True)
        path = STATE / "runtime.json"
        data = validate_data(private_json(path)) if path.exists() else generated()
        save(path, data)
        frontend_config(data)
        environment = child_environment(STATE)
        if "RELAY_CATALOG_DIR" in os.environ:
            environment["RELAY_CATALOG_DIR"] = os.environ["RELAY_CATALOG_DIR"]
        phase = "start and check local services"
        process = subprocess.Popen([sys.executable, "-m", "app.demo.run", "serve"], cwd=ROOT / "ai_backend",
                         env=environment, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
        deadline = time.monotonic() + 60
        while True:
            if process.poll() is not None:
                raise RuntimeError("Local demo startup failed.")
            try:
                if control("status") == "running":
                    ready()
                    break
            except (OSError, RuntimeError):
                if time.monotonic() > deadline:
                    raise RuntimeError("Local demo startup failed or timed out.") from None
                time.sleep(0.2)
        print("Local demo ready. Start Flutter separately, then open " + APP_URL)
        return 0
    except (ValueError, RuntimeError, OSError, ImportError) as error:
        if process is not None:
            if process.poll() is None:
                process.terminate()
            CONFIG.unlink(missing_ok=True)
        reason = str(error) if isinstance(error, RuntimeError) else "Check prerequisites and private local state."
        print("Local demo could not " + phase + ". " + reason, file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
