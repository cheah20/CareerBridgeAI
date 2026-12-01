# Backup and recovery

The owner runs backups and restores outside the web app. Keep the backend key in the backend environment. Never put credentials, exports or object listings in source control or application logs.

Take a database export every day, including application tables, authentication records, schema, policies, functions and migration history. Back up storage object bytes separately every day and before a release or restore. Storage metadata in a database export does not contain the uploaded files. Include every private bucket. Preserve object paths and metadata in an encrypted manifest with checksums. Preserve model artifacts, their registry and evaluation outputs separately so the deployed version can be restored without training again.

Encrypt backups, restrict access to the owner and designated recovery operators, and keep a separate copy outside the running project. Retain daily copies for thirty days and monthly copies for a year. Apply the account deletion policy to retained copies and record deletions that must be replayed after recovery. Confirm these retention periods with the owner before enabling scheduled backups.

Pause writes and workers while taking a matched database and storage snapshot. Record its time and run the following from `ai_backend` using backend environment settings supplied by the owner:

```sh
python -m app.cli.backup_check > /tmp/backup-before.json
```

The command only reads aggregate counts through the backend client. It reports exact row counts for public and authentication tables, and object counts for each bucket, including empty buckets. It never lists addresses, object paths or row contents. It requires the new migration and a backend service role. Counts describe database storage metadata, so also verify the separately copied file bytes against the private checksum manifest. Counts alone cannot prove that a backup is complete or correct.

Restore into an isolated project first. Disable scheduled ticks, mail delivery and external integrations before starting. Restore the database using the matching platform restore procedure, preserving authentication records and migration history. Restore bucket configuration and object bytes from the same snapshot using the storage service, preserving paths. Reconcile restored object metadata against actual files rather than assuming a database restore uploaded them. Restore the matching model files and registry. Provision credentials through the backend environment, never from the backup document.

Run the comparison command against the restored project and save its output as `/tmp/backup-after.json`. Compare the two count files. Resolve every difference, then verify object checksums, private bucket access, cross-user and cross-company isolation, manual approval controls and the selected model version. Replay deletions made after the snapshot. Keep workers paused until pending tasks and contact receipts have been reconciled to prevent duplicate actions. The owner explicitly authorizes switching traffic and resuming workers.

Rehearse quarterly and before a major storage or schema change using synthetic records in an isolated project. Include an empty bucket, an uploaded object and a deleted object. Deliberately omit one object and one row to confirm the comparison detects loss; restore them and confirm the checks pass. Run backend tests and every SQL check, then exercise sign-in, upload, application submission and manual recruiter status changes with mail disabled. Record snapshot time, restore duration and structural pass or fail results only. Remove rehearsal copies when finished. A failed rehearsal blocks use of that backup procedure until corrected.
