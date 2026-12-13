package ru.novivan.diploma.feed;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.PositiveOrZero;
import java.util.List;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;
import ru.novivan.diploma.learning.LearningProgress;
import ru.novivan.diploma.learning.LearningService;

@RestController
@Profile("demo")
@RequestMapping("/api/demo")
public class DemoFeedController {
    private final LearningService learning;
    private final long learnerId;

    public DemoFeedController(LearningService learning, @Value("${diploma.demo.learner-id}") long learnerId) {
        this.learning = learning;
        this.learnerId = learnerId;
    }

    @GetMapping("/feed")
    List<FeedItem> feed() {
        return learning.availableVideos(learnerId).stream().map(FeedItem::from).toList();
    }

    @PostMapping("/videos/{videoId}/watch")
    FeedItem watch(@PathVariable("videoId") long videoId, @Valid @RequestBody WatchRequest request) {
        try {
            return learning.recordWatch(learnerId, videoId, request.watchedSeconds())
                    .map(FeedItem::from)
                    .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Video is unavailable"));
        } catch (IllegalArgumentException ex) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, ex.getMessage(), ex);
        }
    }

    record WatchRequest(@NotNull @PositiveOrZero Integer watchedSeconds) {
    }

    record FeedItem(
            long id, String courseTitle, String title, String description,
            int durationSeconds, int watchedSeconds, boolean completed
    ) {
        static FeedItem from(LearningProgress entry) {
            var video = entry.video();
            return new FeedItem(video.id(), video.courseTitle(), video.title(), video.description(),
                    video.durationSeconds(), entry.watchedSeconds(), entry.completed());
        }
    }
}
