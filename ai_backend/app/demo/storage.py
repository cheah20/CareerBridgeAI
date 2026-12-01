from urllib.parse import unquote

from app.demo.postgrest import Refused


BUCKETS = {"resumes", "company-documents"}


def object_path(bucket, path):
    decoded = unquote(path)
    if (bucket not in BUCKETS or not decoded or decoded != path or "\\" in path
            or any(part in {"", ".", ".."} for part in path.split("/"))
            or any(ord(char) < 32 or ord(char) == 127 for char in path)):
        raise Refused("unsafe_object_path")
    return path


def limits(connection, bucket, content_type):
    if bucket not in BUCKETS:
        raise Refused("unsupported_bucket")
    row = connection.execute("select file_size_limit, allowed_mime_types from storage.buckets where id=%s", (bucket,)).fetchone()
    mime = content_type.partition(";")[0].strip().lower()
    if not row or not row[0] or mime not in (row[1] or []):
        raise Refused("unsupported_object_type")
    return row[0], mime


async def bounded_bytes(stream, maximum):
    data = bytearray()
    async for chunk in stream:
        if len(data) + len(chunk) > maximum:
            raise Refused("object_too_large")
        data.extend(chunk)
    return bytes(data)


def upload(connection, bucket, path, data, mime, upsert):
    object_path(bucket, path)
    maximum, mime = limits(connection, bucket, mime)
    if len(data) > maximum:
        raise Refused("object_too_large")
    connection.execute("select pg_advisory_xact_lock(hashtextextended(%s, 0))", (bucket + "/" + path,))
    exists = connection.execute("select id from storage.objects where bucket_id=%s and name=%s", (bucket, path)).fetchone()
    if exists and not upsert:
        raise Refused("object_exists")
    if not exists:
        connection.execute("insert into storage.objects(bucket_id, name) values (%s, %s)", (bucket, path))
    connection.execute("""
        insert into demo.object_payloads(bucket_id, name, payload, mime, size)
        values (%s, %s, %s, %s, %s)
        on conflict (bucket_id, name) do update set payload=excluded.payload, mime=excluded.mime, size=excluded.size
    """, (bucket, path, data, mime, len(data)))


def download(connection, bucket, path):
    object_path(bucket, path)
    row = connection.execute("""
        select p.payload, p.mime from demo.object_payloads p
        join storage.objects o on o.bucket_id=p.bucket_id and o.name=p.name
        where p.bucket_id=%s and p.name=%s
    """, (bucket, path)).fetchone()
    if not row:
        raise Refused("object_not_found")
    return bytes(row[0]), row[1]


def remove(connection, bucket, path):
    object_path(bucket, path)
    connection.execute("select pg_advisory_xact_lock(hashtextextended(%s, 0))", (bucket + "/" + path,))
    connection.execute("delete from demo.object_payloads where bucket_id=%s and name=%s", (bucket, path))
    connection.execute("delete from storage.objects where bucket_id=%s and name=%s", (bucket, path))
