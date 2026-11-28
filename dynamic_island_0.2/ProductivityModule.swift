import Combine
import EventKit
import SwiftUI

// MARK: - Focus & Timer Modes
enum FocusMode: String, CaseIterable, Identifiable {
    case pomodoro = "Pomodoro"
    case study = "Study"
    case focus = "Focus"
    case timer = "Timer"
    case stopwatch = "Stopwatch"

    var id: String { rawValue }

    var defaultSeconds: Int {
        switch self {
        case .pomodoro: return 25 * 60
        case .study: return 50 * 60
        case .focus: return 45 * 60
        case .timer: return 10 * 60
        case .stopwatch: return 0
        }
    }

    var icon: String {
        switch self {
        case .pomodoro: return "flame.fill"
        case .study: return "book.fill"
        case .focus: return "brain.head.profile"
        case .timer: return "timer"
        case .stopwatch: return "stopwatch.fill"
        }
    }

    var color: Color {
        switch self {
        case .pomodoro: return .red
        case .study: return .cyan
        case .focus: return .purple
        case .timer: return .orange
        case .stopwatch: return .green
        }
    }
}

// MARK: - Focus Side-Bar Sub-Tabs
enum FocusSubTab: String, CaseIterable, Identifiable {
    case timer = "Time"
    case tasks = "Tasks"
    case notes = "Notes"
    case schedule = "Schedule"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .timer: return "timer"
        case .tasks: return "checkmark.circle.fill"
        case .notes: return "note.text"
        case .schedule: return "calendar"
        }
    }
}

// MARK: - Vertical Liquid Glass Side Bar
struct FocusSideGlassBar: View {
    @Binding var selectedTab: FocusSubTab
    var accentColor: Color
    var onInteract: () -> Void = {}

    @Namespace private var sidePillNamespace
    @State private var hoveredTab: FocusSubTab? = nil

    var body: some View {
        VStack(spacing: 2) {
            ForEach(FocusSubTab.allCases) { tab in
                let isSelected = (selectedTab == tab)
                let isHovered = (hoveredTab == tab)

                Button {
                    onInteract()
                    withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.76)) {
                        selectedTab = tab
                    }
                } label: {
                    ZStack {
                        if isSelected {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [accentColor.opacity(0.45), accentColor.opacity(0.18)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .overlay(
                                    Circle()
                                        .stroke(
                                            LinearGradient(
                                                colors: [Color.white.opacity(0.65), accentColor.opacity(0.55)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            ),
                                            lineWidth: 1
                                        )
                                )
                                .shadow(color: accentColor.opacity(0.4), radius: 4, y: 1)
                                .matchedGeometryEffect(id: "activeFocusSideBubble", in: sidePillNamespace)
                        } else if isHovered {
                            Circle()
                                .fill(Color.white.opacity(0.10))
                        }

                        Image(systemName: tab.icon)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(isSelected ? .white : (isHovered ? .white.opacity(0.9) : Color.white.opacity(0.62)))
                    }
                    .frame(width: 21, height: 21)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.14)) {
                        hoveredTab = hovering ? tab : (hoveredTab == tab ? nil : hoveredTab)
                    }
                }
                .help(tab.rawValue)
            }
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 3)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(Color.black.opacity(0.42)))
                .overlay(
                    Capsule()
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.32), accentColor.opacity(0.25), Color.white.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
        )
    }
}

// MARK: - Task Model
struct TodoItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var isCompleted: Bool = false
}

// MARK: - Productivity Manager (Timers, Tasks, Notes, Exam Countdown, EventKit)
@MainActor
final class ProductivityManager: ObservableObject {
    @Published var mode: FocusMode = .pomodoro
    @Published var isRunning: Bool = false
    @Published var seconds: Int = 25 * 60

    @Published var tasks: [TodoItem] = [] {
        didSet { saveTasks() }
    }
    @Published var quickNote: String = "" {
        didSet { UserDefaults.standard.set(quickNote, forKey: "niru_quickNote") }
    }

