import AppKit
import Combine
import SwiftUI

// MARK: - Borderless Floating Panel That Accepts Keyboard Input
final class AITrayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: - AI Tray Models
enum AITrayMode: String, CaseIterable, Identifiable {
    case automation = "Automation"
    case research = "Research"
    case planning = "Planning"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .automation: return "bolt.fill"
        case .research: return "sparkles"
        case .planning: return "checklist"
        }
    }

    var accent: Color {
        switch self {
        case .automation: return Color(red: 0.20, green: 0.85, blue: 1.0)
        case .research: return Color(red: 0.76, green: 0.44, blue: 1.0)
        case .planning: return Color(red: 0.22, green: 0.88, blue: 0.62)
        }
    }

    var quickChips: [String] {
        switch self {
        case .automation:
            return ["Toggle Dark Mode", "Take Screenshot", "Start 25m Focus", "Empty Trash"]
        case .research:
            return ["Compare SwiftUI vs AppKit", "Summarize @Clipboard", "Review @BookStudio"]
        case .planning:
            return ["Plan today's study blocks", "3-step PCB checklist", "Outline next chapter"]
        }
    }
}

struct AITrayTaskItem: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var isDone: Bool = false
}

struct AITrayMessage: Identifiable {
    let id = UUID()
    let isUser: Bool
    let text: String
    let mode: AITrayMode
    var thinkingTitle: String? = nil
    var thinkingSteps: [String] = []
    var actionBadge: String? = nil
    var tasks: [AITrayTaskItem] = []
    var followUps: [String] = []
    var pendingApproval: AIActionCommand? = nil
    var approvalResolved: Bool = false
    var approvalApproved: Bool = false
    var shouldStream: Bool = false
}

// MARK: - AI Tray State & Engine
@MainActor
final class AITrayManager: ObservableObject {
    static let shared = AITrayManager()

    @Published var mode: AITrayMode = .automation
    @Published var messages: [AITrayMessage] = [
        AITrayMessage(
            isUser: false,
            text: "Ready in top-right tray. Type @ for context, / for commands, or pick Automation, Research, or Planning.",
            mode: .automation
        )
    ]
    @Published var inputText: String = ""
    @Published var isThinking: Bool = false

    var onTrayAlert: ((NotchAlert) -> Void)?

    private static let sensitiveActions: Set<String> = ["empty_trash", "close_app", "sleep_display"]

    func toggleTask(messageID: UUID, taskID: UUID) {
        guard let mIdx = messages.firstIndex(where: { $0.id == messageID }),
              let tIdx = messages[mIdx].tasks.firstIndex(where: { $0.id == taskID }) else { return }
        messages[mIdx].tasks[tIdx].isDone.toggle()
    }

    func resolveApproval(
        messageID: UUID,
        approved: Bool,
        controls: SystemControlManager,
        productivity: ProductivityManager
    ) {
        guard let idx = messages.firstIndex(where: { $0.id == messageID }),
              let cmd = messages[idx].pendingApproval else { return }

        messages[idx].approvalResolved = true
        messages[idx].approvalApproved = approved

        if approved {
            if let alert = AutomationEngine.execute(cmd, controls: controls, productivity: productivity) {
                onTrayAlert?(alert)
            }
        }
    }

