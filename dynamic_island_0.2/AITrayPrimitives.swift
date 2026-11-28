import AppKit
import SwiftUI

// MARK: - 1. ThinkingState (Expandable Agent Trace)
struct AIThinkingTraceView: View {
    let title: String
    let steps: [String]
    let isWorking: Bool
    let accent: Color

    @State private var isExpanded: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isWorking ? accent : .white.opacity(0.45))

                    Text(title)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(isWorking ? .white : .white.opacity(0.65))

                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.45))
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded && !steps.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Rectangle()
                        .fill(Color.white.opacity(0.14))
                        .frame(width: 1)
                        .padding(.leading, 10)
                        .padding(.vertical, 2)

                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(steps.enumerated()), id: \.offset) { idx, step in
                            let isLastActive = isWorking && idx == steps.count - 1
                            HStack(spacing: 6) {
                                if isLastActive {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .scaleEffect(0.65)
                                        .tint(accent)
                                        .frame(width: 12, height: 12)
                                } else {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.white.opacity(0.45))
                                        .frame(width: 12, height: 12)
                                }

                                Text(step)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(isLastActive ? 0.92 : 0.62))
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .padding(.bottom, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

// MARK: - 2. StreamingText (Word-by-Word Reveal + Actions + Follow-ups)
struct AIStreamingTextView: View {
    let fullText: String
    let followUps: [String]
    let accent: Color
    let shouldAnimate: Bool
    var onFollowUp: (String) -> Void

    @State private var visibleWordCount: Int = 0
    @State private var copied: Bool = false

    private var words: [String] {
        fullText.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    }

    private var isDone: Bool {
        !shouldAnimate || visibleWordCount >= words.count
    }

    private var displayedText: String {
        if isDone { return fullText }
        return words.prefix(visibleWordCount).joined(separator: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(displayedText + (isDone ? "" : " ▍"))
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.95))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            if isDone {
                // Action Row (Copy)
                HStack(spacing: 8) {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(fullText, forType: .string)
                        withAnimation { copied = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                            withAnimation { copied = false }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(copied ? "Copied" : "Copy")
                                .font(.system(size: 9.5, weight: .medium))
                        }
                        .foregroundStyle(copied ? .green : .white.opacity(0.55))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                }

                // Follow-ups
                if !followUps.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Follow-ups")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.50))

                        ForEach(followUps, id: \.self) { prompt in
                            Button {
                                onFollowUp(prompt)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.turn.down.right")
                                        .font(.system(size: 9))
                                        .foregroundStyle(accent.opacity(0.8))
                                    Text(prompt)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.white.opacity(0.88))
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(Color.white.opacity(0.05))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .task(id: fullText) {
            guard shouldAnimate else {
                visibleWordCount = words.count
                return
            }
            visibleWordCount = 0
            for i in 1...max(1, words.count) {
                try? await Task.sleep(nanoseconds: 32_000_000)
                if Task.isCancelled { break }
                visibleWordCount = i
            }
        }
    }
}

// MARK: - 3. ApprovalCard (Human-in-the-Loop Confirmation)
struct AIApprovalCardView: View {
    let command: AIActionCommand
    let isResolved: Bool
    let wasApproved: Bool
    let accent: Color
    var onApprove: () -> Void
    var onSkip: () -> Void

    var body: some View {
        if isResolved {
            HStack(spacing: 6) {
                Image(systemName: wasApproved ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(wasApproved ? .green : .white.opacity(0.45))
                Text(wasApproved ? "Approved: \(command.action)" : "Skipped: \(command.action)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(wasApproved ? .green : .white.opacity(0.55))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Capsule().fill((wasApproved ? Color.green : Color.white).opacity(0.12)))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                    Text("Approve macOS Action?")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Text("Action: \(command.action)\(command.target.isEmpty ? "" : " → \(command.target)")")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.75))

                HStack(spacing: 8) {
                    Spacer()
                    Button("Skip") {
                        onSkip()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.08)))

                    Button("Approve ⏎") {
                        onApprove()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(accent))
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.orange.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.orange.opacity(0.40), lineWidth: 0.9)
                    )
            )
        }
    }
}

// MARK: - 4. TaskRows (Expandable Capsule Task List)
struct AITaskRowsView: View {
    let tasks: [AITrayTaskItem]
    let accent: Color
    var onToggle: (UUID) -> Void

    @State private var expandedID: UUID? = nil

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(tasks.enumerated()), id: \.element.id) { idx, task in
                let isOpen = expandedID == task.id
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                onToggle(task.id)
                            }
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(task.isDone ? Color.green : Color.white.opacity(0.08))
                                    .frame(width: 20, height: 20)
                                    .overlay(
                                        Circle()
                                            .stroke(task.isDone ? Color.green : accent.opacity(0.55), lineWidth: 1.2)
                                    )

                                if task.isDone {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.white)
                                } else {
                                    Text("\(idx + 1)")
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.85))
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        Text(task.title)
                            .font(.system(size: 11, weight: .medium))
                            .strikethrough(task.isDone)
                            .foregroundStyle(task.isDone ? .white.opacity(0.45) : .white.opacity(0.92))
                            .lineLimit(isOpen ? nil : 1)

                        Spacer(minLength: 4)

                        if task.isDone {
                            Text("Done")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.green)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.green.opacity(0.16)))
                        }

                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                expandedID = isOpen ? nil : task.id
                            }
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white.opacity(0.45))
                                .rotationEffect(.degrees(isOpen ? 180 : 0))
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)

                    if isOpen {
                        HStack(spacing: 8) {
                            Rectangle()
                                .fill(Color.white.opacity(0.14))
                                .frame(width: 1)
                                .padding(.leading, 18)
                            Text(task.isDone ? "Completed in current session" : "Click the numbered ring to mark complete")
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        .padding(.bottom, 8)
                        .padding(.trailing, 10)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: isOpen ? 12 : 16, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: isOpen ? 12 : 16, style: .continuous)
                                .stroke(Color.white.opacity(0.09), lineWidth: 0.8)
                        )
                )
            }
        }
    }
}