    @Published var examName: String = "Semester Exam" {
        didSet { UserDefaults.standard.set(examName, forKey: "niru_examName") }
    }
    @Published var examDate: Date = Calendar.current.date(byAdding: .day, value: 14, to: Date()) ?? Date() {
        didSet { UserDefaults.standard.set(examDate.timeIntervalSince1970, forKey: "niru_examDate") }
    }

    @Published var upcomingEvents: [EKEvent] = []
    @Published var reminders: [EKReminder] = []
    @Published var calendarAuthorized: Bool = false
    @Published var remindersAuthorized: Bool = false

    var onTimerFinished: ((NotchAlert) -> Void)?

    private var timer: Timer?
    private let eventStore = EKEventStore()

    var formattedTime: String {
        let mins = seconds / 60
        let secs = seconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    var completedTasksCount: Int {
        tasks.filter { $0.isCompleted }.count
    }

    var taskProgress: Double {
        guard !tasks.isEmpty else { return 0 }
        return Double(completedTasksCount) / Double(tasks.count)
    }

    var daysUntilExam: Int {
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.startOfDay(for: examDate)
        return max(0, Calendar.current.dateComponents([.day], from: start, to: end).day ?? 0)
    }

    init() {
        loadSavedData()
    }

    deinit {
        timer?.invalidate()
    }

    // MARK: Timer Controls
    func selectMode(_ newMode: FocusMode) {
        stopTimer()
        mode = newMode
        seconds = newMode.defaultSeconds
    }

    func toggleTimer() {
        isRunning ? pauseTimer() : startTimer()
    }

    func startTimer() {
        isRunning = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }

    func pauseTimer() {
        isRunning = false
        timer?.invalidate()
        timer = nil
    }

    func stopTimer() {
        pauseTimer()
        seconds = mode.defaultSeconds
    }

    func adjustMinutes(_ delta: Int) {
        guard mode != .stopwatch else { return }
        seconds = max(60, seconds + (delta * 60))
    }

    private func tick() {
        if mode == .stopwatch {
            seconds += 1
        } else {
            if seconds > 0 {
                seconds -= 1
            } else {
                pauseTimer()
                NSSound(named: "Glass")?.play()
                onTimerFinished?(
                    NotchAlert(
                        leftIcon: mode.icon,
                        leftColor: mode.color,
                        rightIcon: "checkmark.circle.fill",
                        rightColor: .green,
                        title: "\(mode.rawValue) Complete!",
                        subtitle: "Time for a quick break"
                    )
                )
            }
        }
    }

    // MARK: Tasks & Notes
    func addTask(_ title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        tasks.append(TodoItem(title: clean))
    }

    func toggleTask(_ id: UUID) {
        if let idx = tasks.firstIndex(where: { $0.id == id }) {
            tasks[idx].isCompleted.toggle()
        }
    }

    func deleteTask(_ id: UUID) {
        tasks.removeAll { $0.id == id }
    }

    func resetDailyTasks() {
        for i in tasks.indices {
            tasks[i].isCompleted = false
        }
    }

    private func saveTasks() {
        if let data = try? JSONEncoder().encode(tasks) {
            UserDefaults.standard.set(data, forKey: "niru_tasks")
        }
    }

    private func loadSavedData() {
        let d = UserDefaults.standard
        if let data = d.data(forKey: "niru_tasks"),
           let decoded = try? JSONDecoder().decode([TodoItem].self, from: data) {
            tasks = decoded
        } else {
            tasks = [
                TodoItem(title: "Review lecture notes"),
                TodoItem(title: "Complete lab assignment"),
                TodoItem(title: "25 min deep focus")
            ]
        }
        quickNote = d.string(forKey: "niru_quickNote") ?? ""
        examName = d.string(forKey: "niru_examName") ?? "Semester Exam"
        let savedDate = d.double(forKey: "niru_examDate")
        if savedDate > 0 {
            examDate = Date(timeIntervalSince1970: savedDate)
        }
    }

    // MARK: EventKit (macOS Calendar & Reminders)
    func requestAndLoadSchedule() {
        Task {
            do {
                let calGranted = try await eventStore.requestFullAccessToEvents()
                calendarAuthorized = calGranted
                if calGranted { fetchUpcomingEvents() }
            } catch {
                calendarAuthorized = false
            }

            do {
                let remGranted = try await eventStore.requestFullAccessToReminders()
                remindersAuthorized = remGranted
                if remGranted { fetchReminders() }
            } catch {
                remindersAuthorized = false
            }
        }
    }

    func fetchUpcomingEvents() {
        let now = Date()
        let nextWeek = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now
        let predicate = eventStore.predicateForEvents(withStart: now, end: nextWeek, calendars: nil)
        upcomingEvents = Array(eventStore.events(matching: predicate).prefix(4))
    }

    func fetchReminders() {
        let predicate = eventStore.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        eventStore.fetchReminders(matching: predicate) { [weak self] fetched in
            Task { @MainActor in
                self?.reminders = Array((fetched ?? []).prefix(4))
            }
        }
    }

    func completeReminder(_ reminder: EKReminder) {
        reminder.isCompleted = true
        try? eventStore.save(reminder, commit: true)
        fetchReminders()
    }
}

// MARK: - S8 Compact S3-Sized Productivity Hub View (Side Glass Bar: Time | Tasks | Notes | Schedule)
struct ProductivityView: View {
    @ObservedObject var productivity: ProductivityManager
    let accentColor: Color
    let onInteract: () -> Void