    func send(_ customText: String? = nil, controls: SystemControlManager, productivity: ProductivityManager) {
        let prompt = (customText ?? inputText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isThinking else { return }
        if customText == nil { inputText = "" }

        let activeMode = mode
        messages.append(AITrayMessage(isUser: true, text: prompt, mode: activeMode))
        isThinking = true

        Task {
            await processPrompt(prompt, mode: activeMode, controls: controls, productivity: productivity)
        }
    }

    func clearChat() {
        messages = [
            AITrayMessage(
                isUser: false,
                text: "Cleared. What should we work on next?",
                mode: mode
            )
        ]
    }

    private func processPrompt(
        _ prompt: String,
        mode: AITrayMode,
        controls: SystemControlManager,
        productivity: ProductivityManager
    ) async {
        let settings = IslandSettings.shared
        var steps: [String] = ["Parsed \(mode.rawValue.lowercased()) request"]
        var enrichedPrompt = prompt

        if prompt.lowercased().contains("clipboard"),
           let clip = NSPasteboard.general.string(forType: .string), !clip.isEmpty {
            enrichedPrompt += "\n\nClipboard content:\n\(String(clip.prefix(1500)))"
            steps.append("Read macOS clipboard")
        }

        if prompt.lowercased().contains("bookstudio") {
            let studio = WritingStudioManager.shared
            if let chapter = studio.project.chapters.first(where: { $0.id == studio.selectedChapterID }) {
                enrichedPrompt += "\n\nCurrent Book Chapter (\(chapter.title)):\n\(String(chapter.content.prefix(1500)))"
                steps.append("Loaded chapter: \(chapter.title)")
            }
        }

        steps.append(settings.aiProvider == "Local" ? "Queried \(settings.localAIModel)" : "Queried \(settings.geminiModel)")

        let systemInstruction: String = {
            switch mode {
            case .automation:
                return """
                You are NIRU, a macOS AI automation agent.
                Respond ONLY with valid JSON:
                {"reply": "short confirmation", "action": "action_name", "target": "target_value"}
                Actions: "open_app", "close_app", "open_url", "run_shortcut", "toggle_dark_mode", "screenshot", "sleep_display", "empty_trash", "set_volume", "toggle_wifi", "start_timer", "run_workflow", "none".
                """
            case .research:
                return "You are NIRU Research Agent. Give a crisp, structured answer with key points and practical takeaways in under 120 words."
            case .planning:
                return "You are NIRU Planning Agent. Return a short 1-line intro followed by 3 to 5 concise actionable checklist steps, each starting with '- '."
            }
        }()

        let fullPrompt = "\(systemInstruction)\n\nUser: \(enrichedPrompt)"

        do {
            let raw: String
                    if settings.aiProvider == "OpenRouter" {
                        let key = settings.openRouterAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !key.isEmpty else {
                            messages.append(AITrayMessage(
                                isUser: false,
                                text: "Add your OpenRouter API key in Settings → AI Engine.",
                                mode: mode
                            ))
                            isThinking = false
                            return
                        }
// Enforce free-only model routing
                        let safeModel = (settings.openRouterModel == "openrouter/free" || settings.openRouterModel.hasSuffix(":free"))
                            ? settings.openRouterModel
                            : "openrouter/free"
                        raw = try await callOpenRouter(apiKey: key, model: safeModel, prompt: fullPrompt)
                    } else if settings.aiProvider == "Local" {
                        raw = try await callOllama(
                            endpoint: settings.localAIEndpoint,
                            model: settings.localAIModel,
                            prompt: fullPrompt,
                            jsonMode: mode == .automation
                        )
                    } else {
                        let apiKey = settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !apiKey.isEmpty else {
                            messages.append(AITrayMessage(
                                isUser: false,
                                text: "Add your Gemini API key in Settings → AI Engine, or switch to OpenRouter / Local.",
                                mode: mode
                            ))
                            isThinking = false
                            return
                        }
                        raw = try await callGemini(
                            apiKey: apiKey,
                            model: settings.geminiModel,
                            prompt: fullPrompt,
                            jsonMode: mode == .automation
                        )
                    }
            let cleaned = raw
                .replacingOccurrences(of: "```json", with: "")
                .replacingOccurrences(of: "```", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if mode == .automation,
               let data = cleaned.data(using: .utf8),
               let cmd = try? JSONDecoder().decode(AIActionCommand.self, from: data) {

                if cmd.action != "none" && Self.sensitiveActions.contains(cmd.action) {
                    steps.append("Waiting for user approval")
                    messages.append(AITrayMessage(
                        isUser: false,
                        text: cmd.reply,
                        mode: mode,
                        thinkingTitle: "Prepared \(cmd.action)",
                        thinkingSteps: steps,
                        pendingApproval: cmd,
                        shouldStream: true
                    ))
                } else {
                    var badge: String? = nil
                    if cmd.action != "none" {
                        if let alert = AutomationEngine.execute(cmd, controls: controls, productivity: productivity) {
                            onTrayAlert?(alert)
                        }
                        badge = "\(cmd.action)\(cmd.target.isEmpty ? "" : ": \(cmd.target)")"
                        steps.append("Executed \(cmd.action)")
                    }
                    messages.append(AITrayMessage(
                        isUser: false,
                        text: cmd.reply,
                        mode: mode,
                        thinkingTitle: "Ran \(steps.count) steps",
                        thinkingSteps: steps,
                        actionBadge: badge,
                        shouldStream: true
                    ))
                }
            } else if mode == .planning {
                let lines = cleaned.components(separatedBy: .newlines)
                var tasks: [AITrayTaskItem] = []
                var introLines: [String] = []
                for line in lines {
                    let t = line.trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix("- ") || t.hasPrefix("* ") {
                        tasks.append(AITrayTaskItem(title: String(t.dropFirst(2))))
                    } else if !t.isEmpty {
                        introLines.append(t)
                    }
                }
                steps.append("Built \(tasks.count) actionable tasks")
                messages.append(AITrayMessage(
                    isUser: false,
                    text: introLines.isEmpty ? "Here is your plan:" : introLines.joined(separator: "\n"),
                    mode: mode,
                    thinkingTitle: "Planned \(tasks.count) steps",
                    thinkingSteps: steps,
                    tasks: tasks,
                    followUps: ["Start 25m Focus", "Add more detail to step 1"],
                    shouldStream: true
                ))
            } else {
                messages.append(AITrayMessage(
                    isUser: false,
                    text: cleaned,
                    mode: mode,
                    thinkingTitle: "Researched topic",
                    thinkingSteps: steps,
                    followUps: ["Give a quick checklist", "Summarize in 2 bullets"],
                    shouldStream: true
                ))
            }
        } catch {
            messages.append(AITrayMessage(
                isUser: false,
                text: "Connection error: \(error.localizedDescription)",
                mode: mode
            ))
        }

        isThinking = false
    }

    private func callGeminiLive(apiKey: String, model: String, prompt: String) async throws -> String {
            let wsEndpoint = "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1alpha.GenerativeService.BidiGenerateContent?key=\(apiKey)"
            guard let url = URL(string: wsEndpoint) else { throw URLError(.badURL) }

            let wsTask = URLSession.shared.webSocketTask(with: url)
            wsTask.resume()
            defer { wsTask.cancel(with: .normalClosure, reason: nil) }

            do {
                let setupPayload: [String: Any] = [
                    "setup": [
                        "model": "models/\(model)",
                        "generationConfig": [
                            "responseModalities": ["TEXT"]
                        ]
                    ]
                ]
                let setupData = try JSONSerialization.data(withJSONObject: setupPayload)
                try await wsTask.send(.string(String(data: setupData, encoding: .utf8)!))
                _ = try await wsTask.receive()

                let clientPayload: [String: Any] = [
                    "clientContent": [
                        "turns": [
                            ["role": "user", "parts": [["text": prompt]]]
                        ],
                        "turnComplete": true
                    ]
                ]
                let clientData = try JSONSerialization.data(withJSONObject: clientPayload)
                try await wsTask.send(.string(String(data: clientData, encoding: .utf8)!))

                var fullReply = ""
                while true {
                    let message = try await wsTask.receive()
                    let rawData: Data
                    switch message {
                    case .data(let d): rawData = d
                    case .string(let s): rawData = Data(s.utf8)
                    @unknown default: continue
                    }

                    guard let json = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any] else { continue }

                    if let serverContent = json["serverContent"] as? [String: Any] {
                        if let modelTurn = serverContent["modelTurn"] as? [String: Any],
                           let parts = modelTurn["parts"] as? [[String: Any]] {
                            for part in parts {
                                if let text = part["text"] as? String {
                                    fullReply += text
                                }
                            }
                        }
                        if (serverContent["turnComplete"] as? Bool) == true {
                            break
                        }
                    }
                }
                return fullReply.trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {
                if let reasonData = wsTask.closeReason,
                   let reason = String(data: reasonData, encoding: .utf8), !reason.isEmpty {
                    throw NSError(domain: "GeminiLive", code: wsTask.closeCode.rawValue, userInfo: [NSLocalizedDescriptionKey: reason])
                }
                throw error
            }
        }
    private func callGemini(apiKey: String, model: String, prompt: String, jsonMode: Bool) async throws -> String {
            if model.lowercased().contains("live") || model.lowercased().contains("native-audio") {
                return try await callGeminiLive(apiKey: apiKey, model: model, prompt: prompt)
            }

            let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)"
            guard let url = URL(string: endpoint) else { throw URLError(.badURL) }

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var body: [String: Any] = ["contents": [["parts": [["text": prompt]]]]]
            if jsonMode {
                body["generationConfig"] = ["responseMimeType": "application/json"]
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (data, _) = try await URLSession.shared.data(for: req)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw URLError(.cannotParseResponse)
            }
            if let err = json["error"] as? [String: Any],
               let message = err["message"] as? String {
                throw NSError(domain: "GeminiAPI", code: 0, userInfo: [NSLocalizedDescriptionKey: message])
            }
            guard let candidates = json["candidates"] as? [[String: Any]],
                  let content = candidates.first?["content"] as? [String: Any],
                  let parts = content["parts"] as? [[String: Any]],
                  let text = parts.first?["text"] as? String else {
                throw URLError(.cannotParseResponse)
            }
            return text
    }    // MARK: - Gemini Live API WebSocket (BidiGenerateContent)
    private func callOllama(endpoint: String, model: String, prompt: String, jsonMode: Bool) async throws -> String {
            let base = endpoint.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard let url = URL(string: "\(base)/api/generate") else { throw URLError(.badURL) }

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.timeoutInterval = 30
            var body: [String: Any] = ["model": model, "prompt": prompt, "stream": false]
            if jsonMode { body["format"] = "json" }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (data, _) = try await URLSession.shared.data(for: req)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let text = json["response"] as? String else {
                throw URLError(.cannotParseResponse)
            }
            return text
        }
    private func callOpenRouter(apiKey: String, model: String, prompt: String) async throws -> String {
            guard let url = URL(string: "https://openrouter.ai/api/v1/chat/completions") else {
                throw URLError(.badURL)
            }

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("NIRU", forHTTPHeaderField: "X-Title")
            req.timeoutInterval = 30

            let body: [String: Any] = [
                "model": model,
                "messages": [
                    ["role": "user", "content": prompt]
                ]
            ]
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (data, _) = try await URLSession.shared.data(for: req)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw URLError(.cannotParseResponse)
            }

            if let err = json["error"] as? [String: Any],
               let message = err["message"] as? String {
                throw NSError(domain: "OpenRouterAPI", code: 0, userInfo: [NSLocalizedDescriptionKey: message])
            }

            guard let choices = json["choices"] as? [[String: Any]],
                  let message = choices.first?["message"] as? [String: Any],
                  let content = message["content"] as? String else {
                throw URLError(.cannotParseResponse)
            }
            return content
        }
}

