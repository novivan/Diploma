import AVKit
import SwiftUI

struct LessonPlayerView: View {
    let lesson: Lesson
    let url: URL?
    let api: FeedAPI
    let isActive: Bool
    let hasNext: Bool
    let topInset: CGFloat
    let bottomInset: CGFloat
    @Binding var isMuted: Bool
    let advance: () -> Void
    let onCompleted: () async -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var player: AVPlayer?
    @State private var timeObserver: Any?
    @State private var coverage: WatchCoverage?
    @State private var watchedSeconds = 0
    @State private var position: Double = 0
    @State private var mediaDuration: Double = 0
    @State private var isPaused = false
    @State private var isBuffering = true
    @State private var saved = false
    @State private var isSaving = false
    @State private var saveError = false
    @State private var playbackError = false

    private var shouldPlay: Bool { isActive && scenePhase == .active }
    private var requiredSeconds: Int { (lesson.durationSeconds * 9 + 9) / 10 }
    private var completed: Bool { lesson.completed || saved }
    private var progress: Double {
        guard mediaDuration > 0 else { return 0 }
        return min(max(position / mediaDuration, 0), 1)
    }

    var body: some View {
        VStack(spacing: 0) {
            if verticalSizeClass == .compact {
                HStack(spacing: 0) {
                    video
                    footer
                        .frame(idealWidth: 280, maxWidth: 330)
                }
                .padding(.top, topInset + 54)
                .padding(.bottom, bottomInset)
            } else {
                video
                    .padding(.top, topInset + 54)
                footer
                    .padding(.bottom, bottomInset + 10)
            }
        }
        .background {
            LinearGradient(colors: [.black, PlayerStyle.background, .black],
                           startPoint: .top, endPoint: .bottom)
        }
        .foregroundStyle(.white)
        .onChange(of: shouldPlay, initial: true) { _, active in
            if active { start() } else { stop() }
        }
        .onDisappear(perform: stop)
        .onChange(of: isMuted) { _, muted in player?.isMuted = muted }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.timeJumpedNotification)
            .receive(on: DispatchQueue.main)) { notification in
                if isCurrentItem(notification) { coverage?.interrupt() }
            }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)
            .receive(on: DispatchQueue.main)) { notification in
                if isCurrentItem(notification), let player, shouldPlay {
                    coverage?.interrupt()
                    player.seek(to: .zero)
                    if !isPaused { player.play() }
                }
            }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification)
            .receive(on: DispatchQueue.main)) { notification in
                if isCurrentItem(notification) { playbackError = true }
            }
    }

    private var footer: some View {
        VStack(spacing: 14) {
            HStack(alignment: .bottom, spacing: 18) {
                lessonDetails
                    .frame(maxWidth: .infinity, alignment: .leading)
                controls
            }
            timeline
        }
        .padding(.horizontal, 22)
        .padding(.top, 14)
        .frame(maxWidth: 560)
    }

    private var video: some View {
        ZStack {
            Color.clear
            if let player, let item = player.currentItem {
                VideoSurface(player: player)
                    .accessibilityHidden(true)
                    .onReceive(item.publisher(for: \.status).receive(on: DispatchQueue.main)) { status in
                        if status == .failed { playbackError = true }
                    }
                    .onReceive(player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main)) { status in
                        isBuffering = status == .waitingToPlayAtSpecifiedRate
                            || (status == .paused && !isPaused && position == 0)
                        if status != .playing { coverage?.interrupt() }
                    }
            }
            if isActive && url != nil && !playbackError {
                Button(action: togglePlayback) {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPaused ? "Воспроизвести" : "Пауза")
                .disabled(player == nil)
            }
            playbackOverlay
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    @ViewBuilder
    private var playbackOverlay: some View {
        if url == nil || playbackError {
            VStack(spacing: 12) {
                Image(systemName: "film.slash")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(PlayerStyle.accent)
                    .accessibilityHidden(true)
                Text("Видео недоступно").font(.headline)
                if url != nil {
                    Button("Повторить") {
                        stop()
                        start()
                    }
                    .buttonStyle(.bordered)
                    .tint(PlayerStyle.accent)
                }
            }
            .padding(22)
            .background(.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 22))
        } else if isPaused {
            Image(systemName: "play.fill")
                .font(.system(size: 32, weight: .semibold))
                .frame(width: 76, height: 76)
                .background(.black.opacity(0.50), in: Circle())
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else if isActive && isBuffering {
            ProgressView()
                .tint(PlayerStyle.accent)
                .frame(width: 48, height: 48)
                .background(.black.opacity(0.42), in: Circle())
                .allowsHitTesting(false)
                .accessibilityLabel("Загрузка видео")
        }
    }

    private var lessonDetails: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(lesson.courseTitle, systemImage: "books.vertical.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PlayerStyle.accent)
                .lineLimit(1)
            Text(lesson.title)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
            if !lesson.description.isEmpty {
                Text(lesson.description)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(2)
            }
            watchStatus
                .padding(.top, 6)
        }
    }

    @ViewBuilder
    private var watchStatus: some View {
        if saveError {
            Button {
                Task { await saveProgress() }
            } label: {
                Label("Сохранить просмотр", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.plain)
            .foregroundStyle(PlayerStyle.accent)
        } else if completed {
            Label("Урок пройден", systemImage: "checkmark.circle.fill")
                .foregroundStyle(PlayerStyle.accent)
        } else if isSaving {
            ProgressView("Сохраняем просмотр")
                .tint(PlayerStyle.accent)
        } else {
            Label("Просмотрено \(max(lesson.watchedSeconds, watchedSeconds)) из \(requiredSeconds) с",
                  systemImage: "clock")
                .foregroundStyle(.white.opacity(0.80))
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            if url != nil {
                iconButton(isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                           label: isMuted ? "Включить звук" : "Выключить звук") {
                    isMuted.toggle()
                }
            }
            if hasNext {
                iconButton("arrow.down", label: "Следующий урок", highlighted: true, action: advance)
            }
        }
    }

    private func iconButton(_ symbol: String, label: String, highlighted: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(highlighted ? Color.black : Color.white)
                .frame(width: 48, height: 48)
                .background(highlighted ? PlayerStyle.accent : .black.opacity(0.46), in: Circle())
                .overlay { Circle().strokeBorder(.white.opacity(highlighted ? 0 : 0.22)) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var timeline: some View {
        let duration = timestamp(mediaDuration > 0 ? mediaDuration : Double(lesson.durationSeconds))
        return VStack(spacing: 7) {
            ProgressView(value: progress)
                .tint(PlayerStyle.accent)
                .accessibilityHidden(true)
            HStack {
                Text(timestamp(position))
                Spacer()
                Text(duration)
            }
            .font(.caption2.weight(.medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.76))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Время воспроизведения")
            .accessibilityValue("\(timestamp(position)) из \(duration)")
        }
    }

    private func timestamp(_ seconds: Double) -> String {
        let seconds = Int(max(0, seconds))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func togglePlayback() {
        guard let player else { return }
        isPaused.toggle()
        if isPaused {
            player.pause()
            coverage?.interrupt()
        } else {
            player.play()
        }
    }

    private func start() {
        guard shouldPlay, player == nil, let url else { return }
        let player = AVPlayer(url: url)
        player.isMuted = isMuted
        self.player = player
        playbackError = false
        isBuffering = true
        isPaused = false
        if coverage == nil {
            coverage = WatchCoverage(duration: Double(lesson.durationSeconds))
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
                                                     queue: .main) { [weak player] time in
            MainActor.assumeIsolated {
                guard let player, player === self.player else { return }
                let duration = player.currentItem?.duration.seconds ?? 0
                if duration.isFinite && duration > 0 { mediaDuration = duration }
                if time.seconds.isFinite { position = time.seconds }
                record(position: time.seconds, rate: Double(player.rate))
            }
        }
        if position > 0 {
            player.seek(to: CMTime(seconds: position, preferredTimescale: 600),
                        toleranceBefore: .zero, toleranceAfter: .zero)
        }
        player.play()
    }

    private func stop() {
        guard let player else { return }
        player.pause()
        coverage?.interrupt()
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        self.player = nil
    }

    private func isCurrentItem(_ notification: Notification) -> Bool {
        guard let item = notification.object as? AVPlayerItem else { return false }
        return item === player?.currentItem
    }

    private func record(position: Double, rate: Double) {
        guard shouldPlay, !completed else { return }
        coverage?.sample(position: position, time: ProcessInfo.processInfo.systemUptime, rate: rate)
        watchedSeconds = coverage?.watchedSeconds ?? 0
        if watchedSeconds >= requiredSeconds && !saveError && !isSaving {
            Task { await saveProgress() }
        }
    }

    private func saveProgress() async {
        guard !isSaving && !completed else { return }
        isSaving = true
        saveError = false
        defer { isSaving = false }
        do {
            let updated = try await api.saveWatchProgress(for: lesson, watchedSeconds: watchedSeconds)
            saved = updated.completed
            if saved { await onCompleted() }
        } catch {
            saveError = true
        }
    }
}

enum PlayerStyle {
    static let accent = Color(red: 0.65, green: 0.98, blue: 0.79)
    static let background = Color(red: 0.06, green: 0.09, blue: 0.10)
}

private struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerView {
        PlayerLayerView()
    }

    func updateUIView(_ view: PlayerLayerView, context: Context) {
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
    }

    static func dismantleUIView(_ view: PlayerLayerView, coordinator: ()) {
        view.playerLayer.player = nil
    }
}

private final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
