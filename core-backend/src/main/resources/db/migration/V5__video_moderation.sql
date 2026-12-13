ALTER TABLE media.jobs DROP CONSTRAINT jobs_status_check;
ALTER TABLE media.jobs ADD COLUMN approved_at timestamptz;

ALTER TABLE media.jobs ADD CONSTRAINT jobs_status_check CHECK (status IN (
    'PENDING_MODERATION', 'MODERATING', 'REJECTED',
    'QUEUED', 'PROCESSING', 'READY', 'FAILED', 'PUBLISHED'
));

-- Unpublished jobs from before this migration have no moderation decision.
UPDATE media.jobs
SET status = 'PENDING_MODERATION', attempt_id = NULL, lease_until = NULL,
    hls_prefix = NULL, duration_seconds = NULL
WHERE status IN ('QUEUED', 'PROCESSING', 'READY');

CREATE INDEX media_jobs_moderation_idx ON media.jobs (queued_at, upload_id)
    WHERE status IN ('PENDING_MODERATION', 'MODERATING');
