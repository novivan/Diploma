package ru.novivan.diploma.content.upload;

import java.util.Optional;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
@Profile("demo")
class VideoUploadRepository {
    private final JdbcClient jdbc;

    VideoUploadRepository(JdbcClient jdbc) {
        this.jdbc = jdbc;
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

    enum Status {
        AWAITING_UPLOAD, UPLOADED
    }

    record Upload(String key, long sizeBytes, Status status) {
    }
}
