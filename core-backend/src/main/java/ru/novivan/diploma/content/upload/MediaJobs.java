package ru.novivan.diploma.content.upload;

import java.util.Optional;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
@Profile("demo")
class MediaJobs {
    private final JdbcClient jdbc;

    MediaJobs(JdbcClient jdbc) {
        this.jdbc = jdbc;
    }

    void enqueue(UUID id, String sourceKey) {
        jdbc.sql("""
                INSERT INTO media.jobs (upload_id, source_key, status)
                VALUES (:id, :sourceKey, 'PENDING_MODERATION')
                ON CONFLICT (upload_id) DO UPDATE SET
                    status = 'PENDING_MODERATION', queued_at = now(), error = NULL,
                    attempt_id = NULL, lease_until = NULL, approved_at = NULL
                WHERE media.jobs.status = 'FAILED'
                """)
                .param("id", id).param("sourceKey", sourceKey).update();
    }

    Optional<JobStatus> status(UUID id) {
        return jdbc.sql("SELECT status, error FROM media.jobs WHERE upload_id = :id")
                .param("id", id)
                .query((row, index) -> new JobStatus(row.getString("status"), row.getString("error")))
                .optional();
    }

    Optional<ReadyJob> lockReady() {
        return jdbc.sql("""
                SELECT upload_id, hls_prefix, duration_seconds FROM media.jobs
                WHERE status = 'READY'
                ORDER BY queued_at, upload_id LIMIT 1 FOR UPDATE SKIP LOCKED
                """)
                .query((row, index) -> new ReadyJob(row.getObject("upload_id", UUID.class),
                        row.getString("hls_prefix"), row.getInt("duration_seconds")))
                .optional();
    }

    void markPublished(UUID id) {
        jdbc.sql("UPDATE media.jobs SET status = 'PUBLISHED' WHERE upload_id = :id")
                .param("id", id).update();
    }

    record JobStatus(String status, String error) {
    }

    record ReadyJob(UUID uploadId, String prefix, int durationSeconds) {
    }
}
