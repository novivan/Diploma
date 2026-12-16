import SwiftUI

struct LearningFeedView: View {
    @AppStorage("serverAddress") private var serverAddress = "http://127.0.0.1:8080"
    @State private var draftAddress = ""
    @State private var showsSettings = false
    @State private var lessons: [Lesson] = []
    @State private var selectedID: Lesson.ID?
    @State private var isMuted = true
    @State private var error: String?
    @State private var isLoading = true
    @State private var loadID = UUID()

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                Color.black
                if let api = try? FeedAPI(address: serverAddress), !lessons.isEmpty {
                    pager(api: api, insets: geometry.safeAreaInsets)
                } else {
                    emptyFeed
                }
                header
                    .padding(.top, geometry.safeAreaInsets.top + 6)
            }
            .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .task(id: serverAddress) { await load(reset: true) }
        .sheet(isPresented: $showsSettings) { settings }
    }

    private func pager(api: FeedAPI, insets: EdgeInsets) -> some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(lessons) { lesson in
                    LessonPlayerView(
                        lesson: lesson,
                        url: api.mediaURL(for: lesson),
                        api: api,
                        isActive: selectedID == lesson.id && !showsSettings,
                        hasNext: lessons.last?.id != lesson.id,
                        topInset: insets.top,
                        bottomInset: insets.bottom,
                        isMuted: $isMuted,
                        advance: { advance(from: lesson.id) },
                        onCompleted: { await load() }
                    )
                    .containerRelativeFrame([.horizontal, .vertical])
                    .accessibilityHidden(selectedID != lesson.id)
                    .id(lesson.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $selectedID)
        .scrollIndicators(.hidden)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "play.square.stack.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.black)
                .frame(width: 34, height: 34)
                .background(PlayerStyle.accent, in: RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            Text("Учебная лента")
                .font(.system(.headline, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                draftAddress = serverAddress
                showsSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.38), in: Circle())
                    .overlay { Circle().strokeBorder(.white.opacity(0.20)) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Настройки ленты")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22)
    }

    private var emptyFeed: some View {
        VStack(spacing: 14) {
            if isLoading {
                ProgressView("Загружаем уроки")
                    .tint(PlayerStyle.accent)
            } else {
                Image(systemName: error == nil ? "rectangle.stack" : "wifi.slash")
                    .font(.system(size: 35, weight: .light))
                    .foregroundStyle(PlayerStyle.accent)
                    .accessibilityHidden(true)
                Text(error ?? "Пока нет доступных уроков")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Button("Обновить ленту") { Task { await load() } }
                    .buttonStyle(.borderedProminent)
                    .tint(PlayerStyle.accent)
                    .foregroundStyle(.black)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RadialGradient(colors: [Color(red: 0.08, green: 0.22, blue: 0.20), .black],
                           center: .center, startRadius: 25, endRadius: 390)
        }
    }

    private var settings: some View {
        NavigationStack {
            Form {
                Section("Подключение") {
                    TextField("http://192.168.1.10:8080", text: $draftAddress)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Адрес сервера")
                }
                Section {
                    Button("Обновить ленту", systemImage: "arrow.clockwise") {
                        showsSettings = false
                        Task { await load() }
                    }
                }
            }
            .navigationTitle("Настройки ленты")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { showsSettings = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        serverAddress = draftAddress.trimmingCharacters(in: .whitespacesAndNewlines)
                        showsSettings = false
                    }
                }
            }
            .tint(PlayerStyle.accent)
        }
        .presentationDetents([.medium, .large])
    }

    private func advance(from id: Lesson.ID) {
        guard let index = lessons.firstIndex(where: { $0.id == id }), index + 1 < lessons.count else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            selectedID = lessons[index + 1].id
        }
    }

    private func load(reset: Bool = false) async {
        if reset {
            selectedID = nil
            lessons = []
        }
        let requestID = UUID()
        loadID = requestID
        let address = serverAddress
        isLoading = lessons.isEmpty
        error = nil
        defer {
            if requestID == loadID {
                isLoading = false
            }
        }

        do {
            let api = try FeedAPI(address: address)
            let fresh = try await api.lessons()
            guard requestID == loadID, address == serverAddress, !Task.isCancelled else { return }
            let byID = Dictionary(uniqueKeysWithValues: fresh.map { ($0.id, $0) })
            let displayed = lessons.compactMap { byID[$0.id] }
            let displayedIDs = Set(displayed.map(\.id))
            let upcoming = fresh.filter { !displayedIDs.contains($0.id) }
            lessons = displayed + roundRobin(upcoming)
            if selectedID == nil || !lessons.contains(where: { $0.id == selectedID }) {
                selectedID = lessons.first?.id
            }
        } catch {
            guard requestID == loadID, address == serverAddress, !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }

    private func roundRobin(_ lessons: [Lesson]) -> [Lesson] {
        // The API already filters locked lessons. Interleave courses without reordering within a course.
        let courseOrder = lessons.map(\.courseTitle).reduce(into: [String]()) { order, course in
            if !order.contains(course) { order.append(course) }
        }
        let courses = Dictionary(grouping: lessons, by: \.courseTitle)
        let groups = courseOrder.compactMap { courses[$0] }
        let longestCourse = groups.map(\.count).max() ?? 0
        return (0..<longestCourse).flatMap { index in
            groups.compactMap { $0.indices.contains(index) ? $0[index] : nil }
        }
    }
}
