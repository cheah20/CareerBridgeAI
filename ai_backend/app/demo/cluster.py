import os
import shutil
import subprocess
from pathlib import Path

from app.demo.guard import child_environment, private_directory


ROOT = Path(__file__).resolve().parents[3]


def prerequisites():
    missing = [name for name in ("initdb", "pg_ctl", "psql") if not shutil.which(name)]
    if missing:
        raise RuntimeError("Missing Postgres prerequisites: " + ", ".join(missing))


class Cluster:
    def __init__(self, state):
        self.state = private_directory(state)
        self.data = self.state / "postgres"
        self.socket = self.state / "socket"
        self.environment = child_environment(self.state)
        self.environment.update(PGHOST=str(self.socket), PGPORT="55439", PGUSER="postgres", PGDATABASE="postgres")

    def command(self, args):
        result = subprocess.run(args, env=self.environment, capture_output=True, text=True)
        if result.returncode:
            raise RuntimeError("Local database command failed: " + Path(args[0]).name)
        return result.stdout

    def sql_file(self, path):
        return self.command(["psql", "-X", "-v", "ON_ERROR_STOP=1", "-f", str(path)])

    def start(self):
        prerequisites()
        private_directory(self.socket, create=True)
        fresh = not self.data.exists()
        if not fresh:
            private_directory(self.data)
            if not (self.data / "PG_VERSION").is_file():
                raise RuntimeError("Unrecognized demo database directory.")
        else:
            self.command(["initdb", "-D", str(self.data), "-U", "postgres", "-A", "trust", "-E", "UTF8", "--no-locale"])
        self.command(["pg_ctl", "-D", str(self.data), "-l", str(self.state / "postgres.log"),
                      "-o", f"-F -k {self.socket} -p 55439 -c listen_addresses='' -c log_min_messages=panic -c log_min_error_statement=panic -c log_parameter_max_length_on_error=0", "-w", "start"])
        if fresh:
            try:
                self.sql_file(Path(__file__).with_name("bootstrap.sql"))
                for migration in sorted((ROOT / "supabase" / "migrations").glob("*.sql")):
                    self.sql_file(migration)
            except Exception:
                self.stop()
                raise
        return fresh

    def stop(self):
        private_directory(self.data)
        self.command(["pg_ctl", "-D", str(self.data), "-m", "fast", "-w", "stop"])

    def connect(self):
        import psycopg
        return psycopg.connect(host=str(self.socket), port=55439, user="postgres", dbname="postgres")