// MARK: - 5. PromptBar (@ Sources, / Slash Commands, Model Switcher)
struct AIPromptMenuOption: Identifiable {
    let id: String
    let icon: String
    let name: String
    let desc: String
    let insertText: String
}

struct AIPromptBarView: View {
    @Binding var text: String
    let mode: AITrayMode
    @ObservedObject private var settings = IslandSettings.shared
    var onSend: () -> Void

    private static let atSources: [AIPromptMenuOption] = [
        AIPromptMenuOption(id: "clipboard", icon: "doc.on.clipboard", name: "@Clipboard", desc: "Attach copied text", insertText: "@Clipboard "),
        AIPromptMenuOption(id: "bookstudio", icon: "book.closed", name: "@BookStudio", desc: "Current chapter context", insertText: "@BookStudio ")
    ]

    private static let slashCommands: [AIPromptMenuOption] = [
        AIPromptMenuOption(id: "darkmode", icon: "moon.fill", name: "/darkmode", desc: "Toggle macOS Dark Mode", insertText: "Toggle Dark Mode"),
        AIPromptMenuOption(id: "screenshot", icon: "camera.viewfinder", name: "/screenshot", desc: "Capture screen", insertText: "Take Screenshot"),
        AIPromptMenuOption(id: "focus", icon: "timer", name: "/focus", desc: "Start 25m Pomodoro", insertText: "Start 25m Focus"),
        AIPromptMenuOption(id: "plan", icon: "checklist", name: "/plan", desc: "Build a step-by-step plan", insertText: "Create a 4-step plan for ")
    ]

    private var activeMenu: [AIPromptMenuOption] {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.hasSuffix("@") || text.components(separatedBy: " ").last?.hasPrefix("@") == true {
            let query = (text.components(separatedBy: " ").last ?? "").dropFirst().lowercased()
            return Self.atSources.filter { query.isEmpty || $0.name.lowercased().contains(query) }
        }
        if trimmed.hasPrefix("/") {
            let query = trimmed.dropFirst().lowercased()
            return Self.slashCommands.filter { query.isEmpty || $0.name.lowercased().contains(query) }
        }
        return []
    }

    var body: some View {
        VStack(spacing: 6) {
            if !activeMenu.isEmpty {
                VStack(spacing: 2) {
                    ForEach(activeMenu) { option in
                        Button {
                            applyOption(option)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: option.icon)
                                    .font(.system(size: 11))
                                    .foregroundStyle(mode.accent)
                                    .frame(width: 18)
                                Text(option.name)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text(option.desc)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white.opacity(0.55))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(5)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.black.opacity(0.92))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(mode.accent.opacity(0.35), lineWidth: 0.9)
                        )
                )
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    TextField("Type @, /, or ask NIRU...", text: $text)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(.white)
                        .onSubmit { onSend() }

                    GlassCircleButton(
                        icon: "arrow.up",
                        size: 26,
                        iconSize: 10.5,
                        isActive: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        activeColor: mode.accent
                    ) {
                        onSend()
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        text += text.isEmpty || text.hasSuffix(" ") ? "@" : " @"
                    } label: {
                        Text("@ Context")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    .buttonStyle(.plain)

                    Button {
                        text = "/"
                    } label: {
                        Text("/ Commands")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        switch settings.aiProvider {
                        case "OpenRouter": settings.aiProvider = "Gemini"
                        case "Gemini": settings.aiProvider = "Local"
                        default: settings.aiProvider = "OpenRouter"
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(settings.aiProvider == "Local" ? Color.green : (settings.aiProvider == "OpenRouter" ? Color.orange : mode.accent))
                                .frame(width: 5, height: 5)
                            Text(settings.aiProvider)
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.82))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .help("Cycle between OpenRouter, Gemini, and Local")
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .liquidGlassCard(cornerRadius: 14, highlightColor: mode.accent)
        }
    }

