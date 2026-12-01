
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

create schema demo;
revoke all on schema demo from public, anon, authenticated;
create table demo.passwords (
  user_id uuid primary key references auth.users(id) on delete cascade,
  salt bytea not null,
  digest bytea not null,
  created_at timestamptz not null default now()
);
create table demo.sessions (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  refresh_digest bytea not null unique,
  expires_at timestamptz not null
);
create table demo.object_payloads (
  bucket_id text not null,
  name text not null,
  payload bytea not null,
  mime text not null,
  size bigint not null check (size >= 0 and size = octet_length(payload)),
  primary key (bucket_id, name)
);
