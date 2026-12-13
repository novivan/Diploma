CREATE SEQUENCE content.uploaded_video_ids START WITH 1000;

ALTER TABLE content.videos
    ADD COLUMN source_upload_id uuid UNIQUE REFERENCES content.video_uploads (id),
    ADD COLUMN hls_prefix text;