// MARK: - Top-Right Floating Liquid Glass AI Tray View
struct AITrayWindowView: View {
    @ObservedObject var tray = AITrayManager.shared
    @ObservedObject var settings = IslandSettings.shared
    @ObservedObject var controls: SystemControlManager
    @ObservedObject var productivity: ProductivityManager

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.black.opacity(0.88))
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(.ultraThinMaterial)
                )
                .overlay(
                    LiquidEdgeGlowView(
                        cornerRadius: 22,
                        isIntense: tray.isThinking,
                        isEnabled: settings.showBorderGlow,
                        overrideColor: tray.mode.accent
                    )
                )

            VStack(spacing: 10) {
                // Header
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(tray.mode.accent.opacity(0.22))
                            .frame(width: 28, height: 28)
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(tray.mode.accent)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("NIRU AI Agent")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                        Text(
                            settings.aiProvider == "OpenRouter"
                                ? "OpenRouter · \(settings.openRouterModel)"
                                : (settings.aiProvider == "Local" ? "Local · \(settings.localAIModel)" : "Gemini · \(settings.geminiModel)")
                        )
                    }

                    Spacer()

                    GlassCircleButton(icon: "trash", size: 24, iconSize: 10, activeColor: .gray) {
                        tray.clearChat()
                    }
                    .help("Clear Chat")

                    GlassCircleButton(icon: "xmark", size: 24, iconSize: 10, activeColor: .pink) {
                        AppDelegate.shared?.closeAITray()
                    }
                    .help("Close Tray")
                }

                // Mode Switcher Pills
                HStack(spacing: 6) {
                    ForEach(AITrayMode.allCases) { m in
                        let selected = (tray.mode == m)
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                tray.mode = m
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: m.icon)
                                    .font(.system(size: 10, weight: .semibold))
                                Text(m.rawValue)
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            .foregroundStyle(selected ? .white : .white.opacity(0.65))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(selected ? m.accent.opacity(0.32) : Color.white.opacity(0.06))
                                    .overlay(
                                        Capsule()
                                            .stroke(selected ? m.accent.opacity(0.75) : Color.white.opacity(0.10), lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Chat, Thinking Trace, Task Rows & Approval Cards
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(tray.messages) { msg in
                                messageBubble(msg)
                                    .id(msg.id)
                            }
                            if tray.isThinking {
                                PixelGridLoadingView(
                                    label: tray.mode == .research ? "Researching" : (tray.mode == .planning ? "Planning" : "Automating"),
                                    variant: .drive,
                                    accentColor: tray.mode.accent
                                )
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onChange(of: tray.messages.count) { _, _ in
                        if let last = tray.messages.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }

                // Quick Chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(tray.mode.quickChips, id: \.self) { chip in
                            Button {
                                tray.send(chip, controls: controls, productivity: productivity)
                            } label: {
                                Text(chip)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.88))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(
                                        Capsule()
                                            .fill(Color.white.opacity(0.08))
                                            .overlay(Capsule().stroke(tray.mode.accent.opacity(0.35), lineWidth: 0.8))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Upgraded PromptBar (@ Context, / Commands, Model Switcher)
                AIPromptBarView(text: $tray.inputText, mode: tray.mode) {
                    tray.send(controls: controls, productivity: productivity)
                }
            }
            .padding(14)
        }
        .frame(width: 350, height: 520)
    }

    private func messageBubble(_ msg: AITrayMessage) -> some View {
        HStack {
            if msg.isUser { Spacer(minLength: 28) }

            VStack(alignment: .leading, spacing: 8) {
                if !msg.isUser, !msg.thinkingSteps.isEmpty {
                    AIThinkingTraceView(
                        title: msg.thinkingTitle ?? "Thought process",
                        steps: msg.thinkingSteps,
                        isWorking: false,
                        accent: msg.mode.accent
                    )
                }

                if msg.isUser {
                    Text(msg.text)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.95))
                } else {
                    AIStreamingTextView(
                        fullText: msg.text,
                        followUps: msg.followUps,
                        accent: msg.mode.accent,
                        shouldAnimate: msg.shouldStream
                    ) { followUp in
                        tray.send(followUp, controls: controls, productivity: productivity)
                    }
                }

                if let badge = msg.actionBadge {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.circle.fill")
                            .font(.system(size: 10))
                        Text(badge)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    }
                    .foregroundStyle(msg.mode.accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(msg.mode.accent.opacity(0.18)))
                }

                if let cmd = msg.pendingApproval {
                    AIApprovalCardView(
                        command: cmd,
                        isResolved: msg.approvalResolved,
                        wasApproved: msg.approvalApproved,
                        accent: msg.mode.accent,
                        onApprove: {
                            tray.resolveApproval(messageID: msg.id, approved: true, controls: controls, productivity: productivity)
                        },
                        onSkip: {
                            tray.resolveApproval(messageID: msg.id, approved: false, controls: controls, productivity: productivity)
                        }
                    )
                }

                if !msg.tasks.isEmpty {
                    AITaskRowsView(tasks: msg.tasks, accent: msg.mode.accent) { taskID in
                        tray.toggleTask(messageID: msg.id, taskID: taskID)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(msg.isUser ? msg.mode.accent.opacity(0.28) : Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(msg.isUser ? msg.mode.accent.opacity(0.55) : Color.white.opacity(0.10), lineWidth: 0.8)
                    )
            )

            if !msg.isUser { Spacer(minLength: 14) }
        }
    }
}

// MARK: - Top-Right Tray Panel Window Controller
private enum AITrayPanelHolder {
    static var panel: AITrayPanel?
}

extension AppDelegate {
    func toggleAITray(controls: SystemControlManager, productivity: ProductivityManager) {
        if let existing = AITrayPanelHolder.panel, existing.isVisible {
            existing.orderOut(nil)
            return
        }

        let panelSize = NSSize(width: 350, height: 520)
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(
            x: visible.maxX - panelSize.width - 14,
            y: visible.maxY - panelSize.height - 10
        )

        if let existing = AITrayPanelHolder.panel {
            existing.setFrameOrigin(origin)
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let panel = AITrayPanel(
            contentRect: NSRect(origin: origin, size: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.contentView = NSHostingView(
            rootView: AITrayWindowView(controls: controls, productivity: productivity)
        )

        AITrayPanelHolder.panel = panel
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func closeAITray() {
        AITrayPanelHolder.panel?.orderOut(nil)
    }
}
