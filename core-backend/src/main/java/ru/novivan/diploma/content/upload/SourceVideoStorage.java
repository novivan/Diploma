package ru.novivan.diploma.content.upload;

import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import org.springframework.context.annotation.Profile;
import org.springframework.stereotype.Component;
import software.amazon.awssdk.core.ResponseInputStream;
import software.amazon.awssdk.core.sync.RequestBody;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.model.HeadObjectResponse;
import software.amazon.awssdk.services.s3.model.GetObjectResponse;
import software.amazon.awssdk.services.s3.model.PutObjectRequest;
import software.amazon.awssdk.services.s3.model.S3Exception;
import software.amazon.awssdk.services.s3.presigner.S3Presigner;

@Component
@Profile("demo")
class SourceVideoStorage {
    static final String CONTENT_TYPE = "video/mp4";

    private final S3Client s3;
    private final S3Presigner presigner;
    private final String bucket;

    SourceVideoStorage(S3Client s3, S3Presigner presigner, UploadStorageConfiguration.Settings settings) {
        this.s3 = s3;
        this.presigner = presigner;
        this.bucket = settings.bucket();
    }

    UploadLink prepareUpload(String key, long sizeBytes) {
        ensureBucket();
        var put = PutObjectRequest.builder()
                .bucket(bucket)
                .key(key)
                .contentType(CONTENT_TYPE)
                .contentLength(sizeBytes)
                .ifNoneMatch("*")
                .build();
        var signed = presigner.presignPutObject(request -> request
                .signatureDuration(Duration.ofMinutes(10))
                .putObjectRequest(put));
        return new UploadLink(signed.url().toExternalForm(), signed.expiration(), signed.signedHeaders());
    }

    HeadObjectResponse head(String key) {
        return s3.headObject(request -> request.bucket(bucket).key(key));
    }

    void download(String key, Path destination) {
        s3.getObject(request -> request.bucket(bucket).key(key), destination);
    }

    void put(String key, String contentType, Path file) {
        s3.putObject(request -> request.bucket(bucket).key(key).contentType(contentType),
                RequestBody.fromFile(file));
    }

    ResponseInputStream<GetObjectResponse> open(String key) {
        return s3.getObject(request -> request.bucket(bucket).key(key));
    }

    private void ensureBucket() {
        try {
            s3.headBucket(request -> request.bucket(bucket));
        } catch (S3Exception missing) {
            if (missing.statusCode() != 404) {
                throw missing;
            }
            try {
                s3.createBucket(request -> request.bucket(bucket));
            } catch (S3Exception concurrentCreation) {
                if (concurrentCreation.statusCode() != 409) {
                    throw concurrentCreation;
                }
                s3.headBucket(request -> request.bucket(bucket));
            }
        }
    }

    record UploadLink(String url, Instant expiresAt, Map<String, List<String>> headers) {
    }
}
