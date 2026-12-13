import logging
import math
import os
import re
import subprocess
import time
from pathlib import Path
from tempfile import TemporaryDirectory
from uuid import uuid4

import boto3
import psycopg
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError
from psycopg.errors import UndefinedColumn, UndefinedTable

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger(__name__)
MEDIA_TYPES = {"index.m3u8": "application/vnd.apple.mpegurl", "init.mp4": "video/mp4"}
MAX_SOURCE_BYTES = 100 * 1024 * 1024
INVALID_VIDEO = "Expected a readable MOV or MP4 with video and duration from 1 to 120 seconds"

CLAIM = """
WITH next_job AS (
    SELECT upload_id FROM media.jobs
    WHERE approved_at IS NOT NULL
      AND (status = 'QUEUED' OR (status = 'PROCESSING' AND lease_until < now()))
    ORDER BY queued_at, upload_id
    LIMIT 1 FOR UPDATE SKIP LOCKED
)
UPDATE media.jobs AS job
SET status = 'PROCESSING', attempt_id = %s, lease_until = now() + interval '10 minutes'
FROM next_job
WHERE job.upload_id = next_job.upload_id
RETURNING job.upload_id, job.source_key
"""


def run_tool(name, arguments, directory, timeout):
    try:
        # Keep encoder output on disk so a malformed file cannot fill memory with diagnostics.
        with TemporaryDirectory(dir=directory) as logs:
            output = Path(logs, "output")
            with output.open("wb") as file:
                subprocess.run([name, *arguments], cwd=directory, stdout=file, stderr=file,
                               check=True, timeout=timeout)
            with output.open("rb") as file:
                return file.read(4096).decode("utf-8", errors="replace")
    except subprocess.TimeoutExpired as exc:
        raise ValueError(f"{name} timed out") from exc
    except subprocess.CalledProcessError as exc:
        raise ValueError(INVALID_VIDEO) from exc


def encode(directory):
    probe = run_tool("ffprobe", [
        "-v", "error", "-protocol_whitelist", "file", "-f", "mov", "-show_entries", "format=duration",
        "-of", "default=noprint_wrappers=1:nokey=1", "source.mov",
    ], directory, 20)
    try:
        duration = float(probe.strip())
    except ValueError as exc:
        raise ValueError(INVALID_VIDEO) from exc
    if not 1 <= duration <= 120:
        raise ValueError(INVALID_VIDEO)

    output = directory / "hls"
    output.mkdir()
    run_tool("ffmpeg", [
        "-nostdin", "-hide_banner", "-loglevel", "error", "-xerror",
        "-protocol_whitelist", "file", "-f", "mov", "-i", "source.mov",
        "-map", "0:V:0", "-map", "0:a:0?", "-t", "120",
        "-vf", "scale=w='min(iw,720)':h='min(ih,1280)':force_original_aspect_ratio=decrease:force_divisible_by=2,fps=30,setsar=1",
        "-c:v", "libx264", "-preset", "fast", "-crf", "23", "-maxrate", "2500k", "-bufsize", "5000k",
        "-pix_fmt", "yuv420p", "-profile:v", "high", "-level:v", "4.1",
        "-g", "120", "-sc_threshold", "0", "-c:a", "aac", "-b:a", "96k", "-ar", "48000", "-ac", "2",
        "-f", "hls", "-hls_time", "4", "-hls_playlist_type", "vod",
        "-hls_segment_type", "fmp4", "-hls_flags", "independent_segments",
        "-hls_fmp4_init_filename", "init.mp4", "-hls_segment_filename", "hls/segment-%03d.m4s", "hls/index.m3u8",
    ], directory, 240)

    lines = (output / "index.m3u8").read_text().splitlines()
    segments = [line for line in lines if line and not line.startswith("#")]
    duration = sum(float(line[8:].split(",", 1)[0]) for line in lines if line.startswith("#EXTINF:"))
    if (not math.isfinite(duration) or duration < 1 or "#EXT-X-ENDLIST" not in lines
            or '#EXT-X-MAP:URI="init.mp4"' not in lines
            or not segments or any(not re.fullmatch(r"segment-[0-9]{3}\.m4s", name) for name in segments)):
        raise ValueError("FFmpeg did not produce a complete HLS playlist")
    assets = ["init.mp4", *segments, "index.m3u8"]
    if any((output / name).stat().st_size == 0 for name in assets):
        raise ValueError("FFmpeg produced an empty HLS asset")
    return min(120, math.floor(duration + 0.000001)), assets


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


def process_job(connection, s3, bucket, upload_id, source_key, attempt_id):
    prefix = f"hls/{upload_id}/{attempt_id}"
    try:
        with TemporaryDirectory(prefix="diploma-hls-") as work:
            directory = Path(work)
            download_source(s3, bucket, source_key, directory / "source.mov")
            duration, assets = encode(directory)
            for name in assets:
                lease = connection.execute("""
                    UPDATE media.jobs SET lease_until = now() + interval '10 minutes'
                    WHERE upload_id = %s AND attempt_id = %s AND status = 'PROCESSING'
                    """, (upload_id, attempt_id))
                if not lease.rowcount:
                    return
                media_type = MEDIA_TYPES.get(name, "video/iso.segment")
                with (directory / "hls" / name).open("rb") as body:
                    s3.put_object(Bucket=bucket, Key=f"{prefix}/{name}", Body=body, ContentType=media_type)
    except (ValueError, OSError, BotoCoreError, ClientError) as exc:
        log.warning("Processing upload %s failed: %s", upload_id, exc)
        error = str(exc) if isinstance(exc, ValueError) else "Could not read the source or write HLS to storage"
        connection.execute("""
            UPDATE media.jobs SET status = 'FAILED', error = %s, lease_until = NULL
            WHERE upload_id = %s AND attempt_id = %s AND status = 'PROCESSING'
            """, (error, upload_id, attempt_id))
        return

    result = connection.execute("""
        UPDATE media.jobs SET status = 'READY', hls_prefix = %s, duration_seconds = %s, lease_until = NULL
        WHERE upload_id = %s AND attempt_id = %s AND status = 'PROCESSING'
        """, (prefix, duration, upload_id, attempt_id))
    if result.rowcount:
        log.info("HLS ready for upload %s", upload_id)


def main():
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
                    log.info("Processing upload %s", upload_id)
                    process_job(connection, s3, bucket, upload_id, source_key, attempt_id)
        except (UndefinedColumn, UndefinedTable):
            log.info("Waiting for core-backend to apply the media job migration")
        except psycopg.Error as exc:
            log.warning("Database unavailable: %s", exc)
        time.sleep(3)


if __name__ == "__main__":
    main()
