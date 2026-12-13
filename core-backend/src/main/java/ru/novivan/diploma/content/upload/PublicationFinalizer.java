package ru.novivan.diploma.content.upload;

import org.springframework.context.annotation.Profile;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

@Component
@Profile("demo")
class PublicationFinalizer {
    private final MediaJobs jobs;
    private final VideoUploadRepository uploads;

    PublicationFinalizer(MediaJobs jobs, VideoUploadRepository uploads) {
        this.jobs = jobs;
        this.uploads = uploads;
    }

    @Scheduled(fixedDelay = 1000)
    @Transactional
    public void publishReadyVideo() {
        jobs.lockReady().ifPresent(job -> {
            uploads.publish(job.uploadId(), job.prefix(), job.durationSeconds())
                    .or(() -> uploads.publishedVideoId(job.uploadId())).orElseThrow();
            jobs.markPublished(job.uploadId());
        });
    }
}
