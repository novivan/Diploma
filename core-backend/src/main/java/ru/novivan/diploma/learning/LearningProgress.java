package ru.novivan.diploma.learning;

import ru.novivan.diploma.content.CatalogVideo;

public record LearningProgress(CatalogVideo video, int watchedSeconds) {
    public boolean completed() {
        return watchedSeconds * 10 >= video.durationSeconds() * 9;
    }
}
