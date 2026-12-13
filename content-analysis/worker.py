import logging
import os
import subprocess
import time
from pathlib import Path
from tempfile import TemporaryDirectory
from uuid import uuid4

import boto3
import psycopg
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError
from nudenet import NudeDetector
from psycopg.errors import UndefinedTable

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger(__name__)
EXPLICIT_CLASSES = {
    "ANUS_EXPOSED",
    "FEMALE_BREAST_EXPOSED",
    "FEMALE_GENITALIA_EXPOSED",
    "MALE_GENITALIA_EXPOSED",
}
MIN_CONFIDENCE = 0.80
MAX_SOURCE_BYTES = 100 * 1024 * 1024

CLAIM = """
WITH next_job AS (
    SELECT upload_id FROM media.jobs
    WHERE status = 'PENDING_MODERATION' OR (status = 'MODERATING' AND lease_until < now())
    ORDER BY queued_at, upload_id
    LIMIT 1 FOR UPDATE SKIP LOCKED
)
UPDATE media.jobs AS job
SET status = 'MODERATING', attempt_id = %s, lease_until = now() + interval '10 minutes'
FROM next_job
WHERE job.upload_id = next_job.upload_id
RETURNING job.upload_id, job.source_key
"""


class ModerationModelError(Exception):
    pass


def download_source(s3, bucket, key, destination):
    response = s3.get_object(Bucket=bucket, Key=key)
    body = response["Body"]
    try:
        expected = response["ContentLength"]
        if not 1 <= expected <= MAX_SOURCE_BYTES:
            raise ValueError("Source must be between 1 byte and 100 MiB")
        received = 0
        with destination.open("wb") as file:
            while chunk := body.read(1024 * 1024):
                received += len(chunk)
                if received > expected:
                    raise ValueError("Source size changed during download")
                file.write(chunk)
        if received != expected:
            raise ValueError("Source download was incomplete")
    finally:
        body.close()


def find_explicit_frame(detector, directory):
    subprocess.run([
        "ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", "-xerror",
        "-protocol_whitelist", "file", "-threads", "1", "-f", "mov", "-i", "source.mov",
        "-map", "0:V:0", "-an", "-t", "120",
        "-filter_threads", "1",
        "-vf", "select='isnan(prev_selected_t)+gte(t-prev_selected_t,2)',"
        "scale=w='min(iw,640)':h='min(ih,640)':force_original_aspect_ratio=decrease",
        "-fps_mode", "vfr", "-frames:v", "60", "-threads", "1", "frame-%03d.jpg",
    ], cwd=directory, check=True, timeout=120, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    frames = sorted(directory.glob("frame-*.jpg"))
    if not frames:
        raise ValueError("Source contains no decodable video frames")

    for frame in frames:
        try:
            detections = detector.detect(str(frame))
            for detection in detections:
                if detection["class"] in EXPLICIT_CLASSES and detection["score"] >= MIN_CONFIDENCE:
                    return detection["class"]
        except Exception as exc:
            raise ModerationModelError("Inference failed") from exc
    return None


def moderate(connection, s3, bucket, detector, upload_id, source_key, attempt_id):
    try:
        with TemporaryDirectory(prefix="diploma-moderation-") as work:
            directory = Path(work)
            download_source(s3, bucket, source_key, directory / "source.mov")
            detection = find_explicit_frame(detector, directory)
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, ValueError, OSError,
            BotoCoreError, ClientError):
        log.exception("Could not extract frames for upload %s", upload_id)
        status, error = "FAILED", "Could not read the source or extract frames for moderation"
    except ModerationModelError:
        log.exception("Moderation model failed for upload %s", upload_id)
        status, error = "FAILED", "Moderation model failed"
    else:
        if detection is None:
            status, error = "QUEUED", None
        else:
            status, error = "REJECTED", "Explicit visual content detected"

    result = connection.execute("""
        UPDATE media.jobs SET status = %s, error = %s, attempt_id = NULL, lease_until = NULL,
            approved_at = CASE WHEN %s THEN now() END
        WHERE upload_id = %s AND attempt_id = %s AND status = 'MODERATING'
        """, (status, error, status == "QUEUED", upload_id, attempt_id))
    if result.rowcount:
        log.info("Moderation for upload %s: %s (%s)", upload_id, status, error or "approved")


def main():
    detector = NudeDetector()
    s3 = boto3.client("s3", endpoint_url=os.environ["S3_ENDPOINT"], region_name="us-east-1",
                      config=Config(s3={"addressing_style": "path"},
                                    connect_timeout=5, read_timeout=20,
                                    retries={"total_max_attempts": 2}))
    bucket = os.environ["S3_BUCKET"]
    while True:
        try:
            with psycopg.connect(autocommit=True, connect_timeout=5) as connection:
                while True:
                    attempt_id = uuid4()
                    job = connection.execute(CLAIM, (attempt_id,)).fetchone()
                    if job is None:
                        time.sleep(1)
                        continue
                    upload_id, source_key = job
                    moderate(connection, s3, bucket, detector, upload_id, source_key, attempt_id)
        except UndefinedTable:
            log.info("Waiting for core-backend to apply the media job migration")
        except psycopg.Error as exc:
            log.warning("Database unavailable: %s", exc)
        time.sleep(3)


if __name__ == "__main__":
    main()
