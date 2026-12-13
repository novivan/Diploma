CREATE TABLE content.video_uploads (
    id uuid PRIMARY KEY,
    object_key text NOT NULL UNIQUE,
    title text NOT NULL,
    size_bytes bigint NOT NULL CHECK (size_bytes > 0),
    status text NOT NULL DEFAULT 'AWAITING_UPLOAD' CHECK (status IN ('AWAITING_UPLOAD', 'UPLOADED')),
    created_at timestamptz NOT NULL DEFAULT now(),
    uploaded_at timestamptz
);
