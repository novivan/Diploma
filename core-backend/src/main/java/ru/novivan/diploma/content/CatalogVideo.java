package ru.novivan.diploma.content;

import java.util.Set;

public record CatalogVideo(
        long id,
        long courseId,
        String courseTitle,
        int sectionPosition,
        String title,
        String description,
        int durationSeconds,
        Set<Long> prerequisiteIds
) {
}
