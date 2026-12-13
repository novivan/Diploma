CREATE SCHEMA media;

CREATE TABLE media.jobs (
    upload_id uuid PRIMARY KEY REFERENCES content.video_uploads (id),
    source_key text NOT NULL,
    status text NOT NULL CHECK (status IN ('QUEUED', 'PROCESSING', 'READY', 'FAILED', 'PUBLISHED')),
    queued_at timestamptz NOT NULL DEFAULT now(),
    attempt_id uuid,
    lease_until timestamptz,
    hls_prefix text,
    duration_seconds integer,
    error text
);

CREATE INDEX media_jobs_claim_idx ON media.jobs (queued_at, upload_id)
    WHERE status IN ('QUEUED', 'PROCESSING');
