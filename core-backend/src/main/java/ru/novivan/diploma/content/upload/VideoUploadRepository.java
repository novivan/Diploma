package ru.novivan.diploma.content.upload;

import java.util.Optional;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Profile;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

@Repository
@Profile("demo")
class VideoUploadRepository {
    private final JdbcClient jdbc;
    private final long learnerId;

    VideoUploadRepository(JdbcClient jdbc, @Value("${diploma.demo.learner-id}") long learnerId) {
        this.jdbc = jdbc;
        this.learnerId = learnerId;
    }

    void create(UUID id, String key, String title, long sizeBytes) {
        jdbc.sql("""
                INSERT INTO content.video_uploads (id, object_key, title, size_bytes)
                VALUES (:id, :key, :title, :sizeBytes)
                """)
                .param("id", id)
                .param("key", key)
                .param("title", title)
                .param("sizeBytes", sizeBytes)
                .update();
    }

    Optional<Upload> find(UUID id) {
        return jdbc.sql("SELECT object_key, size_bytes, status FROM content.video_uploads WHERE id = :id")
                .param("id", id)
                .query((row, index) -> new Upload(row.getString("object_key"), row.getLong("size_bytes"),
                        Status.valueOf(row.getString("status"))))
                .optional();
    }

    void markUploaded(UUID id) {
        jdbc.sql("""
                UPDATE content.video_uploads
                SET status = 'UPLOADED', uploaded_at = now()
                WHERE id = :id AND status = 'AWAITING_UPLOAD'
                """)
                .param("id", id)
                .update();
    }

    Optional<Long> publishedVideoId(UUID uploadId) {
        return jdbc.sql("SELECT id FROM content.videos WHERE source_upload_id = :uploadId")
                .param("uploadId", uploadId)
                .query(Long.class)
                .optional();
    }

    @Transactional
    public Optional<Long> publish(UUID uploadId, String prefix, int durationSeconds) {
        // The demo collection is visible to the configured demo learner.
        jdbc.sql("INSERT INTO learning.enrollments VALUES (:learnerId, 2) ON CONFLICT DO NOTHING")
                .param("learnerId", learnerId)
                .update();
        return jdbc.sql("""
                INSERT INTO content.videos (id, course_id, section_id, title, description, duration_seconds,
                                            published, source_upload_id, hls_prefix)
                SELECT nextval('content.uploaded_video_ids'), 2, 2, title, 'Загруженный урок', :duration,
                       true, id, :prefix
                FROM content.video_uploads
                WHERE id = :uploadId AND status = 'UPLOADED'
                ON CONFLICT (source_upload_id) DO NOTHING
                RETURNING id
                """)
                .param("uploadId", uploadId)
                .param("prefix", prefix)
                .param("duration", durationSeconds)
                .query(Long.class)
                .optional();
    }

    enum Status {
        AWAITING_UPLOAD, UPLOADED
    }

    record Upload(String key, long sizeBytes, Status status) {
    }
}