    private func applyOption(_ option: AIPromptMenuOption) {
        if option.name.hasPrefix("/") {
            text = option.insertText
            if !option.insertText.hasSuffix(" ") {
                onSend()
            }
        } else {
            var parts = text.components(separatedBy: " ")
            if !parts.isEmpty { parts.removeLast() }
            parts.append(option.insertText.trimmingCharacters(in: .whitespaces))
            text = parts.joined(separator: " ") + " "
        }
    }
}
// MARK: - 6. PixelGridLoadingView (3x3 Wavefront Loader + Shimmer + Elapsed Timer)
enum PixelLoaderVariant: String, CaseIterable, Identifiable {
    case drive = "Drive"
    case dots = "Dots"
    case orbit = "Orbit"

    var id: String { rawValue }
    var duration: Double { self == .orbit ? 0.95 : 0.65 }
    var isRound: Bool { self == .dots }

    var delays: [Double?] {
        switch self {
        case .drive, .dots:
            return (0..<9).map { i in
                let r = i / 3, c = i % 3
                return Double(c + abs(r - 1)) * 0.09
            }
        case .orbit:
            let order = [0, 1, 2, 5, 8, 7, 6, 3]
            return (0..<9).map { i in
                guard let k = order.firstIndex(of: i) else { return nil }
                return Double(k) * 0.11
            }
        }
    }
}

struct PixelGridLoadingView: View {
    var label: String = "Churning"
    var variant: PixelLoaderVariant = .drive
    var accentColor: Color = .white

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startDate = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let elapsed = max(0, context.date.timeIntervalSince(startDate))

            HStack(spacing: 10) {
                pixelGrid(elapsed: elapsed)
                shimmerLabel(elapsed: elapsed)
                Text(formatElapsed(elapsed))
                    .font(.system(size: 11, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .onAppear { startDate = Date() }
    }

    private func pixelGrid(elapsed: TimeInterval) -> some View {
        let delays = variant.delays
        let dur = variant.duration

        return LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(4), spacing: 1.5), count: 3),
            spacing: 1.5
        ) {
            ForEach(0..<9, id: \.self) { index in
                let opacity = cellOpacity(delay: delays[index], duration: dur, elapsed: elapsed)
                Group {
                    if variant.isRound {
                        Circle().fill(accentColor)
                    } else {
                        RoundedRectangle(cornerRadius: 1, style: .continuous).fill(accentColor)
                    }
                }
                .frame(width: 4, height: 4)
                .opacity(opacity)
            }
        }
        .frame(width: 15, height: 15)
    }

    private func cellOpacity(delay: Double?, duration: Double, elapsed: TimeInterval) -> Double {
        guard let delay else { return 0.07 }
        if reduceMotion { return 0.15 }
        let shifted = elapsed - delay
        guard shifted >= 0 else { return 0.15 }
        let phase = (shifted.truncatingRemainder(dividingBy: duration)) / duration
        let wave = 0.5 - 0.5 * cos(phase * 2.0 * .pi)
        return 0.15 + (0.85 * wave)
    }

    private func shimmerLabel(elapsed: TimeInterval) -> some View {
        let phase = reduceMotion ? 0.5 : (elapsed.truncatingRemainder(dividingBy: 1.4)) / 1.4
        let startX = -0.6 + (phase * 2.2)

        return Text(label)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.45), location: max(0, startX - 0.25)),
                        .init(color: .white, location: min(max(0, startX), 1)),
                        .init(color: .white.opacity(0.45), location: min(1, startX + 0.25))
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
    }

    private func formatElapsed(_ total: TimeInterval) -> String {
        if total < 60 { return String(format: "%.1fs", total) }
        let mins = Int(total / 60)
        let secs = total.truncatingRemainder(dividingBy: 60)
        return String(format: "%dm %.1fs", mins, secs)
    }
}
