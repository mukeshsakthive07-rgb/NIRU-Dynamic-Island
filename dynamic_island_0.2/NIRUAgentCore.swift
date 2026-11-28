import AppKit
import Combine
import SwiftUI

// MARK: - 1. Persistent Local Memory Store (Inspired by memory/memory_manager.py)
struct NIRUMemoryTurn: Codable, Identifiable {
    var id: UUID = UUID()
    let role: String // "user" or "assistant"
    let text: String
    let timestamp: Date
}

@MainActor
final class NIRUMemoryStore: ObservableObject {
    static let shared = NIRUMemoryStore()

    @Published var turns: [NIRUMemoryTurn] = []
    @Published var savedFacts: [String] = []

    private let fileURL: URL

    private struct DiskPayload: Codable {
        var turns: [NIRUMemoryTurn]
        var savedFacts: [String]
    }

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
        let dir = appSupport.appendingPathComponent("NIRUAgent", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("memory.json")
        load()
    }

    func record(role: String, text: String) {
        turns.append(NIRUMemoryTurn(role: role, text: text, timestamp: Date()))
        if turns.count > 20 {
            turns = Array(turns.suffix(20))
        }
        save()
    }

    func rememberFact(_ fact: String) {
        let cleaned = fact.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !savedFacts.contains(cleaned) else { return }
        savedFacts.append(cleaned)
        save()
    }

    func clearHistory() {
        turns.removeAll()
        save()
    }

    func formattedContextBlock() -> String {
        var block = ""
        if !savedFacts.isEmpty {
            block += "User Facts:\n" + savedFacts.suffix(8).map { "- \($0)" }.joined(separator: "\n") + "\n\n"
        }
        let recent = turns.suffix(6)
        if !recent.isEmpty {
            block += "Recent Conversation:\n" + recent.map { "\($0.role.capitalized): \($0.text)" }.joined(separator: "\n")
        }
        return block
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let payload = try? JSONDecoder().decode(DiskPayload.self, from: data) else { return }
        turns = payload.turns
        savedFacts = payload.savedFacts
    }

    private func save() {
        let payload = DiskPayload(turns: turns, savedFacts: savedFacts)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: fileURL)
        }
    }
}

// MARK: - 2. Action Safety & Confirmation Gate (Inspired by core/confirm.py & core/outcome.py)
struct PendingActionConfirmation: Identifiable {
    let id = UUID()
    let command: AIActionCommand
    let summary: String
}

enum NIRUActionGuard {
    static let riskyActions: Set<String> = [
        "empty_trash",
        "close_app",
        "sleep_display"
    ]

    static func requiresConfirmation(_ command: AIActionCommand) -> Bool {
        riskyActions.contains(command.action.lowercased())
    }

    static func summary(for command: AIActionCommand) -> String {
        switch command.action.lowercased() {
        case "empty_trash": return "Empty the macOS Trash?"
        case "close_app": return "Quit \(command.target)?"
        case "sleep_display": return "Put display to sleep?"
        default: return "Run \(command.action)?"
        }
    }
}

// MARK: - 3. Free-Only Provider Registry (Inspired by providers/base.py & registry.py)
protocol NIRUAIProvider {
    var name: String { get }
    func generateJSON(systemPrompt: String, userPrompt: String, history: [NIRUMemoryTurn]) async throws -> String
}

struct OllamaFreeProvider: NIRUAIProvider {
    let name = "Local Ollama"
    let endpoint: String
    let model: String

    func generateJSON(systemPrompt: String, userPrompt: String, history: [NIRUMemoryTurn]) async throws -> String {
        let trimmed = endpoint.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmed)/api/chat") else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 25

        var messages: [[String: String]] = [["role": "system", "content": systemPrompt]]
        for turn in history.suffix(4) {
            messages.append(["role": turn.role, "content": turn.text])
        }
        messages.append(["role": "user", "content": userPrompt])

        let body: [String: Any] = [
            "model": model,
            "messages": messages,
            "stream": false,
            "format": "json"
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = json["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw URLError(.cannotParseResponse)
        }
        return content
    }
}

struct GeminiFreeProvider: NIRUAIProvider {
    let name = "Gemini Free"
    let apiKey: String
    let model: String

    private static let allowedFreeModels: Set<String> = [
        "gemini-3.5-flash-lite",
        "gemini-3.8-flash",
        "gemma-4-31b-it",
        "gemma-4-26b-a4b-it"
    ]

