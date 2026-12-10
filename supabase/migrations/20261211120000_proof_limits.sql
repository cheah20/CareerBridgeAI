update storage.buckets
set file_size_limit = 5242880,
    allowed_mime_types = array['application/pdf', 'image/png', 'image/jpeg']
where id = 'company-documents';
