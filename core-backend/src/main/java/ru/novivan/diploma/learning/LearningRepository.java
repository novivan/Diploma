package ru.novivan.diploma.learning;

import java.util.HashMap;
import java.util.Map;
import java.util.Set;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

@Repository
class LearningRepository {
    private final JdbcClient jdbc;

    LearningRepository(JdbcClient jdbc) {
        this.jdbc = jdbc;
    }

    Set<Long> courses(long learnerId) {
        return jdbc.sql("SELECT course_id FROM learning.enrollments WHERE learner_id = :learnerId")
                .param("learnerId", learnerId)
                .query(Long.class)
                .set();
    }

    Map<Long, Integer> watchedSeconds(long learnerId) {
        return jdbc.sql("SELECT video_id, watched_seconds FROM learning.video_progress WHERE learner_id = :learnerId")
                .param("learnerId", learnerId)
                .query(rows -> {
                    Map<Long, Integer> progress = new HashMap<>();
                    while (rows.next()) {
                        progress.put(rows.getLong("video_id"), rows.getInt("watched_seconds"));
                    }
                    return progress;
                });
    }

    int saveProgress(long learnerId, long videoId, int watchedSeconds) {
        return jdbc.sql("""
                INSERT INTO learning.video_progress (learner_id, video_id, watched_seconds)
                VALUES (:learnerId, :videoId, :watchedSeconds)
                ON CONFLICT (learner_id, video_id) DO UPDATE
                SET watched_seconds = GREATEST(learning.video_progress.watched_seconds, EXCLUDED.watched_seconds)
                RETURNING watched_seconds
                """)
                .param("learnerId", learnerId)
                .param("videoId", videoId)
                .param("watchedSeconds", watchedSeconds)
                .query(Integer.class)
                .single();
    }
}
