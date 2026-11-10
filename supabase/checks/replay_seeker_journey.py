import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time


ROOT = Path(__file__).resolve().parents[2]
STUB = """
create role anon;
create role authenticated;
create role service_role bypassrls;
create schema auth;
create table auth.users(id uuid primary key, email text, raw_user_meta_data jsonb);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
create schema storage;
create table storage.buckets(id text primary key, name text, public boolean,
  file_size_limit bigint, allowed_mime_types text[]);
create table storage.objects(id uuid primary key default gen_random_uuid(), bucket_id text, name text);
alter table storage.objects enable row level security;
create function storage.foldername(text) returns text[] language sql immutable as $$
  select (string_to_array($1, '/'))[1:array_length(string_to_array($1, '/'), 1)-1]
$$;
grant usage on schema public, auth, storage to anon, authenticated, service_role;
grant select on storage.objects to authenticated;
grant all on all tables in schema storage to service_role;
"""


def main():
    binaries = {name: shutil.which(name) for name in ('initdb', 'pg_ctl', 'psql')}
    missing = [name for name, path in binaries.items() if path is None]
    if missing:
        raise SystemExit('Cannot run disposable replay; missing: ' + ', '.join(missing))
    with tempfile.TemporaryDirectory(prefix='seeker-replay-') as directory:
        base = Path(directory)
        data = base / 'data'
        env = {key: value for key, value in os.environ.items() if not key.startswith('PG')}
        env.update(PGHOST=str(base), PGPORT='55439', PGUSER='postgres', PGDATABASE='postgres')
        command = [binaries['psql'], '-X', '-v', 'ON_ERROR_STOP=1']

        def sql(statement):
            return subprocess.run(command + ['-Atc', statement], env=env, text=True,
                                  capture_output=True, check=True).stdout.strip()

        subprocess.run([binaries['initdb'], '-D', str(data), '-U', 'postgres', '-A', 'trust'],
                       check=True, capture_output=True, text=True)
        subprocess.run([binaries['pg_ctl'], '-D', str(data), '-l', str(base / 'server.log'),
                        '-o', f"-F -k {base} -p 55439 -c listen_addresses=''", '-w', 'start'],
                       check=True, capture_output=True, text=True)
        try:
            sql(STUB)
            for migration in sorted((ROOT / 'supabase/migrations').glob('*.sql')):
                subprocess.run(command + ['-f', str(migration)], env=env, check=True,
                               capture_output=True, text=True)
            subprocess.run(command + ['-f', str(ROOT / 'supabase/checks/seeker_journey_check.sql')],
                           env=env, check=True)
            subprocess.run(command + ['-f', str(ROOT / 'supabase/checks/coach_restore_check.sql')],
                           env=env, check=True)
            concurrent_limit(command, env, sql)
        except subprocess.CalledProcessError as error:
            raise SystemExit(error.stderr or str(error)) from error
        finally:
            subprocess.run([binaries['pg_ctl'], '-D', str(data), '-m', 'immediate', '-w', 'stop'],
                           check=True, capture_output=True, text=True)


def concurrent_limit(command, env, sql):
    owner = sql("insert into auth.users(id, email, raw_user_meta_data) values "
                "(gen_random_uuid(), 'race@example.test', '{}') returning id").splitlines()[0]
    reserve = f"select id from public.reserve_resume('{owner}', 'synthetic.pdf', 'application/pdf', 1000);"
    sql(reserve * 4)
    first = subprocess.Popen(command + ['-At'], env=env, stdin=subprocess.PIPE,
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, bufsize=1)
    second = None
    try:
        first.stdin.write('begin;\n' + reserve + '\n\\echo slot_reserved\n')
        first.stdin.flush()
        while first.stdout.readline().strip() != 'slot_reserved':
            if first.poll() is not None:
                raise AssertionError('first reservation failed: ' + first.stderr.read())
        second = subprocess.Popen(command + ['-Atc', reserve], env=env,
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        deadline = time.monotonic() + 10
        waiting = False
        while time.monotonic() < deadline and second.poll() is None:
            waiting = sql("select exists(select 1 from pg_stat_activity where pid <> pg_backend_pid() "
                          "and wait_event_type = 'Lock' and query like '%reserve_resume%')") == 't'
            if waiting:
                break
            time.sleep(0.02)
        first.stdin.write('commit;\n\\q\n')
        first.stdin.flush()
        first.wait(timeout=10)
        _, error = second.communicate(timeout=10)
        count = sql(f"select count(*) from public.resumes where owner_id = '{owner}'")
        if not waiting or first.returncode != 0 or second.returncode == 0 or count != '5':
            raise AssertionError(f'WRONG: concurrent limit; waited={waiting}, count={count}, error={error}')
        print('ok: two sessions cannot reserve a sixth resume')
        print('PASS: disposable migration replay, SQL checks and concurrent upload limit')
    finally:
        for process in (first, second):
            if process is not None and process.poll() is None:
                process.kill()
                process.wait()


if __name__ == '__main__':
    main()
