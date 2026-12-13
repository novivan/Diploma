package ru.novivan.diploma.learning;

import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import org.springframework.stereotype.Service;
import ru.novivan.diploma.content.ContentCatalog;

@Service
public class LearningService {
    private final ContentCatalog catalog;
    private final LearningRepository repository;

    LearningService(ContentCatalog catalog, LearningRepository repository) {
        this.catalog = catalog;
        this.repository = repository;
    }

    public List<LearningProgress> availableVideos(long learnerId) {
        var videos = catalog.publishedVideos(repository.courses(learnerId));
        Map<Long, Integer> watched = repository.watchedSeconds(learnerId);
        List<LearningProgress> progress = videos.stream()
                .map(video -> new LearningProgress(video, watched.getOrDefault(video.id(), 0)))
                .toList();

        Set<Long> completed = new HashSet<>();
        Map<Long, Integer> firstIncompleteSection = new HashMap<>();
        for (var entry : progress) {
            var video = entry.video();
            if (entry.completed()) {
                completed.add(video.id());
            } else {
                firstIncompleteSection.merge(video.courseId(), video.sectionPosition(), Math::min);
            }
        }

        return progress.stream()
                .filter(entry -> {
                    var video = entry.video();
                    int sectionLimit = firstIncompleteSection.getOrDefault(video.courseId(), Integer.MAX_VALUE);
                    return video.sectionPosition() <= sectionLimit && completed.containsAll(video.prerequisiteIds());
                })
                .toList();
    }

    public Optional<LearningProgress> recordWatch(long learnerId, long videoId, int watchedSeconds) {
        return availableVideos(learnerId).stream()
                .filter(entry -> entry.video().id() == videoId)
                .findFirst()
                .map(entry -> {
                    var video = entry.video();
                    if (watchedSeconds < 0 || watchedSeconds > video.durationSeconds()) {
                        throw new IllegalArgumentException("watchedSeconds is outside the video duration");
                    }
                    int totalSeconds = repository.saveProgress(learnerId, videoId, watchedSeconds);
                    return new LearningProgress(video, totalSeconds);
                });
    }
}
