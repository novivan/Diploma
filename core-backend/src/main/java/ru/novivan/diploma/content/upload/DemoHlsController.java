package ru.novivan.diploma.content.upload;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Profile;
import org.springframework.core.io.InputStreamResource;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;
import ru.novivan.diploma.learning.LearningService;
import software.amazon.awssdk.core.exception.SdkException;
import software.amazon.awssdk.services.s3.model.S3Exception;

@Profile("demo")
@RestController
class DemoHlsController {
    private final LearningService learning;
    private final SourceVideoStorage storage;
    private final long learnerId;

    DemoHlsController(LearningService learning, SourceVideoStorage storage,
                      @Value("${diploma.demo.learner-id}") long learnerId) {
        this.learning = learning;
        this.storage = storage;
        this.learnerId = learnerId;
    }

    @GetMapping("/api/demo/videos/{videoId}/hls/{file}")
    ResponseEntity<InputStreamResource> asset(@PathVariable long videoId, @PathVariable String file) {
        String type = HlsFiles.mediaType(file).orElseThrow(DemoHlsController::notFound);
        String prefix = learning.availableVideos(learnerId).stream()
                .map(entry -> entry.video())
                .filter(video -> video.id() == videoId && video.hlsPrefix() != null)
                .map(video -> video.hlsPrefix())
                .findFirst().orElseThrow(DemoHlsController::notFound);

        try {
            var body = storage.open(prefix + "/" + file);
            return ResponseEntity.ok().contentType(MediaType.valueOf(type))
                    .contentLength(body.response().contentLength())
                    .body(new InputStreamResource(body));
        } catch (S3Exception ex) {
            if (ex.statusCode() == 404) {
                throw notFound();
            }
            throw storageUnavailable(ex);
        } catch (SdkException ex) {
            throw storageUnavailable(ex);
        }
    }

    private static ResponseStatusException notFound() {
        return new ResponseStatusException(HttpStatus.NOT_FOUND, "HLS asset is unavailable");
    }

    private static ResponseStatusException storageUnavailable(SdkException ex) {
        return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "Video storage is unavailable", ex);
    }
}
