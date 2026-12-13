package ru.novivan.diploma.content.upload;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;
import software.amazon.awssdk.core.exception.SdkException;
import software.amazon.awssdk.services.s3.model.S3Exception;

@RestController
@Profile("demo")
@RequestMapping("/api/demo/uploads")
class DemoVideoUploadController {
    private final SourceVideoStorage storage;
    private final VideoUploadRepository uploads;
    private final MediaJobs jobs;

    DemoVideoUploadController(SourceVideoStorage storage, VideoUploadRepository uploads, MediaJobs jobs) {
        this.storage = storage;
        this.uploads = uploads;
        this.jobs = jobs;
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    UploadForm create(@Valid @RequestBody CreateUpload request) {
        UUID id = UUID.randomUUID();
        String key = "raw/" + id + ".mp4";
        SourceVideoStorage.UploadLink link;
        try {
            link = storage.prepareUpload(key, request.sizeBytes());
        } catch (SdkException ex) {
            throw storageUnavailable(ex);
        }
        uploads.create(id, key, request.title().strip(), request.sizeBytes());
        return new UploadForm(id, link.url(), link.expiresAt(), link.headers());
    }

    @PostMapping("/{id}/complete")
    CompletedUpload complete(@PathVariable UUID id) {
        var upload = uploads.find(id)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Unknown upload"));
        if (upload.status() == VideoUploadRepository.Status.AWAITING_UPLOAD) {
            verifyUploadedObject(upload);
            uploads.markUploaded(id);
        }
        return new CompletedUpload(id, VideoUploadRepository.Status.UPLOADED, upload.key(), upload.sizeBytes());
    }

    @PostMapping("/{id}/publish")
    ResponseEntity<PublicationStatus> publish(@PathVariable UUID id) {
        var upload = requireUpload(id);
        if (upload.status() != VideoUploadRepository.Status.UPLOADED) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Confirm the upload before publishing");
        }
        var status = publicationStatus(id, upload.status());
        if (!status.isFinalDecision()) {
            jobs.enqueue(id, upload.key());
            status = publicationStatus(id, upload.status());
        }
        return ResponseEntity.status(status.isFinalDecision() ? HttpStatus.OK : HttpStatus.ACCEPTED).body(status);
    }

    @GetMapping("/{id}/publish")
    PublicationStatus status(@PathVariable UUID id) {
        return publicationStatus(id, requireUpload(id).status());
    }

    private VideoUploadRepository.Upload requireUpload(UUID id) {
        return uploads.find(id)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Unknown upload"));
    }

    private PublicationStatus publicationStatus(UUID id, VideoUploadRepository.Status uploadStatus) {
        // Read the job first so a concurrent commit cannot make PUBLISHED visible without its video ID.
        var job = jobs.status(id).orElse(null);
        Long videoId = uploads.publishedVideoId(id).orElse(null);
        if (videoId != null) {
            return new PublicationStatus(id, "PUBLISHED", videoId,
                    "/api/demo/videos/" + videoId + "/hls/index.m3u8", null);
        }
        return new PublicationStatus(id, job == null ? uploadStatus.name() : job.status(),
                null, null, job == null ? null : job.error());
    }

    private void verifyUploadedObject(VideoUploadRepository.Upload upload) {
        try {
            var object = storage.head(upload.key());
            if (object.contentLength() != upload.sizeBytes()
                    || !SourceVideoStorage.CONTENT_TYPE.equals(object.contentType())) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "Object does not match the upload");
            }
        } catch (S3Exception ex) {
            if (ex.statusCode() == 404) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "The video has not been uploaded yet");
            }
            throw storageUnavailable(ex);
        } catch (SdkException ex) {
            throw storageUnavailable(ex);
        }
    }

    private ResponseStatusException storageUnavailable(SdkException ex) {
        return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "Video storage is unavailable", ex);
    }

    record CreateUpload(
            @NotBlank @Size(max = 200) String title,
            @NotNull @Positive @Max(100L * 1024 * 1024) Long sizeBytes
    ) {
    }

    record UploadForm(UUID id, String uploadUrl, Instant expiresAt, Map<String, List<String>> headers) {
    }

    record CompletedUpload(UUID id, VideoUploadRepository.Status status, String objectKey, long sizeBytes) {
    }

    record PublicationStatus(UUID id, String status, Long videoId, String mediaPath, String error) {
        boolean isFinalDecision() {
            return videoId != null || "REJECTED".equals(status);
        }
    }
}
