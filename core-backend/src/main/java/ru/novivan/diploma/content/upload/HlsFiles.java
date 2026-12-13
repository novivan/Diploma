package ru.novivan.diploma.content.upload;

import java.util.Optional;

final class HlsFiles {
    static final String PLAYLIST = "index.m3u8";

    private HlsFiles() {
    }

    static Optional<String> mediaType(String name) {
        if (PLAYLIST.equals(name)) {
            return Optional.of("application/vnd.apple.mpegurl");
        }
        if (name.equals("init.mp4")) {
            return Optional.of("video/mp4");
        }
        if (name.matches("segment-[0-9]{3}\\.m4s")) {
            return Optional.of("video/iso.segment");
        }
        return Optional.empty();
    }
}
