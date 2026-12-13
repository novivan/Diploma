package ru.novivan.diploma.content;

import java.util.List;
import java.util.Set;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
public class ContentCatalog {
    private final JdbcClient jdbc;

    public ContentCatalog(JdbcClient jdbc) {
        this.jdbc = jdbc;
    }

    public List<CatalogVideo> publishedVideos(Set<Long> courseIds) {
        if (courseIds.isEmpty()) {
            return List.of();
        }

        return jdbc.sql("""
                SELECT v.id, v.course_id, c.title AS course_title, s.position, v.title, v.description,
                       v.duration_seconds, v.hls_prefix, ARRAY(
                           SELECT p.prerequisite_id
                           FROM content.prerequisites p
                           WHERE p.video_id = v.id
                       ) AS prerequisites
                FROM content.videos v
                JOIN content.courses c ON c.id = v.course_id
                JOIN content.sections s ON s.id = v.section_id
                WHERE v.published AND v.course_id IN (:courseIds)
                ORDER BY v.course_id, s.position, v.id
                """)
                .param("courseIds", courseIds)
                .query((row, index) -> new CatalogVideo(
                        row.getLong("id"),
                        row.getLong("course_id"),
                        row.getString("course_title"),
                        row.getInt("position"),
                        row.getString("title"),
                        row.getString("description"),
                        row.getInt("duration_seconds"),
                        row.getString("hls_prefix"),
                        Set.of((Long[]) row.getArray("prerequisites").getArray())))
                .list();
    }
}
