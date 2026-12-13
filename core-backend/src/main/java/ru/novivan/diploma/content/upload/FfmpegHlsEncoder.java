package ru.novivan.diploma.content.upload;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.concurrent.TimeUnit;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;
import org.springframework.web.server.ResponseStatusException;

@Component
@Profile("demo")
class FfmpegHlsEncoder {
    private static final Logger log = LoggerFactory.getLogger(FfmpegHlsEncoder.class);
    private final String ffmpeg;
    private final String ffprobe;

    FfmpegHlsEncoder(@Value("${diploma.media.ffmpeg}") String ffmpeg,
                     @Value("${diploma.media.ffprobe}") String ffprobe) {
        this.ffmpeg = ffmpeg;
        this.ffprobe = ffprobe;
    }

    int encode(Path work) throws IOException, InterruptedException {
        Path probe = work.resolve("probe.txt");
        run(work, probe, 20, List.of(ffprobe, "-v", "error", "-protocol_whitelist", "file",
                "-f", "mov", "-show_entries", "format=duration",
                "-of", "default=noprint_wrappers=1:nokey=1", "source.mov"));
        double inputDuration;
        try {
            inputDuration = Double.parseDouble(Files.readString(probe).strip());
        } catch (NumberFormatException ex) {
            throw invalidVideo();
        }
        if (!Double.isFinite(inputDuration) || inputDuration < 1 || inputDuration > 120) {
            throw invalidVideo();
        }

        Files.createDirectory(work.resolve("hls"));
        run(work, work.resolve("ffmpeg.log"), 240, List.of(ffmpeg, "-nostdin", "-hide_banner", "-loglevel", "error",
                "-protocol_whitelist", "file", "-f", "mov", "-i", "source.mov",
                "-map", "0:V:0", "-map", "0:a:0?", "-t", "120",
                "-vf", "scale=w='min(iw,720)':h='min(ih,1280)':force_original_aspect_ratio=decrease:force_divisible_by=2,fps=30,setsar=1",
                "-c:v", "libx264", "-preset", "fast", "-crf", "23", "-maxrate", "2500k", "-bufsize", "5000k",
                "-pix_fmt", "yuv420p", "-profile:v", "high", "-level:v", "4.1",
                "-g", "120", "-sc_threshold", "0",
                "-c:a", "aac", "-b:a", "96k", "-ar", "48000", "-ac", "2",
                "-f", "hls", "-hls_time", "4", "-hls_playlist_type", "vod",
                "-hls_segment_type", "fmp4", "-hls_flags", "independent_segments",
                "-hls_fmp4_init_filename", "init.mp4",
                "-hls_segment_filename", "hls/segment-%03d.m4s", "hls/" + HlsFiles.PLAYLIST));

        var playlist = Files.readAllLines(work.resolve("hls").resolve(HlsFiles.PLAYLIST));
        double duration = playlist.stream()
                .filter(line -> line.startsWith("#EXTINF:"))
                .mapToDouble(line -> Double.parseDouble(line.substring(8, line.indexOf(','))))
                .sum();
        if (duration < 1 || !playlist.contains("#EXT-X-ENDLIST")) {
            throw invalidVideo();
        }
        return Math.min(120, (int) Math.floor(duration + 0.000001));
    }

    private void run(Path work, Path output, int timeout, List<String> command)
            throws InterruptedException, IOException {
        Process process;
        try {
            process = new ProcessBuilder(command).directory(work.toFile())
                    .redirectErrorStream(true).redirectOutput(output.toFile()).start();
        } catch (IOException ex) {
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,
                    "Install FFmpeg and ffprobe or configure their paths", ex);
        }
        try {
            if (!process.waitFor(timeout, TimeUnit.SECONDS)) {
                throw new ResponseStatusException(HttpStatus.GATEWAY_TIMEOUT, "Video processing timed out");
            }
            if (process.exitValue() != 0) {
                log.warn("{} exited with status {}", command.getFirst(), process.exitValue());
                throw invalidVideo();
            }
        } finally {
            if (process.isAlive()) {
                process.destroyForcibly();
            }
        }
    }

    private static ResponseStatusException invalidVideo() {
        return new ResponseStatusException(HttpStatus.UNPROCESSABLE_ENTITY,
                "Expected a readable MOV or MP4 with video and duration from 1 to 120 seconds");
    }
}