    func generateJSON(systemPrompt: String, userPrompt: String, history: [NIRUMemoryTurn]) async throws -> String {
        let safeModel = Self.allowedFreeModels.contains(model) ? model : "gemini-3.5-flash-lite"
        let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/\(safeModel):generateContent?key=\(apiKey)"
        guard let url = URL(string: endpoint) else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let combined = "\(systemPrompt)\n\n\(userPrompt)"
        let body: [String: Any] = [
            "contents": [["parts": [["text": combined]]]],
            "generationConfig": ["responseMimeType": "application/json"]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode == 429 {
            throw URLError(.resourceUnavailable)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.first?["text"] as? String else {
            throw URLError(.cannotParseResponse)
        }
        return text
    }
}

struct OpenRouterFreeProvider: NIRUAIProvider {
    let name = "OpenRouter Free"
    let apiKey: String
    let model: String

    func generateJSON(systemPrompt: String, userPrompt: String, history: [NIRUMemoryTurn]) async throws -> String {
        guard let url = URL(string: "https://openrouter.ai/api/v1/chat/completions") else { throw URLError(.badURL) }
        let safeModel = (model == "openrouter/free" || model.hasSuffix(":free")) ? model : "openrouter/free"

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("NIRU Dynamic Island", forHTTPHeaderField: "X-Title")
        request.timeoutInterval = 25

        var messages: [[String: String]] = [["role": "system", "content": systemPrompt]]
        for turn in history.suffix(4) {
            messages.append(["role": turn.role, "content": turn.text])
        }
        messages.append(["role": "user", "content": userPrompt])

        let body: [String: Any] = ["model": safeModel, "messages": messages]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode == 429 {
            throw URLError(.resourceUnavailable)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw URLError(.cannotParseResponse)
        }
        return content
    }
}

// MARK: - 4. Upgraded NIRU Agent Interface View (Drop-in Replacement for s2VoiceView)
struct NIRUAgentInterfaceView: View {
    @ObservedObject var voice: VoiceAssistantManager
    @ObservedObject var memory = NIRUMemoryStore.shared
    @ObservedObject var settings = IslandSettings.shared

    @Binding var draftPrompt: String
    @Binding var pendingConfirmation: PendingActionConfirmation?

    let accentColor: Color
    var onInteraction: () -> Void
    var onApproveAction: (AIActionCommand) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Top Status Strip: Active Free Engine + Memory Count
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(voice.isThinking ? Color.yellow : Color.green)
                        .frame(width: 6, height: 6)
                    Text(settings.aiProvider == "Local" ? "Ollama (\(settings.localAIModel))" : "\(settings.aiProvider) Free")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.08)))
                
                Spacer()
                
                if !memory.turns.isEmpty {
                    Button {
                        memory.clearHistory()
                        onInteraction()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "brain")
                                .font(.system(size: 9))
                            Text("\(memory.turns.count)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                        }
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .help("Clear Agent Memory")
                }
            }
            
            // Mic + Live Waveform
            HStack(spacing: 12) {
                ZStack {
                    if voice.isListening {
                        Circle()
                            .fill(accentColor.opacity(0.35))
                            .frame(width: 50, height: 50)
                            .blur(radius: 7)
                    }
                    
                    if voice.isThinking {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                            .frame(width: 38, height: 38)
                            .liquidGlassCard(cornerRadius: 19, isHighlighted: true, highlightColor: accentColor)
                    } else {
                        GlassCircleButton(
                            icon: voice.isListening ? "stop.fill" : "mic.fill",
                            size: 38,
                            iconSize: 14,
                            isActive: voice.isListening,
                            activeColor: accentColor
                        ) {
                            onInteraction()
                            voice.toggleListening()
                        }
                    }
                }
                
                VStack(alignment: .leading, spacing: 3) {
                    VoiceWaveformVisualizer(
                        levels: voice.levels,
                        isListening: voice.isListening,
                        accentColor: accentColor
                    )
                    Text(voice.statusText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(voice.isListening ? accentColor : .white.opacity(0.75))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            
            // Safety Confirmation Gate (for risky OS actions)
            if let pending = pendingConfirmation {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .foregroundStyle(.orange)
                        .font(.system(size: 13))
                    
                    Text(pending.summary)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    
                    Spacer()
                    
                    Button("Cancel") {
                        pendingConfirmation = nil
                        onInteraction()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    
                    Button("Confirm") {
                        let cmd = pending.command
                        pendingConfirmation = nil
                        onInteraction()
                        onApproveAction(cmd)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.orange))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .liquidGlassCard(cornerRadius: 11, isHighlighted: true, highlightColor: .orange)
            } else if !voice.replyText.isEmpty {
                ScrollView(.vertical, showsIndicators: false) {
                    Text(voice.replyText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.94))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 38)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .liquidGlassCard(cornerRadius: 11, highlightColor: accentColor)
            }
            
            // Quick Text Command Bar
            // Quick Text Command Bar
            HStack(spacing: 6) {
                TextField("Ask or command NIRU (Option+Space)...", text: $draftPrompt)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.white)
                    .onSubmit {
                        let submitted = draftPrompt
                        draftPrompt = ""
                        onInteraction()
                        voice.sendTextPrompt(submitted)
                    }
                
                // One-Tap Screen-Aware Vision OCR Button
                GlassCircleButton(icon: "eye.fill", size: 24, iconSize: 10, isActive: false, activeColor: accentColor) {
                    onInteraction()
                    let question = draftPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                    draftPrompt = ""
                    Task {
                        let screenText = await ScreenVisionHelper.captureScreenText()
                        let prompt = question.isEmpty ? "Summarize what is on my screen." : question
                        voice.sendTextPrompt("\(prompt)\n\nScreen Text:\n\(screenText)")
                    }
                }
                .help("Read Screen with Vision OCR (Free)")
                
                GlassCircleButton(icon: "arrow.up", size: 24, iconSize: 10, isActive: !draftPrompt.isEmpty, activeColor: accentColor) {
                    let submitted = draftPrompt
                    draftPrompt = ""
                    onInteraction()
                    voice.sendTextPrompt(submitted)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .liquidGlassCard(cornerRadius: 11, highlightColor: accentColor)
        }
        .padding(12)
        .frame(maxHeight: .infinity)
        .liquidGlassCard(isHighlighted: voice.isListening, highlightColor: accentColor)
    }
}
