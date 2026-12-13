import AVKit
import SwiftUI

struct LessonPlayerView: View {
    let lesson: Lesson
    let url: URL
    let api: FeedAPI

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var player: AVPlayer?
    @State private var timeObserver: Any?
    @State private var coverage: WatchCoverage?
    @State private var watchedSeconds = 0
    @State private var saved = false
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var playbackError: String?

    private var requiredSeconds: Int { (lesson.durationSeconds * 9 + 9) / 10 }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                if let player, let item = player.currentItem {
                    VideoPlayer(player: player)
                        .background(.black)
                        .onReceive(item.publisher(for: \.status).receive(on: DispatchQueue.main)) { status in
                            if status == .failed {
                                playbackError = "Не удалось открыть видео. Проверь подключение и открой урок заново."
                            }
                        }
                }
                if let playbackError {
                    Text(playbackError).foregroundStyle(.secondary)
                }
                if lesson.completed || saved {
                    Label("Пройдено", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    ProgressView(value: Double(min(watchedSeconds, requiredSeconds)), total: Double(requiredSeconds)) {
                        Text("Просмотрено \(watchedSeconds) из \(requiredSeconds) нужных секунд")
                    }
                    if isSaving {
                        ProgressView("Сохраняем прогресс")
                    }
                    if let saveError {
                        Text(saveError).font(.callout)
                        Button("Повторить отправку") { Task { await saveProgress() } }
                    }
                }
            }
            .padding()
            .navigationTitle(lesson.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("К ленте") { dismiss() }.disabled(isSaving)
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
        .onAppear(perform: start)
        .onDisappear(perform: stop)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                player?.pause()
                coverage?.interrupt()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.timeJumpedNotification)
            .receive(on: DispatchQueue.main)) { notification in
                if let item = notification.object as? AVPlayerItem, item === player?.currentItem {
                    coverage?.interrupt()
                }
            }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification)
            .receive(on: DispatchQueue.main)) { notification in
                if let item = notification.object as? AVPlayerItem, item === player?.currentItem {
                    playbackError = "Не удалось воспроизвести видео. Открой урок заново."
                }
            }
    }

    private func start() {
        guard player == nil else { return }
        let player = AVPlayer(url: url)
        self.player = player
        coverage = WatchCoverage(duration: Double(lesson.durationSeconds))
        if !lesson.completed {
            timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
                                                         queue: .main) { [weak player] time in
                MainActor.assumeIsolated {
                    guard let player else { return }
                    record(position: time.seconds, rate: Double(player.rate))
                }
            }
        }
        player.play()
    }

    private func stop() {
        player?.pause()
        if let timeObserver {
            player?.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        player = nil
        coverage = nil
    }

    private func record(position: Double, rate: Double) {
        guard scenePhase == .active, !saved, coverage != nil else { return }
        coverage?.sample(position: position, time: ProcessInfo.processInfo.systemUptime, rate: rate)
        watchedSeconds = coverage?.watchedSeconds ?? 0
        if watchedSeconds >= requiredSeconds && !isSaving && saveError == nil {
            isSaving = true
            Task { await sendProgress() }
        }
    }

    private func saveProgress() async {
        guard !isSaving else { return }
        isSaving = true
        await sendProgress()
    }

    private func sendProgress() async {
        saveError = nil
        defer { isSaving = false }
        do {
            let updated = try await api.saveWatchProgress(for: lesson, watchedSeconds: watchedSeconds)
            saved = updated.completed
        } catch {
            saveError = "Не удалось сохранить просмотр. \(error.localizedDescription)"
        }
    }
}
