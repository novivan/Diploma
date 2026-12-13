import SwiftUI

struct LearningFeedView: View {
    @AppStorage("serverAddress") private var serverAddress = "http://127.0.0.1:8080"
    @State private var draftAddress = ""
    @State private var showsSettings = false
    @State private var selectedLesson: Lesson?
    @State private var lessons: [Lesson] = []
    @State private var error: String?
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if let error {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(error).font(.callout)
                            Button("Повторить") { Task { await load() } }
                                .disabled(isLoading)
                        }
                    }

                    if lessons.isEmpty && error == nil {
                        if isLoading {
                            ProgressView("Загружаем уроки")
                        } else {
                            Text("Пока нет доступных уроков.").foregroundStyle(.secondary)
                        }
                    }

                    ForEach(lessons) { lesson in
                        lessonCard(lesson)
                    }
                }
                .padding()
            }
            .navigationTitle("Учебная лента")
            .toolbar {
                Button {
                    draftAddress = serverAddress
                    showsSettings = true
                } label: {
                    Label("Адрес сервера", systemImage: "gearshape")
                }
                .disabled(isLoading)
            }
            .refreshable { await load() }
            .task { await load() }
            .sheet(isPresented: $showsSettings) { settings }
            .sheet(item: $selectedLesson, onDismiss: {
                Task { await load() }
            }) { lesson in
                if let api = try? FeedAPI(address: serverAddress), let url = api.mediaURL(for: lesson) {
                    LessonPlayerView(lesson: lesson, url: url, api: api)
                }
            }
        }
    }

    private func lessonCard(_ lesson: Lesson) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(lesson.courseTitle, systemImage: "books.vertical")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(lesson.title).font(.title2.bold())
            Text(lesson.description)
            Text("Длительность: \(lesson.durationSeconds) с")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if lesson.completed {
                Label("Пройдено", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            if lesson.mediaPath != nil {
                Button {
                    selectedLesson = lesson
                } label: {
                    Label(lesson.completed ? "Посмотреть снова" : "Смотреть", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isLoading)
            } else {
                Text("Видео пока недоступно").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityElement(children: .contain)
    }

    private var settings: some View {
        NavigationStack {
            Form {
                TextField("http://192.168.1.10:8080", text: $draftAddress)
#if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
#endif
                    .autocorrectionDisabled()
            }
            .navigationTitle("Адрес сервера")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { showsSettings = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        serverAddress = draftAddress.trimmingCharacters(in: .whitespacesAndNewlines)
                        lessons = []
                        showsSettings = false
                        Task { await load() }
                    }
                }
            }
        }
    }

    @MainActor
    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        error = nil
        defer { isLoading = false }

        do {
            let api = try FeedAPI(address: serverAddress)
            lessons = try await api.lessons()
        } catch {
            if !Task.isCancelled {
                self.error = error.localizedDescription
            }
        }
    }
}
