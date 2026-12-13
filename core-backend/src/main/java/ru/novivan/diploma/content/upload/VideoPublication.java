package ru.novivan.diploma.content.upload;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.UUID;
import java.util.concurrent.Semaphore;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.util.FileSystemUtils;
import org.springframework.web.server.ResponseStatusException;
import software.amazon.awssdk.core.exception.SdkException;
import software.amazon.awssdk.services.s3.model.S3Exception;

@Service
@Profile("demo")
class VideoPublication {
    private final Semaphore encoderSlot = new Semaphore(1);
    private final VideoUploadRepository uploads;
    private final SourceVideoStorage storage;
    private final FfmpegHlsEncoder encoder;

    VideoPublication(VideoUploadRepository uploads, SourceVideoStorage storage, FfmpegHlsEncoder encoder) {
        this.uploads = uploads;
        this.storage = storage;
        this.encoder = encoder;
    }

    long publish(UUID uploadId) {
        if (!encoderSlot.tryAcquire()) {
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "Encoder is busy; retry shortly");
        }
        Path work = null;
        try {
            var upload = uploads.find(uploadId)
                    .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Unknown upload"));
            if (upload.status() != VideoUploadRepository.Status.UPLOADED) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "Confirm the upload before publishing");
            }
            var previous = uploads.publishedVideoId(uploadId);
            if (previous.isPresent()) {
                return previous.get();
            }

            work = Files.createTempDirectory("diploma-hls-");
            storage.download(upload.key(), work.resolve("source.mov"));
            int duration = encoder.encode(work);
            String prefix = "hls/" + uploadId + "/" + UUID.randomUUID();
            uploadHls(work.resolve("hls"), prefix);
            return uploads.publish(uploadId, prefix, duration)
                    .or(() -> uploads.publishedVideoId(uploadId)).orElseThrow();
        } catch (S3Exception ex) {
            if (ex.statusCode() == 404) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "Source video is missing from storage", ex);
            }
            throw storageUnavailable(ex);
        } catch (SdkException | IOException ex) {
            throw storageUnavailable(ex);
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "Video processing was interrupted", ex);
        } finally {
            if (work != null) {
                FileSystemUtils.deleteRecursively(work.toFile());
            }
            encoderSlot.release();
        }
    }

    private void uploadHls(Path output, String prefix) throws IOException {
        try (var files = Files.list(output)) {
            for (Path file : files.toList()) {
                String name = file.getFileName().toString();
                String type = HlsFiles.mediaType(name).orElseThrow();
                storage.put(prefix + "/" + name, type, file);
            }
        }
    }

    private static ResponseStatusException storageUnavailable(Exception ex) {
        return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "Could not read or store video files", ex);
    }
}