    @State private var selectedSubTab: FocusSubTab = .timer
    @State private var newTaskText: String = ""

    var body: some View {
        HStack(spacing: 10) {
            // Left Vertical Round Glass Button Bar
            FocusSideGlassBar(
                selectedTab: $selectedSubTab,
                accentColor: accentColor,
                onInteract: onInteract
            )

            // Right Content Area
            Group {
                switch selectedSubTab {
                case .timer:
                    timersTab
                case .tasks:
                    tasksTab
                case .notes:
                    notesTab
                case .schedule:
                    scheduleTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: selectedSubTab) { _, newTab in
            if newTab == .schedule {
                productivity.requestAndLoadSchedule()
            }
        }
    }

    // MARK: Sub-Tab 1: Timers (Pomodoro, Study, Focus, Timer, Stopwatch)
    private var timersTab: some View {
        VStack(spacing: 8) {
            // Compact Mode Pills
            HStack(spacing: 4) {
                ForEach(FocusMode.allCases) { mode in
                    let isSelected = (productivity.mode == mode)
                    Button {
                        onInteract()
                        productivity.selectMode(mode)
                    } label: {
                        Text(mode.rawValue)
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(isSelected ? .white : .white.opacity(0.62))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(isSelected ? mode.color.opacity(0.42) : Color.white.opacity(0.08))
                                    .overlay(
                                        Capsule()
                                            .stroke(isSelected ? mode.color.opacity(0.7) : Color.white.opacity(0.12), lineWidth: 0.8)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Time Readout + Glass Controls
            HStack(spacing: 10) {
                if productivity.mode != .stopwatch {
                    GlassCircleButton(icon: "minus", size: 24, iconSize: 9, activeColor: productivity.mode.color) {
                        onInteract()
                        productivity.adjustMinutes(-5)
                    }
                    .help("-5 min")
                }

                Text(productivity.formattedTime)
                    .font(.system(size: 26, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .frame(minWidth: 84)

                if productivity.mode != .stopwatch {
                    GlassCircleButton(icon: "plus", size: 24, iconSize: 9, activeColor: productivity.mode.color) {
                        onInteract()
                        productivity.adjustMinutes(5)
                    }
                    .help("+5 min")
                }

                Spacer(minLength: 2)

                GlassCircleButton(
                    icon: productivity.isRunning ? "pause.fill" : "play.fill",
                    size: 32,
                    iconSize: 12,
                    isActive: productivity.isRunning,
                    activeColor: productivity.mode.color
                ) {
                    onInteract()
                    productivity.toggleTimer()
                }

                GlassCircleButton(
                    icon: "arrow.counterclockwise",
                    size: 26,
                    iconSize: 10,
                    activeColor: productivity.mode.color
                ) {
                    onInteract()
                    productivity.stopTimer()
                }
                .help("Reset")
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: Sub-Tab 2: Daily Tasks & Progress
    private var tasksTab: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("Tasks \(productivity.completedTasksCount)/\(productivity.tasks.count)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14))
                        Capsule()
                            .fill(accentColor)
                            .frame(width: geo.size.width * CGFloat(productivity.taskProgress))
                            .animation(.easeOut(duration: 0.25), value: productivity.taskProgress)
                    }
                }
                .frame(height: 4)

                Button("Reset") {
                    onInteract()
                    productivity.resetDailyTasks()
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .buttonStyle(.plain)
            }

            HStack(spacing: 5) {
                TextField("Add task...", text: $newTaskText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                    )
                    .onSubmit {
                        productivity.addTask(newTaskText)
                        newTaskText = ""
                    }

                GlassCircleButton(icon: "plus", size: 22, iconSize: 9, isActive: true, activeColor: accentColor) {
                    onInteract()
                    productivity.addTask(newTaskText)
                    newTaskText = ""
                }
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 3.5) {
                    ForEach(productivity.tasks) { item in
                        HStack(spacing: 6) {
                            Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 10.5))
                                .foregroundStyle(item.isCompleted ? .green : .white.opacity(0.55))
                                .onTapGesture {
                                    onInteract()
                                    productivity.toggleTask(item.id)
                                }

                            Text(item.title)
                                .font(.system(size: 10))
                                .foregroundStyle(item.isCompleted ? .white.opacity(0.45) : .white)
                                .strikethrough(item.isCompleted)
                                .lineLimit(1)

                            Spacer()

                            Image(systemName: "xmark")
                                .font(.system(size: 8))
                                .foregroundStyle(.white.opacity(0.35))
                                .onTapGesture {
                                    onInteract()
                                    productivity.deleteTask(item.id)
                                }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: Sub-Tab 3: Quick Notes Scratchpad
    private var notesTab: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label("Quick Notes", systemImage: "note.text")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(accentColor)
                Spacer()
                if !productivity.quickNote.isEmpty {
                    Button("Clear") {
                        onInteract()
                        productivity.quickNote = ""
                    }
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.55))
                    .buttonStyle(.plain)
                }
            }

            TextEditor(text: $productivity.quickNote)
                .font(.system(size: 10.5))
                .foregroundStyle(.white)
                .scrollContentBackground(.hidden)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                )
        }
        .padding(.horizontal, 4)
    }

    // MARK: Sub-Tab 4: Exam Countdown + Calendar & Reminders
    private var scheduleTab: some View {
        HStack(spacing: 8) {
            // Left: Exam Countdown
            VStack(alignment: .leading, spacing: 3) {
                Text("EXAM")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(accentColor)

                TextField("Exam Name", text: $productivity.examName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white)

                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(productivity.daysUntilExam)")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(accentColor)
                    Text("days")
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.65))
                }

                Spacer(minLength: 0)

                DatePicker("", selection: $productivity.examDate, displayedComponents: .date)
                    .labelsHidden()
                    .controlSize(.mini)
            }
            .padding(6)
            .frame(width: 112)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(accentColor.opacity(0.12))
            )

            // Right: Upcoming Events & Reminders
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Schedule")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    GlassCircleButton(icon: "arrow.clockwise", size: 20, iconSize: 8.5, activeColor: accentColor) {
                        onInteract()
                        productivity.requestAndLoadSchedule()
                    }
                }

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        if productivity.upcomingEvents.isEmpty && productivity.reminders.isEmpty {
                            Text("No upcoming events.\nTap ↻ to sync Calendar.")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.white.opacity(0.55))
                        } else {
                            ForEach(productivity.upcomingEvents, id: \.eventIdentifier) { event in
                                HStack(spacing: 5) {
                                    Circle().fill(.blue).frame(width: 5, height: 5)
                                    Text(event.title ?? "Event")
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(event.startDate, style: .time)
                                        .font(.system(size: 8.5))
                                        .foregroundStyle(.white.opacity(0.55))
                                }
                            }

                            ForEach(productivity.reminders, id: \.calendarItemIdentifier) { rem in
                                HStack(spacing: 5) {
                                    Image(systemName: "circle")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.green)
                                        .onTapGesture {
                                            onInteract()
                                            productivity.completeReminder(rem)
                                        }
                                    Text(rem.title ?? "Reminder")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.white.opacity(0.9))
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
        }
    }
}
