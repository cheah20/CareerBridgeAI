-- Limit company proof files to 5 MB and PDF, PNG or JPEG types.
-- Apply after 20261015220000_initial_schema.sql.
update storage.buckets
set file_size_limit = 5242880,
    allowed_mime_types = array['application/pdf', 'image/png', 'image/jpeg']
where id = 'company-documents';
