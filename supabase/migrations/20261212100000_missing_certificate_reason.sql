-- Add a missing certificate rejection reason for recruiters.
-- Apply after 20261110230000_rejection_reasons.sql.
alter type public.application_rejection_reason add value if not exists 'missing_certificate';
