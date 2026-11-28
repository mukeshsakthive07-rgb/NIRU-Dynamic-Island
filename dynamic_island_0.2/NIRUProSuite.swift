import AppKit
import AudioToolbox
import AVFoundation
import Combine
import CoreAudio
import CoreGraphics
import CoreWLAN
import QuickLookUI
import SwiftUI
import UniformTypeIdentifiers
import Vision

// MARK: - 1. Alert Priority Queue (Prevents Back-to-Back Alerts Overwriting)
@MainActor
final class NotchAlertQueue {
    static let shared = NotchAlertQueue()

    private struct QueuedAlert {
        let alert: NotchAlert
        let duration: Double
    }

    private var queue: [QueuedAlert] = []
    private var isDisplaying = false

    func enqueue(_ alert: NotchAlert, duration: Double, present: @escaping (NotchAlert, Double) -> Void) {
        queue.append(QueuedAlert(alert: alert, duration: duration))
        drain(present: present)
    }

    private func drain(present: @escaping (NotchAlert, Double) -> Void) {
        guard !isDisplaying, !queue.isEmpty else { return }
        isDisplaying = true
        let next = queue.removeFirst()
        present(next.alert, next.duration)

        Task {
            try? await Task.sleep(nanoseconds: UInt64((next.duration + 0.25) * 1_000_000_000))
            await MainActor.run {
                self.isDisplaying = false
                self.drain(present: present)
            }
        }
    }
}

// MARK: - 2. Clipboard History & Native AirDrop Helper
struct ClipboardEntry: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let date: Date
}

@MainActor
final class ClipboardHistoryManager: ObservableObject {
    static let shared = ClipboardHistoryManager()
    @Published var entries: [ClipboardEntry] = []

    private var timer: Timer?
    private var lastChangeCount = NSPasteboard.general.changeCount
    private let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    private init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.poll()
            }
        }
    }

    deinit { }

    func cleanup() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount

        if let types = pb.types, types.contains(concealedType) { return }
        guard let str = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !str.isEmpty else { return }

        entries.removeAll { $0.text == str }
        entries.insert(ClipboardEntry(text: str, date: Date()), at: 0)
        if entries.count > 15 {
            entries = Array(entries.prefix(15))
        }
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func clear() {
        entries.removeAll()
    }
}

enum AirDropHelper {
    /// Opens the native macOS AirDrop sheet directly for the given file URLs
    static func share(_ urls: [URL]) {
        guard !urls.isEmpty,
              let service = NSSharingService(named: .sendViaAirDrop) else { return }
        service.perform(withItems: urls)
    }
}

// MARK: - 2b. Staged File Shelf & Liquid Glass AirDrop Tray
struct NIRUStagedFile: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let name: String
    let sizeText: String
    let icon: NSImage

    init(url: URL) {
        self.url = url
        self.name = url.lastPathComponent
        self.icon = NSWorkspace.shared.icon(forFile: url.path)

        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        self.sizeText = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(url)
    }

    static func == (lhs: NIRUStagedFile, rhs: NIRUStagedFile) -> Bool {
        lhs.id == rhs.id && lhs.url == rhs.url
    }
}

@MainActor
final class NIRUFileShelfManager: ObservableObject {
    @Published var stagedFiles: [NIRUStagedFile] = []
    @Published var isTargeted: Bool = false

    func addFiles(from urls: [URL]) {
        for url in urls where url.isFileURL {
            guard !stagedFiles.contains(where: { $0.url == url }) else { continue }
            stagedFiles.insert(NIRUStagedFile(url: url), at: 0)
        }
    }

    func removeFile(_ item: NIRUStagedFile) {
        stagedFiles.removeAll { $0.id == item.id }
    }

    func clearAll() {
        stagedFiles.removeAll()
    }

    func sendAllViaAirDrop() {
        let urls = stagedFiles.map(\.url)
        guard !urls.isEmpty else { return }
        sendViaAirDrop(urls: urls)
    }

    func sendViaAirDrop(urls: [URL]) {
        guard !urls.isEmpty,
              let service = NSSharingService(named: .sendViaAirDrop) else { return }
        if service.canPerform(withItems: urls) {
            service.perform(withItems: urls)
        }
    }

    func handleDrop(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                var resolvedURL: URL?
                if let data = item as? Data {
                    resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolvedURL = url
                }
                if let finalURL = resolvedURL {
                    Task { @MainActor in
                        self.addFiles(from: [finalURL])
                    }
                }
            }
        }
        return accepted
    }
}

struct NIRUAirDropShelfView: View {
    @ObservedObject var shelf: NIRUFileShelfManager
    let theme: NIRUTheme
    var onClose: () -> Void
    var onInteraction: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            // Header
            HStack(spacing: 6) {
                Image(systemName: "paperplane.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.accent)

                Text("AirDrop Shelf")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)

                if !shelf.stagedFiles.isEmpty {
                    Text("\(shelf.stagedFiles.count)")
                        .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(theme.accent.opacity(0.24)))
                        .foregroundStyle(.white)
                }

                Spacer()

                if !shelf.stagedFiles.isEmpty {
                    Button {
                        onInteraction()
                        shelf.sendAllViaAirDrop()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 8.5, weight: .bold))
                            Text("AirDrop All")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(theme.accent.opacity(0.32)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 0.7))
                        .foregroundStyle(.white)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        onInteraction()
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            shelf.clearAll()
                        }
                    } label: {
                        Text("Clear")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.6))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    onInteraction()
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                        .foregroundStyle(.white.opacity(0.8))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }

            // Drop Zone or Staged File Strip
            if shelf.stagedFiles.isEmpty {
                VStack(spacing: 5) {
                    Image(systemName: "arrow.down.doc.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(shelf.isTargeted ? theme.accent : .white.opacity(0.55))

                    Text("Drag files here to stage or AirDrop")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(
                            shelf.isTargeted ? theme.accent : Color.white.opacity(0.18),
                            style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])
                        )
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(shelf.isTargeted ? theme.accent.opacity(0.14) : Color.white.opacity(0.03))
                        )
                )
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(shelf.stagedFiles) { item in
                            stagedFileCard(item)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(10)
        .niruLiquidGlass(theme: theme, radius: 15)
        .onDrop(of: [UTType.fileURL], isTargeted: $shelf.isTargeted) { providers in
            onInteraction()
            return shelf.handleDrop(providers: providers)
        }
    }

    private func stagedFileCard(_ item: NIRUStagedFile) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top) {
                Image(nsImage: item.icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)

                Spacer(minLength: 4)

                Button {
                    onInteraction()
                    shelf.sendViaAirDrop(urls: [item.url])
                } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(theme.accent.opacity(0.28)))
                        .foregroundStyle(.white)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("AirDrop file")

                Button {
                    onInteraction()
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        shelf.removeFile(item)
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                        .foregroundStyle(.white.opacity(0.7))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Remove from shelf")
            }

            Text(item.name)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)

            Text(item.sizeText)
                .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
        }
        .padding(8)
        .frame(width: 122, height: 74)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.white.opacity(0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 0.7)
                )
        )
        // Drag staged files OUT of the notch into any macOS app
        .onDrag {
            NSItemProvider(contentsOf: item.url) ?? NSItemProvider(object: item.url as NSURL)
        }
        .contextMenu {
            Button("AirDrop...") {
                shelf.sendViaAirDrop(urls: [item.url])
            }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.path, forType: .string)
            }
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
            Button("Quick Look") {
                NSWorkspace.shared.open(item.url)
            }
            Divider()
            Button("Remove from Shelf", role: .destructive) {
                shelf.removeFile(item)
            }
        }
    }
}

// MARK: - 3. Live Webcam Mirror (Quick Pre-Call Camera Check)
struct WebcamMirrorView: NSViewRepresentable {
    var isRunning: Bool = true

    final class Coordinator {
        let session = AVCaptureSession()
        var previewLayer: AVCaptureVideoPreviewLayer?
        private let sessionQueue = DispatchQueue(label: "niru.camera.session.queue")
        private var isConfigured = false

        func configureIfNeeded() {
            guard !isConfigured else { return }
            isConfigured = true

            sessionQueue.async { [weak self] in
                guard let self else { return }
                self.session.beginConfiguration()
                self.session.sessionPreset = .medium

                // KEEP ONLY VIDEO — NEVER ADD .audio HERE
                if let videoDevice = AVCaptureDevice.default(for: .video),
                   let videoInput = try? AVCaptureDeviceInput(device: videoDevice),
                   self.session.canAddInput(videoInput) {
                    self.session.addInput(videoInput)
                }
                self.session.commitConfiguration()
            }
        }

        func setRunning(_ shouldRun: Bool) {
            configureIfNeeded()
            sessionQueue.async { [weak self] in
                guard let self else { return }
                if shouldRun {
                    if !self.session.isRunning {
                        self.session.startRunning()
                    }
                } else {
                    if self.session.isRunning {
                        self.session.stopRunning()
                    }
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true

        let preview = AVCaptureVideoPreviewLayer(session: context.coordinator.session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        preview.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]

        view.layer?.addSublayer(preview)
        context.coordinator.previewLayer = preview
        context.coordinator.setRunning(isRunning)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.previewLayer?.frame = nsView.bounds
        context.coordinator.setRunning(isRunning)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.setRunning(false)
    }
}
final class CameraPreviewNSView: NSView {
    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setupCamera()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        session.stopRunning()
    }

    private func setupCamera() {
        // KEEP ONLY VIDEO — NEVER ADD .audio HERE
        guard let videoDevice = AVCaptureDevice.default(for: .video),
              let videoInput = try? AVCaptureDeviceInput(device: videoDevice),
              session.canAddInput(videoInput) else { return }

        session.sessionPreset = .medium
        session.addInput(videoInput)

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        self.layer?.addSublayer(layer)
        self.previewLayer = layer

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.session.startRunning()
        }
    }

    override func layout() {
        super.layout()
        previewLayer?.frame = bounds
    }
}

// MARK: - 4. Quick Scratchpad (Syncs to Book Studio)
@MainActor
final class QuickScratchpadStore: ObservableObject {
    static let shared = QuickScratchpadStore()
    @Published var text: String {
        didSet { UserDefaults.standard.set(text, forKey: "niru_scratchpad_text") }
    }

    private init() {
        text = UserDefaults.standard.string(forKey: "niru_scratchpad_text") ?? ""
    }

    func sendToBookStudio() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let studio = WritingStudioManager.shared
        let chapter = BookChapter(title: "Scratchpad Note", category: .body, content: trimmed)
        studio.project.chapters.append(chapter)
        studio.selectedChapterID = chapter.id
        text = ""
        AppDelegate.shared?.openBookStudio()
    }
}

// MARK: - 5. One-Click Theme Presets
enum NIRUThemePreset: String, CaseIterable, Identifiable {
    case niruStudio = "NIRU Studio (Black · Blue · Purple)"
    case cyberCyan = "Cyber Cyan"
    case deepFocusAmber = "Deep Focus Amber"
    case minimalStealth = "Minimal Stealth"

    var id: String { rawValue }

    @MainActor
    func apply() {
        let s = IslandSettings.shared
        switch self {
        case .niruStudio:
            s.accentColorName = "Purple"
            s.usePerTabColors = true
            s.glassTintOpacity = 0.52
            s.glassBloomIntensity = 0.40
            s.glassRimOpacity = 0.38
            s.showBorderGlow = true
            s.glowLineWidth = 2.8
            s.glowBlurRadius = 6.0
        case .cyberCyan:
            s.accentColorName = "Cyan"
            s.usePerTabColors = false
            s.glassTintOpacity = 0.44
            s.glassBloomIntensity = 0.45
            s.glassRimOpacity = 0.42
            s.showBorderGlow = true
            s.glowLineWidth = 3.0
            s.glowBlurRadius = 7.5
        case .deepFocusAmber:
            s.accentColorName = "Orange"
            s.usePerTabColors = false
            s.glassTintOpacity = 0.58
            s.glassBloomIntensity = 0.30
            s.glassRimOpacity = 0.30
            s.showBorderGlow = true
            s.glowLineWidth = 2.2
            s.glowBlurRadius = 5.0
        case .minimalStealth:
            s.accentColorName = "Blue"
            s.usePerTabColors = false
            s.glassTintOpacity = 0.72
            s.glassBloomIntensity = 0.12
            s.glassRimOpacity = 0.18
            s.showBorderGlow = false
        }
    }
}

// MARK: - 6. Screen-Aware AI (Silent Capture + On-Device Apple Vision OCR)
enum ScreenVisionHelper {
    /// Captures the screen silently and extracts all visible text on-device using Apple Vision (100% Free & Offline)
    static func captureScreenText() async -> String {
        let tempPath = "/tmp/niru_vision_capture.jpg"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-t", "jpg", tempPath]

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return ""
        }

        defer { try? FileManager.default.removeItem(atPath: tempPath) }
        guard let image = NSImage(contentsOfFile: tempPath),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return ""
        }

        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { req, _ in
                let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                let joined = lines.joined(separator: "\n")
                continuation.resume(returning: String(joined.prefix(1500)))
            }
            request.recognitionLevel = .fast
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try? handler.perform([request])
        }
    }
}

// MARK: - 7. Pro Utilities Strip (Mirror + Scratchpad + Clipboard History)
struct NIRUProDrawerView: View {
    @ObservedObject private var clipboard = ClipboardHistoryManager.shared
    @ObservedObject private var scratchpad = QuickScratchpadStore.shared
    @State private var activeTool: Int = 0 // 0 = Clipboard, 1 = Scratchpad, 2 = Mirror
    var isIslandActive: Bool = true

    let accentColor: Color
    var onInteraction: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Picker("Tool", selection: $activeTool) {
                Text("Clipboard").tag(0)
                Text("Scratchpad").tag(1)
                Text("Mirror").tag(2)
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            if activeTool == 0 {
                if clipboard.entries.isEmpty {
                    Text("Copy text anywhere to build history")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 5) {
                            ForEach(clipboard.entries.prefix(6)) { entry in
                                Button {
                                    clipboard.copy(entry.text)
                                    onInteraction()
                                } label: {
                                    HStack {
                                        Text(entry.text)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.white.opacity(0.9))
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: "doc.on.doc")
                                            .font(.system(size: 9))
                                            .foregroundStyle(accentColor)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            } else if activeTool == 1 {
                VStack(spacing: 6) {
                    TextEditor(text: $scratchpad.text)
                        .font(.system(size: 11))
                        .scrollContentBackground(.hidden)
                        .foregroundStyle(.white)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))

                    HStack {
                        Spacer()
                        Button("Send to Book Studio") {
                            onInteraction()
                            scratchpad.sendToBookStudio()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.orange)
                    }
                }
            } else {
                WebcamMirrorView(isRunning: isIslandActive && activeTool == 2)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}
// MARK: - 8. Redesigned 3-Column Home Dashboard (Keeps Existing Top Bar Untouched)
struct NIRUHomeBentoView: View {
    let cpuPercent: Double
    let ramPercent: Double
    let batteryPercent: Double
    let trackTitle: String
    let artistName: String
    let artworkURL: String?
    let isPlaying: Bool
    let isIslandActive: Bool
    let stashedFiles: [URL]
    var stagedFileCount: Int = 0
    var theme: NIRUTheme = .obsidian
    let accentColor: Color

    var onPlayPause: () -> Void
    var onPrevious: () -> Void
    var onNext: () -> Void
    var onInteraction: () -> Void
    var onToggleClipboard: (() -> Void)? = nil
    var onOpenAirDrop: (() -> Void)? = nil
    var onDropProviders: (([NSItemProvider]) -> Bool)? = nil

    @ObservedObject private var clipboard = ClipboardHistoryManager.shared
    @State private var showClipboardOverlay: Bool = false
    @State private var isCameraLive: Bool = true
    @State private var userForcedOff: Bool = false
    @State private var cameraZoom: CGFloat = 1.0
    @GestureState private var pinchScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @GestureState private var dragTranslation: CGSize = .zero

    private let bentoSpring = Animation.spring(response: 0.28, dampingFraction: 0.82)

    init(
        cpuPercent: Double,
        ramPercent: Double,
        batteryPercent: Double,
        trackTitle: String,
        artistName: String,
        artworkURL: String? = nil,
        isPlaying: Bool,
        isIslandActive: Bool,
        stashedFiles: [URL] = [],
        stagedFileCount: Int? = nil,
        theme: NIRUTheme = .obsidian,
        accentColor: Color,
        onPlayPause: @escaping () -> Void,
        onPrevious: @escaping () -> Void,
        onNext: @escaping () -> Void,
        onInteraction: @escaping () -> Void,
        onToggleClipboard: (() -> Void)? = nil,
        onOpenAirDrop: (() -> Void)? = nil,
        onDropProviders: (([NSItemProvider]) -> Bool)? = nil
    ) {
        self.cpuPercent = cpuPercent
        self.ramPercent = ramPercent
        self.batteryPercent = batteryPercent
        self.trackTitle = trackTitle
        self.artistName = artistName
        self.artworkURL = artworkURL
        self.isPlaying = isPlaying
        self.isIslandActive = isIslandActive
        self.stashedFiles = stashedFiles
        self.stagedFileCount = stagedFileCount ?? stashedFiles.count
        self.theme = theme
        self.accentColor = accentColor
        self.onPlayPause = onPlayPause
        self.onPrevious = onPrevious
        self.onNext = onNext
        self.onInteraction = onInteraction
        self.onToggleClipboard = onToggleClipboard
        self.onOpenAirDrop = onOpenAirDrop
        self.onDropProviders = onDropProviders
    }

    init(
        cpuUsage: String,
        ramUsage: String,
        batteryLevel: String,
        trackTitle: String,
        artistName: String,
        isPlaying: Bool,
        isIslandActive: Bool,
        stagedFileCount: Int = 0,
        accentColor: Color,
        onToggleClipboard: @escaping () -> Void,
        onOpenAirDrop: @escaping () -> Void,
        onPreviousTrack: @escaping () -> Void,
        onTogglePlayPause: @escaping () -> Void,
        onNextTrack: @escaping () -> Void,
        onInteraction: @escaping () -> Void,
        onDropProviders: (([NSItemProvider]) -> Bool)? = nil
    ) {
        func parse(_ s: String) -> Double {
            let digits = s.filter { "0123456789.".contains($0) }
            return Double(digits) ?? 0.0
        }
        self.cpuPercent = parse(cpuUsage)
        self.ramPercent = parse(ramUsage)
        self.batteryPercent = parse(batteryLevel)
        self.trackTitle = trackTitle
        self.artistName = artistName
        self.artworkURL = nil
        self.isPlaying = isPlaying
        self.isIslandActive = isIslandActive
        self.stashedFiles = []
        self.stagedFileCount = stagedFileCount
        self.accentColor = accentColor
        self.onPlayPause = onTogglePlayPause
        self.onPrevious = onPreviousTrack
        self.onNext = onNextTrack
        self.onInteraction = onInteraction
        self.onToggleClipboard = onToggleClipboard
        self.onOpenAirDrop = onOpenAirDrop
        self.onDropProviders = onDropProviders
    }

    private var shouldRunCamera: Bool {
        isCameraLive && isIslandActive
    }

    private var effectiveCameraZoom: CGFloat {
        min(max(cameraZoom * pinchScale, 1.0), 3.0)
    }

    private var hasActiveTrack: Bool {
        let cleanTitle = trackTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return !cleanTitle.isEmpty && cleanTitle.lowercased() != "not playing"
    }

    var body: some View {
        ZStack {
            // Subtle ambient Liquid Glass wash (Blue + Purple + Warm Wood undertone)
            RadialGradient(
                colors: [
                    accentColor.opacity(0.14),
                    Color(red: 0.16, green: 0.24, blue: 0.58).opacity(0.11),
                    Color(red: 0.34, green: 0.15, blue: 0.54).opacity(0.10),
                    Color(red: 0.26, green: 0.16, blue: 0.10).opacity(0.06),
                    Color.clear
                ],
                center: .center,
                startRadius: 10,
                endRadius: 240
            )
            .allowsHitTesting(false)

            HStack(spacing: 10) {
                // Column 1: Compact System Vitals & Quick Actions
                systemVitalsColumn
                    .frame(width: 146)
                    .frame(maxHeight: .infinity)

                // Column 2: Hero Camera Mirror Card (Wider Focus)
                liveCameraColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Column 3: Now Playing Card with Live Waveform
                nowPlayingColumn
                    .frame(width: 162)
                    .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .onAppear {
            syncCameraWithVisibility(isVisible: isIslandActive)
        }
        .onDisappear {
            isCameraLive = false
        }
        .onChange(of: isIslandActive) { _, active in
            withAnimation(bentoSpring) {
                if !active {
                    isCameraLive = false
                    panOffset = .zero
                } else if !userForcedOff {
                    isCameraLive = true
                }
            }
        }
    }

    private func syncCameraWithVisibility(isVisible: Bool) {
        if !isVisible {
            isCameraLive = false
        } else if !userForcedOff {
            isCameraLive = true
        }
    }

    // MARK: - 1. System Vitals & Quick Tools Card
    private var systemVitalsColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("System", systemImage: "cpu")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .labelStyle(.titleOnly)

                Spacer()

                if showClipboardOverlay {
                    Button {
                        onInteraction()
                        withAnimation(bentoSpring) {
                            showClipboardOverlay = false
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(width: 20, height: 20)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Close Clipboard")
                } else {
                    statusPill(
                        text: cpuPercent > 85 ? "HIGH" : "READY",
                        color: cpuPercent > 85 ? .orange : .cyan,
                        isActive: true
                    )
                }
            }

            if showClipboardOverlay {
                clipboardOverlay
            } else {
                // Vitals Bars
                VStack(spacing: 6) {
                    vitalRow(label: "CPU", valueText: "\(Int(round(min(max(cpuPercent, 0), 100))))%", fraction: min(max(cpuPercent / 100.0, 0.04), 1.0), tint: .cyan)
                    vitalRow(label: "RAM", valueText: "\(Int(round(min(max(ramPercent, 0), 100))))%", fraction: min(max(ramPercent / 100.0, 0.04), 1.0), tint: Color(red: 0.52, green: 0.48, blue: 1.0))
                    vitalRow(label: "Battery", valueText: "\(Int(round(min(max(batteryPercent, 0), 100))))%", fraction: min(max(batteryPercent / 100.0, 0.04), 1.0), tint: batteryTint(batteryPercent))
                }

                Spacer(minLength: 0)

                // Full-label Quick Action Pills (No truncation)
                HStack(spacing: 6) {
                    quickActionPill(icon: "doc.on.clipboard", title: "Clip") {
                        onInteraction()
                        if let onToggleClipboard {
                            onToggleClipboard()
                        } else {
                            withAnimation(bentoSpring) {
                                showClipboardOverlay = true
                            }
                        }
                    }

                    quickActionPill(
                        icon: "paperplane.fill",
                        title: "Drop",
                        badgeCount: stagedFileCount
                    ) {
                        onInteraction()
                        if let onOpenAirDrop {
                            onOpenAirDrop()
                        } else {
                            AirDropHelper.share(stashedFiles)
                        }
                    }
                    .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
                        onInteraction()
                        onOpenAirDrop?()
                        return onDropProviders?(providers) ?? true
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .niruLiquidGlass(accent: accentColor, radius: 15, theme: theme)
    }

    private func vitalRow(label: String, valueText: String, fraction: Double, tint: Color) -> some View {
        VStack(spacing: 2.5) {
            HStack {
                Text(label)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.62))
                Spacer()
                Text(valueText)
                    .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.92))
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.11))
                    Capsule()
                        .fill(tint.opacity(0.85))
                        .frame(width: max(4, geo.size.width * fraction))
                }
            }
            .frame(height: 3.5)
        }
    }

    private func quickActionPill(
        icon: String,
        title: String,
        badgeCount: Int = 0,
        action: @escaping () -> Void
    ) -> some View {
        let hasBadge = badgeCount > 0

        return Button(action: action) {
            HStack(spacing: 3.5) {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(hasBadge ? accentColor : .white.opacity(0.85))

                Text(title)
                    .font(.system(size: 9.5, weight: .semibold))
                    .lineLimit(1)

                if hasBadge {
                    Text("\(badgeCount)")
                        .font(.system(size: 8, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(accentColor.opacity(0.35)))
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5.5)
            .padding(.horizontal, 4)
            .background(
                Capsule()
                    .fill(hasBadge ? accentColor.opacity(0.18) : Color.white.opacity(0.10))
            )
            .overlay(
                Capsule()
                    .stroke(hasBadge ? accentColor.opacity(0.45) : Color.white.opacity(0.16), lineWidth: 0.7)
            )
            .foregroundStyle(.white.opacity(0.92))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.25, dampingFraction: 0.82), value: badgeCount)
    }

    private var clipboardOverlay: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 5) {
                if clipboard.entries.isEmpty {
                    Text("No copied items yet")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.top, 16)
                } else {
                    ForEach(clipboard.entries.prefix(5)) { entry in
                        NIRUClipboardRow(text: entry.text, accentColor: accentColor) {
                            clipboard.copy(entry.text)
                            onInteraction()
                        }
                    }
                }
            }
        }
    }

    // MARK: - 2. Hero Live Camera Mirror Card
    private var liveCameraColumn: some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                Text("Mirror")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))

                Spacer()

                Button {
                    onInteraction()
                    withAnimation(bentoSpring) {
                        if shouldRunCamera {
                            isCameraLive = false
                            userForcedOff = true
                            panOffset = .zero
                        } else {
                            userForcedOff = false
                            isCameraLive = true
                        }
                    }
                } label: {
                    statusPill(
                        text: shouldRunCamera ? "LIVE" : "OFF",
                        color: shouldRunCamera ? .green : .gray,
                        isActive: shouldRunCamera
                    )
                }
                .buttonStyle(.plain)
            }

            GeometryReader { geo in
                let activeOffset = clampedOffset(
                    CGSize(
                        width: panOffset.width + dragTranslation.width,
                        height: panOffset.height + dragTranslation.height
                    ),
                    in: geo.size,
                    zoom: effectiveCameraZoom
                )

                ZStack(alignment: .bottom) {
                    if shouldRunCamera {
                        WebcamMirrorView(isRunning: shouldRunCamera)
                            .scaleEffect(effectiveCameraZoom, anchor: .center)
                            .offset(activeOffset)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()

                        // Floating Glass Zoom Pill Overlaid at Bottom
                        HStack(spacing: 8) {
                            Button {
                                onInteraction()
                                withAnimation(bentoSpring) {
                                    cameraZoom = max(1.0, cameraZoom - 0.25)
                                    panOffset = clampedOffset(panOffset, in: geo.size, zoom: cameraZoom)
                                }
                            } label: {
                                Image(systemName: "minus")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .frame(width: 18, height: 18)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)

                            Text(String(format: "%.1fx", effectiveCameraZoom))
                                .font(.system(size: 9, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.9))

                            Button {
                                onInteraction()
                                withAnimation(bentoSpring) {
                                    cameraZoom = min(3.0, cameraZoom + 0.25)
                                }
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .frame(width: 18, height: 18)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.7))
                        .foregroundStyle(.white)
                        .padding(.bottom, 6)
                    } else {
                        Button {
                            onInteraction()
                            userForcedOff = false
                            withAnimation(bentoSpring) {
                                isCameraLive = true
                            }
                        } label: {
                            VStack(spacing: 5) {
                                Image(systemName: "video.slash.fill")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.5))
                                Text("Camera Paused")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(Color.black.opacity(0.45))
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
                )
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    onInteraction()
                    withAnimation(bentoSpring) {
                        cameraZoom = 1.0
                        panOffset = .zero
                    }
                }
                .gesture(cameraDragGesture(in: geo.size))
                .simultaneousGesture(cameraPinchGesture)
            }
            .onChange(of: effectiveCameraZoom) { _, newZoom in
                if newZoom <= 1.01 {
                    panOffset = .zero
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .niruLiquidGlass(accent: accentColor, radius: 15, theme: theme)
    }

    private func cameraDragGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .updating($dragTranslation) { value, state, _ in
                guard effectiveCameraZoom > 1.01 else {
                    state = .zero
                    return
                }
                state = value.translation
            }
            .onChanged { _ in
                if effectiveCameraZoom > 1.01 {
                    onInteraction()
                }
            }
            .onEnded { value in
                guard effectiveCameraZoom > 1.01 else {
                    panOffset = .zero
                    return
                }
                onInteraction()
                let combined = CGSize(
                    width: panOffset.width + value.translation.width,
                    height: panOffset.height + value.translation.height
                )
                withAnimation(bentoSpring) {
                    panOffset = clampedOffset(combined, in: size, zoom: effectiveCameraZoom)
                }
            }
    }

    private var cameraPinchGesture: some Gesture {
        MagnificationGesture()
            .updating($pinchScale) { value, state, _ in
                state = value
            }
            .onChanged { _ in
                onInteraction()
            }
            .onEnded { value in
                onInteraction()
                let updated = ((cameraZoom * value) / 0.25).rounded() * 0.25
                withAnimation(bentoSpring) {
                    cameraZoom = min(max(updated, 1.0), 3.0)
                }
            }
    }
    // MARK: - 3. Music & Live Waveform Card
    private var nowPlayingColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Music")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))

                Spacer()

                statusPill(
                    text: isPlaying ? "PLAY" : (hasActiveTrack ? "PAUSED" : "IDLE"),
                    color: isPlaying ? Color(red: 0.35, green: 0.75, blue: 1.0) : .gray,
                    isActive: isPlaying
                )
            }

            // Artwork Tile + Track Metadata
            HStack(spacing: 8) {
                if let urlString = artworkURL, !urlString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    NIRUArtworkThumbnail(urlString: urlString, isPlaying: isPlaying)
                        .frame(width: 34, height: 34)
                        .shadow(color: isPlaying ? accentColor.opacity(0.45) : .clear, radius: 6)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.25, green: 0.45, blue: 0.95),
                                        Color(red: 0.58, green: 0.28, blue: 0.92)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        Image(systemName: isPlaying ? "waveform" : "music.note")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 34, height: 34)
                    .shadow(color: isPlaying ? accentColor.opacity(0.45) : .clear, radius: 6)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(hasActiveTrack ? trackTitle : "Not Playing")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(hasActiveTrack && !artistName.isEmpty ? artistName : "Spotify • Apple Music")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.58))
                        .lineLimit(1)
                }
            }

            // Reactive Waveform Bars (Fills middle space without progress bar or timestamps)
            NIRUHomeWaveformStrip(isPlaying: isPlaying, accentColor: accentColor)
                .frame(height: 16)

            Spacer(minLength: 0)

            // Transport Buttons
            HStack(spacing: 10) {
                Button {
                    onInteraction()
                    onPrevious()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(width: 28, height: 26)
                        .background(Circle().fill(Color.white.opacity(0.09)))
                        .foregroundStyle(.white.opacity(0.85))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)

                Button {
                    onInteraction()
                    onPlayPause()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 11.5, weight: .bold))
                        .frame(width: 34, height: 28)
                        .background(Capsule().fill(accentColor.opacity(0.42)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.28), lineWidth: 0.8))
                        .foregroundStyle(.white)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    onInteraction()
                    onNext()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(width: 28, height: 26)
                        .background(Circle().fill(Color.white.opacity(0.09)))
                        .foregroundStyle(.white.opacity(0.85))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .niruLiquidGlass(accent: accentColor, radius: 15, theme: theme)
    }

    // MARK: - Helpers
    private func statusPill(text: String, color: Color, isActive: Bool) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(isActive ? color : Color.white.opacity(0.35))
                .frame(width: 5, height: 5)
            Text(text)
                .font(.system(size: 8.5, weight: .bold))
                .tracking(0.5)
        }
        .padding(.horizontal, 6.5)
        .padding(.vertical, 2.5)
        .background(Capsule().fill(isActive ? color.opacity(0.20) : Color.white.opacity(0.08)))
        .overlay(Capsule().stroke(isActive ? color.opacity(0.42) : Color.white.opacity(0.12), lineWidth: 0.6))
        .foregroundStyle(isActive ? .white : .white.opacity(0.55))
    }

    private func clampedOffset(_ raw: CGSize, in size: CGSize, zoom: CGFloat) -> CGSize {
        guard zoom > 1.01 else { return .zero }
        let maxX = max(0, (size.width * (zoom - 1.0)) / 2.0)
        let maxY = max(0, (size.height * (zoom - 1.0)) / 2.0)
        return CGSize(
            width: min(max(raw.width, -maxX), maxX),
            height: min(max(raw.height, -maxY), maxY)
        )
    }

    private func batteryTint(_ percent: Double) -> Color {
        if percent <= 20 { return .orange }
        if percent <= 40 { return .yellow }
        return .green
    }
}

// MARK: - Live Reactive Audio Waveform Strip
struct NIRUHomeWaveformStrip: View {
    let isPlaying: Bool
    let accentColor: Color
    private let baseHeights: [CGFloat] = [0.35, 0.75, 0.50, 0.95, 0.65, 0.85, 0.40, 0.90, 0.60, 0.78, 0.45, 0.70]

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.14, paused: !isPlaying)) { timeline in
            let phase = timeline.date.timeIntervalSinceReferenceDate * 5.0
            HStack(spacing: 3) {
                ForEach(0..<baseHeights.count, id: \.self) { index in
                    let wave = isPlaying
                        ? abs(sin(phase + Double(index) * 0.65)) * 0.65 + 0.35
                        : 0.22
                    let heightFactor = isPlaying ? min(1.0, baseHeights[index] * wave + 0.2) : 0.22

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.85), accentColor],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: max(3.5, 16 * heightFactor))
                        .animation(.easeInOut(duration: 0.16), value: isPlaying)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Bento UI Helpers (Pills, Actions, Buttons)
struct NIRUStatusPill: View {
    let title: String
    var icon: String? = nil
    var tint: Color
    var isActive: Bool = true
    var showDot: Bool = true

    var body: some View {
        HStack(spacing: 3.5) {
            if showDot {
                Circle()
                    .fill(tint)
                    .frame(width: 4.5, height: 4.5)
            }
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 8, weight: .bold))
            }
            Text(title)
                .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                .tracking(0.5)
        }
        .foregroundStyle(tint.opacity(0.95))
        .padding(.horizontal, 6.5)
        .padding(.vertical, 2.5)
        .background(
            Capsule()
                .fill(tint.opacity(isActive ? 0.18 : 0.08))
        )
        .overlay(
            Capsule()
                .stroke(
                    LinearGradient(
                        colors: [
                            tint.opacity(isActive ? 0.38 : 0.18),
                            tint.opacity(isActive ? 0.18 : 0.06)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
        )
    }
}

private struct NIRUQuickActionPill: View {
    let icon: String
    let label: String
    var accentColor: Color
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isHovered ? accentColor : .white.opacity(0.85))
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(isHovered ? 0.95 : 0.75))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(isHovered ? 0.14 : 0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isHovered ? 0.35 : 0.16),
                                isHovered ? accentColor.opacity(0.35) : Color.white.opacity(0.05)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct NIRUTransportButton: View {
    let icon: String
    let size: CGFloat
    let isPrimary: Bool
    let accentColor: Color
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(
                        isPrimary
                            ? (isHovered ? accentColor.opacity(0.48) : accentColor.opacity(0.32))
                            : (isHovered ? Color.white.opacity(0.18) : Color.white.opacity(0.10))
                    )
                    .overlay(
                        Circle()
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        isPrimary
                                            ? (isHovered ? Color.white.opacity(0.50) : Color.white.opacity(0.32))
                                            : (isHovered ? Color.white.opacity(0.30) : Color.white.opacity(0.14)),
                                        Color.white.opacity(0.06)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.8
                            )
                    )
                    .frame(width: isPrimary ? 34 : 28, height: isPrimary ? 34 : 28)

                Image(systemName: icon)
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .contentShape(Circle())
            .scaleEffect(isHovered ? 1.05 : 1.0)
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct NIRUClipboardRow: View {
    let text: String
    let accentColor: Color
    let onCopy: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: onCopy) {
            HStack(spacing: 6) {
                Text(text)
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(.white.opacity(isHovered ? 1.0 : 0.88))
                    .lineLimit(1)
                Spacer()
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 9))
                    .foregroundStyle(isHovered ? accentColor : .white.opacity(0.5))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.white.opacity(isHovered ? 0.14 : 0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isHovered ? 0.28 : 0.10),
                                Color.white.opacity(0.04)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct NIRUArtworkThumbnail: View {
    let urlString: String?
    let isPlaying: Bool

    private var resolvedURL: URL? {
        guard let raw = urlString?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if raw.hasPrefix("/") {
            return URL(fileURLWithPath: raw)
        }
        return URL(string: raw)
    }

    var body: some View {
        Group {
            if let url = resolvedURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    case .empty, .failure:
                        fallbackArt
                    @unknown default:
                        fallbackArt
                    }
                }
            } else {
                fallbackArt
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            isPlaying ? Color.white.opacity(0.35) : Color.white.opacity(0.18),
                            Color.white.opacity(0.06)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
        )
    }

    private var fallbackArt: some View {
        ZStack {
            LinearGradient(
                colors: [Color.blue.opacity(0.55), Color.purple.opacity(0.55)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: isPlaying ? "waveform" : "music.note")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
        }
    }
}
private struct NIRUWaveformVisualizer: View {
    let isPlaying: Bool
    let accentColor: Color

    var body: some View {
        TimelineView(.animation(paused: !isPlaying)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let midY = size.height * 0.62
                drawWave(in: &context, size: size, midY: midY, phase: t * 2.4, amp: isPlaying ? 12 : 3, freq: 2.2, color: .cyan.opacity(0.75))
                drawWave(in: &context, size: size, midY: midY, phase: t * 1.7 + 1.4, amp: isPlaying ? 9 : 2, freq: 3.1, color: accentColor.opacity(0.7))
            }
        }
    }

    private func drawWave(in context: inout GraphicsContext, size: CGSize, midY: CGFloat, phase: Double, amp: Double, freq: Double, color: Color) {
        var line = Path()
        var fill = Path()
        fill.move(to: CGPoint(x: 0, y: size.height))

        for x in stride(from: 0.0, through: size.width, by: 2.0) {
            let norm = x / size.width
            let envelope = sin(norm * .pi) // Taper edges smoothly
            let y = midY - CGFloat(sin(norm * .pi * freq + phase) * amp * envelope)
            let pt = CGPoint(x: x, y: y)
            if x == 0 {
                line.move(to: pt)
                fill.addLine(to: pt)
            } else {
                line.addLine(to: pt)
                fill.addLine(to: pt)
            }
        }

        fill.addLine(to: CGPoint(x: size.width, y: size.height))
        fill.closeSubpath()

        context.fill(fill, with: .linearGradient(
            Gradient(colors: [color.opacity(0.32), color.opacity(0.0)]),
            startPoint: CGPoint(x: 0, y: midY - 14),
            endPoint: CGPoint(x: 0, y: size.height)
        ))
        context.stroke(line, with: .color(color), lineWidth: 1.4)
    }
}

// MARK: - 9. Call & Notification Interruption Guard
@MainActor
final class NIRUInterruptionManager: ObservableObject {
    @Published var activeCallAppName: String? = nil
    @Published var isInCallOrAlert: Bool = false

    private var wasPlayingBeforeInterruption = false
    private var observers: [NSObjectProtocol] = []

    // Common call / meeting bundle IDs on macOS
    private let callBundleIDs: Set<String> = [
        "com.apple.FaceTime",
        "us.zoom.xos",
        "com.microsoft.teams",
        "com.microsoft.teams2",
        "net.whatsapp.WhatsApp",
        "com.hnc.Discord",
        "com.slack.Slack"
    ]

    var onCallAlert: ((NotchAlert) -> Void)?
    var onPauseMusicForCall: (() -> Void)?

    init() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        let appActivateObs = wsCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            Task { @MainActor in
                self?.handleAppActivated(app)
            }
        }
        observers.append(appActivateObs)
    }

    private func handleAppActivated(_ app: NSRunningApplication) {
        guard let bundleID = app.bundleIdentifier else { return }
        if callBundleIDs.contains(bundleID) {
            let appName = app.localizedName ?? "Call"
            activeCallAppName = appName
            isInCallOrAlert = true
            onPauseMusicForCall?()

            onCallAlert?(
                NotchAlert(
                    leftIcon: "phone.fill.arrow.up.right",
                    leftColor: .green,
                    rightIcon: "bell.slash.fill",
                    rightColor: .cyan,
                    title: "\(appName) Active",
                    subtitle: "Music paused so you can respond",
                    rightText: "LIVE",
                    progress: 1.0
                )
            )
        } else if isInCallOrAlert {
            activeCallAppName = nil
            isInCallOrAlert = false
        }
    }

    func handlePlaybackStateChanged(isPlaying nowPlaying: Bool, previousPlaying: Bool) {
        // If music suddenly stopped while no call app is active, still keep HUD calm & non-intrusive
        if previousPlaying && !nowPlaying && activeCallAppName == nil {
            wasPlayingBeforeInterruption = true
        } else if nowPlaying {
            wasPlayingBeforeInterruption = false
        }
    }

    deinit {
        for obs in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
    }
}
// MARK: - 9. Liquid Glass Themes & Surface Styling
enum NIRUTheme: String, CaseIterable, Identifiable {
    case obsidian = "Obsidian"
    case cobalt = "Cobalt Blue"
    case walnut = "Walnut Wood"
    case violet = "Cyber Violet"
    case emerald = "Emerald Circuit"
    case crimson = "Crimson Pulse"

    var id: String { rawValue }

    var accent: Color {
        switch self {
        case .obsidian: return Color(red: 0.45, green: 0.68, blue: 1.0)
        case .cobalt:   return Color(red: 0.22, green: 0.56, blue: 1.0)
        case .walnut:   return Color(red: 0.85, green: 0.56, blue: 0.34)
        case .violet:   return Color(red: 0.66, green: 0.36, blue: 1.0)
        case .emerald:  return Color(red: 0.18, green: 0.86, blue: 0.62)
        case .crimson:  return Color(red: 0.96, green: 0.32, blue: 0.44)
        }
    }

    var secondaryAccent: Color {
        switch self {
        case .obsidian: return Color(red: 0.58, green: 0.44, blue: 0.96)
        case .cobalt:   return Color(red: 0.16, green: 0.82, blue: 0.96)
        case .walnut:   return Color(red: 0.48, green: 0.28, blue: 0.16)
        case .violet:   return Color(red: 0.28, green: 0.52, blue: 1.0)
        case .emerald:  return Color(red: 0.12, green: 0.55, blue: 0.92)
        case .crimson:  return Color(red: 0.62, green: 0.24, blue: 0.88)
        }
    }

    var baseSurface: Color {
        switch self {
        case .obsidian: return Color(red: 0.05, green: 0.06, blue: 0.09)
        case .cobalt:   return Color(red: 0.04, green: 0.07, blue: 0.14)
        case .walnut:   return Color(red: 0.10, green: 0.07, blue: 0.05)
        case .violet:   return Color(red: 0.08, green: 0.05, blue: 0.14)
        case .emerald:  return Color(red: 0.04, green: 0.10, blue: 0.09)
        case .crimson:  return Color(red: 0.12, green: 0.05, blue: 0.08)
        }
    }

    var icon: String {
        switch self {
        case .obsidian: return "moon.stars.fill"
        case .cobalt:   return "drop.fill"
        case .walnut:   return "leaf.fill"
        case .violet:   return "sparkles"
        case .emerald:  return "bolt.shield.fill"
        case .crimson:  return "flame.fill"
        }
    }

    static func currentTheme() -> NIRUTheme {
        if let raw = UserDefaults.standard.string(forKey: "niru.selectedTheme"),
           let theme = NIRUTheme(rawValue: raw) {
            return theme
        }
        return .obsidian
    }
}

struct NIRULiquidGlassModifier: ViewModifier {
    let theme: NIRUTheme
    var radius: CGFloat = 15

    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    theme.baseSurface.opacity(0.82)

                    RadialGradient(
                        colors: [
                            theme.accent.opacity(0.18),
                            theme.secondaryAccent.opacity(0.12),
                            Color.clear
                        ],
                        center: .topLeading,
                        startRadius: 4,
                        endRadius: 210
                    )
                }
                .background(.ultraThinMaterial)
            )
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.28),
                                theme.accent.opacity(0.24),
                                Color.white.opacity(0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
            )
    }
}

// MARK: - Liquid Glass Surface for Homepage Cards
struct NIRULiquidGlassCard: ViewModifier {
    var accentColor: Color
    var cornerRadius: CGFloat = 14
    var theme: NIRUTheme = NIRUTheme.currentTheme()

    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    theme.baseSurface.opacity(0.82)

                    RadialGradient(
                        colors: [
                            accentColor.opacity(0.18),
                            theme.secondaryAccent.opacity(0.12),
                            Color.clear
                        ],
                        center: .topLeading,
                        startRadius: 4,
                        endRadius: 210
                    )
                }
                .background(.ultraThinMaterial)
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.28),
                                theme.accent.opacity(0.24),
                                Color.white.opacity(0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
            )
    }
}

extension View {
    func niruLiquidGlass(theme: NIRUTheme, radius: CGFloat = 15) -> some View {
        modifier(NIRULiquidGlassModifier(theme: theme, radius: radius))
    }

    func niruLiquidGlass(accent: Color, radius: CGFloat = 14, theme: NIRUTheme = NIRUTheme.currentTheme()) -> some View {
        modifier(NIRULiquidGlassCard(accentColor: accent, cornerRadius: radius, theme: theme))
    }
}

// MARK: - Compact Theme Switcher Strip
struct NIRUThemePickerStrip: View {
    @Binding var selectedTheme: NIRUTheme
    var onInteraction: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(NIRUTheme.allCases) { theme in
                    let isSelected = (selectedTheme == theme)
                    Button {
                        onInteraction()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            selectedTheme = theme
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [theme.accent, theme.secondaryAccent],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 8, height: 8)

                            Image(systemName: theme.icon)
                                .font(.system(size: 8.5, weight: .semibold))

                            Text(theme.rawValue)
                                .font(.system(size: 9.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(isSelected ? theme.accent.opacity(0.24) : Color.white.opacity(0.07))
                        )
                        .overlay(
                            Capsule()
                                .stroke(isSelected ? theme.accent.opacity(0.55) : Color.white.opacity(0.12), lineWidth: 0.75)
                        )
                        .foregroundStyle(isSelected ? .white : .white.opacity(0.68))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
    }
}
#Preview {
    NIRUHomeBentoView(
        cpuPercent: 32.0,
        ramPercent: 58.0,
        batteryPercent: 85.0,
        trackTitle: "Midnight City",
        artistName: "M83",
        artworkURL: nil,
        isPlaying: true,
        isIslandActive: true,
        stashedFiles: [],
        accentColor: Color(red: 0.56, green: 0.45, blue: 1.0),
        onPlayPause: {},
        onPrevious: {},
        onNext: {},
        onInteraction: {}
    )
    .frame(width: 640, height: 220)
    .background(Color.black)
}

// MARK: - 10. Live Focus Controller (NIRUFocusController)
@MainActor
final class NIRUFocusController: ObservableObject {
    static let shared = NIRUFocusController()

    enum SessionMode: String, CaseIterable, Identifiable {
        case focus = "Focus"
        case shortBreak = "Break"
        case longBreak = "Long Break"
        case custom = "Custom"

        var id: String { rawValue }
    }

    @Published var mode: SessionMode = .focus
    @Published var customFocusMinutes: Int = 25
    @Published var customBreakMinutes: Int = 5
    @Published var customLongBreakMinutes: Int = 15
    @Published var sessionsBeforeLongBreak: Int = 4

    @Published var remainingSeconds: Int = 25 * 60
    @Published var totalSeconds: Int = 25 * 60
    @Published var isRunning: Bool = false
    @Published var completedSessions: Int = 0
    @Published var currentTask: String = "NIRU Dynamic Island Build"

    // Automation toggles
    @Published var autoStartBreak: Bool = true
    @Published var autoStartNextFocus: Bool = false
    @Published var autoStartOnPresetTap: Bool = true
    @Published var muteAlertsDuringFocus: Bool = true

    var onTimerAlert: ((NotchAlert, Double) -> Void)?

    private var timer: Timer?

    var progress: Double {
        let safeTotal = max(totalSeconds, 1)
        return min(max(Double(safeTotal - remainingSeconds) / Double(safeTotal), 0.0), 1.0)
    }

    var formattedTime: String {
        let mins = remainingSeconds / 60
        let secs = remainingSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    func setCustomDuration(minutes: Int, autoPlay: Bool? = nil) {
        let clamped = min(max(minutes, 1), 180)
        mode = .custom
        customFocusMinutes = clamped
        totalSeconds = clamped * 60
        remainingSeconds = totalSeconds
        if autoPlay ?? autoStartOnPresetTap {
            start()
        } else {
            pause()
        }
    }

    func selectPreset(minutes: Int, sessionMode: SessionMode = .focus) {
        let clamped = min(max(minutes, 1), 180)
        mode = sessionMode
        if sessionMode == .shortBreak {
            customBreakMinutes = clamped
        } else if sessionMode == .longBreak {
            customLongBreakMinutes = clamped
        } else {
            customFocusMinutes = clamped
        }
        totalSeconds = clamped * 60
        remainingSeconds = totalSeconds

        if autoStartOnPresetTap {
            start()
        } else {
            pause()
        }
    }

    func adjustMinutes(by delta: Int) {
        let updatedSeconds = max(60, remainingSeconds + (delta * 60))
        remainingSeconds = updatedSeconds
        if updatedSeconds > totalSeconds {
            totalSeconds = updatedSeconds
        }
    }

    func togglePlayPause() {
        if isRunning {
            pause()
        } else {
            start()
        }
    }

    func start() {
        if remainingSeconds <= 0 {
            remainingSeconds = max(totalSeconds, 60)
        }
        guard !isRunning else { return }
        isRunning = true

        let newTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    func pause() {
        isRunning = false
        timer?.invalidate()
        timer = nil
    }

    func reset() {
        pause()
        remainingSeconds = max(totalSeconds, 60)
    }

    private func tick() {
        guard isRunning else { return }
        if remainingSeconds > 1 {
            remainingSeconds -= 1
        } else {
            remainingSeconds = 0
            handleSessionFinished()
        }
    }

    private func handleSessionFinished() {
        pause()

        if mode == .focus || mode == .custom {
            completedSessions += 1
            let isLongBreakDue = (completedSessions % max(sessionsBeforeLongBreak, 1) == 0)
            let nextMode: SessionMode = isLongBreakDue ? .longBreak : .shortBreak
            let nextMins = isLongBreakDue ? customLongBreakMinutes : customBreakMinutes

            onTimerAlert?(
                NotchAlert(
                    leftIcon: "checkmark.seal.fill",
                    leftColor: .green,
                    rightIcon: "cup.and.saucer.fill",
                    rightColor: .cyan,
                    title: "Focus Complete",
                    subtitle: "\(nextMins)m \(nextMode.rawValue) Ready",
                    rightText: "\(completedSessions)x"
                ),
                3.2
            )

            mode = nextMode
            totalSeconds = max(nextMins, 1) * 60
            remainingSeconds = totalSeconds

            if autoStartBreak {
                start()
            }
        } else {
            onTimerAlert?(
                NotchAlert(
                    leftIcon: "bell.badge.fill",
                    leftColor: .orange,
                    rightIcon: "flame.fill",
                    rightColor: .orange,
                    title: "Break Finished",
                    subtitle: "Ready for \(customFocusMinutes)m Focus",
                    rightText: "Go"
                ),
                3.0
            )

            mode = .focus
            totalSeconds = max(customFocusMinutes, 1) * 60
            remainingSeconds = totalSeconds

            if autoStartNextFocus {
                start()
            }
        }
    }
}

// MARK: - 10. Liquid Glass Focus Page (NIRUFocusBentoView)
struct NIRUFocusBentoView: View {
    var theme: NIRUTheme = .obsidian
    let accentColor: Color
    var onInteraction: () -> Void

    @ObservedObject private var focus = NIRUFocusController.shared
    @State private var customMinutesInput: Int = 30

    private let quickPresets: [(label: String, mins: Int, mode: NIRUFocusController.SessionMode)] = [
        ("15m", 15, .focus),
        ("25m", 25, .focus),
        ("45m", 45, .focus),
        ("5m Break", 5, .shortBreak)
    ]

    var body: some View {
        HStack(spacing: 12) {
            ringTimerColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            customBuilderAndAutomationColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Left Card: Live Circular Countdown + +/- Minute Adjustment
    private var ringTimerColumn: some View {
        VStack(spacing: 7) {
            HStack {
                Text(focus.mode.rawValue)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                Spacer()
                Text(focus.isRunning ? "LIVE" : "PAUSED")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(0.6)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(focus.isRunning ? Color.green.opacity(0.24) : Color.white.opacity(0.1))
                    )
                    .foregroundStyle(focus.isRunning ? Color.green.opacity(0.95) : Color.white.opacity(0.55))
            }

            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.12), lineWidth: 7)

                Circle()
                    .trim(from: 0, to: focus.progress)
                    .stroke(
                        AngularGradient(
                            colors: [Color(red: 0.35, green: 0.65, blue: 1.0), accentColor, Color.purple],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 7, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.25), value: focus.progress)

                VStack(spacing: 2) {
                    Text(focus.formattedTime)
                        .font(.system(size: 21, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)

                    HStack(spacing: 8) {
                        Button {
                            onInteraction()
                            focus.adjustMinutes(by: -1)
                        } label: {
                            Text("-1m")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.white.opacity(0.12)))
                                .foregroundStyle(.white.opacity(0.8))
                        }
                        .buttonStyle(.plain)

                        Button {
                            onInteraction()
                            focus.adjustMinutes(by: 1)
                        } label: {
                            Text("+1m")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.white.opacity(0.12)))
                                .foregroundStyle(.white.opacity(0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(width: 106, height: 106)

            HStack(spacing: 10) {
                Button {
                    onInteraction()
                    focus.togglePlayPause()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: focus.isRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: 10, weight: .bold))
                        Text(focus.isRunning ? "Pause" : "Live Play")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(accentColor.opacity(0.38)))
                    .overlay(Capsule().stroke(Color.white.opacity(0.28), lineWidth: 0.8))
                    .foregroundStyle(.white)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    onInteraction()
                    focus.reset()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.white.opacity(0.1)))
                        .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 0.8))
                        .foregroundStyle(.white.opacity(0.85))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .niruLiquidGlass(accent: accentColor, radius: 14, theme: theme)
    }

    // MARK: - Right Card: Custom Duration Builder & Automation Rules
    private var customBuilderAndAutomationColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Custom & Auto Flow")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.orange)
                    Text("\(focus.completedSessions) Done")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Color.white.opacity(0.1)))
            }

            // Task Name Input
            HStack(spacing: 6) {
                Image(systemName: "target")
                    .font(.system(size: 10.5))
                    .foregroundStyle(accentColor)
                TextField("Session task...", text: $focus.currentTask)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white)
                    .onChange(of: focus.currentTask) { _, _ in
                        onInteraction()
                    }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))

            // Custom Minute Constructor Row
            HStack(spacing: 6) {
                Text("Custom:")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))

                Button {
                    onInteraction()
                    customMinutesInput = max(1, customMinutesInput - 5)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Text("\(customMinutesInput)m")
                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(minWidth: 34)

                Button {
                    onInteraction()
                    customMinutesInput = min(180, customMinutesInput + 5)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    onInteraction()
                    focus.setCustomDuration(minutes: customMinutesInput, autoPlay: true)
                } label: {
                    Text("Set & Play")
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(accentColor.opacity(0.38)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 0.8))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }

            // Quick Presets Row
            HStack(spacing: 5) {
                ForEach(quickPresets, id: \.label) { item in
                    Button {
                        onInteraction()
                        focus.selectPreset(minutes: item.mins, sessionMode: item.mode)
                    } label: {
                        Text(item.label)
                            .font(.system(size: 9.5, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4.5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.white.opacity(0.09))
                            )
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                }
            }

            // Automation Toggles Row
            HStack(spacing: 10) {
                autoPillToggle(title: "Auto Break", isOn: $focus.autoStartBreak)
                autoPillToggle(title: "Auto Next", isOn: $focus.autoStartNextFocus)
                autoPillToggle(title: "Tap-to-Play", isOn: $focus.autoStartOnPresetTap)
            }
        }
        .padding(10)
        .niruLiquidGlass(accent: accentColor, radius: 14, theme: theme)
    }

    private func autoPillToggle(title: String, isOn: Binding<Bool>) -> some View {
        Button {
            onInteraction()
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(isOn.wrappedValue ? Color.green : Color.white.opacity(0.3))
                    .frame(width: 5, height: 5)
                Text(title)
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(
                Capsule()
                    .fill(isOn.wrappedValue ? accentColor.opacity(0.24) : Color.white.opacity(0.07))
            )
            .overlay(
                Capsule()
                    .stroke(isOn.wrappedValue ? Color.white.opacity(0.24) : Color.clear, lineWidth: 0.7)
            )
            .foregroundStyle(.white.opacity(isOn.wrappedValue ? 0.95 : 0.6))
        }
        .buttonStyle(.plain)
    }
}

#Preview("NIRU Focus Page — Liquid Glass", traits: .fixedLayout(width: 660, height: 220)) {
    ZStack {
        LinearGradient(
            colors: [
                Color(red: 0.04, green: 0.06, blue: 0.14),
                Color(red: 0.12, green: 0.06, blue: 0.24),
                Color.black
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        NIRUFocusBentoView(
            accentColor: Color(red: 0.45, green: 0.42, blue: 1.0),
            onInteraction: {}
        )
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(0.22), lineWidth: 1)
                )
        )
        .padding(12)
    }
    .preferredColorScheme(.dark)
}

// MARK: - Native macOS System Control Bridges (CoreAudio, CoreWLAN, Display)
enum MacAudioControl {
    private static var observedDeviceID: AudioDeviceID = kAudioObjectUnknown
    private static var listenerBlock: AudioObjectPropertyListenerBlock?

    private static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyVolumeScalar,
        mScope: kAudioObjectPropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )

    private static var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioObjectPropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )

    static func defaultOutputDeviceID() -> AudioDeviceID {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr ? deviceID : kAudioObjectUnknown
    }

    static func getVolume() -> Double {
        let deviceID = defaultOutputDeviceID()
        guard deviceID != kAudioObjectUnknown else { return 0 }
        var volume = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = volumeAddress
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume)
        return status == noErr ? Double(min(max(volume, 0), 1)) : 0
    }

    static func setVolume(_ value: Double) {
        let deviceID = defaultOutputDeviceID()
        guard deviceID != kAudioObjectUnknown else { return }
        var clamped = Float32(min(max(value, 0.0), 1.0))
        let size = UInt32(MemoryLayout<Float32>.size)
        var address = volumeAddress
        AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &clamped)
    }

    static func isMuted() -> Bool {
        let deviceID = defaultOutputDeviceID()
        guard deviceID != kAudioObjectUnknown else { return false }
        var muted = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = muteAddress
        var status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted)
        if status != noErr {
            address.mElement = 1
            status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted)
        }
        return status == noErr && muted != 0
    }

    static func setMuted(_ muted: Bool) {
        let deviceID = defaultOutputDeviceID()
        guard deviceID != kAudioObjectUnknown else { return }
        var flag: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var address = muteAddress
        AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &flag)
        address.mElement = 1
        AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &flag)
    }

    static func isEffectivelyUnmuted() -> Bool {
        !isMuted() && getVolume() > 0.001
    }

    static func startObservingVolumeAndMute(onChange: @escaping @MainActor (_ volume: Double, _ unmuted: Bool) -> Void) {
        stopObservingVolumeAndMute()
        let deviceID = defaultOutputDeviceID()
        guard deviceID != kAudioObjectUnknown else { return }

        let block: AudioObjectPropertyListenerBlock = { _, _ in
            let currentVol = getVolume()
            let currentUnmuted = isEffectivelyUnmuted()
            Task { @MainActor in
                onChange(currentVol, currentUnmuted)
            }
        }

        var volAddr = volumeAddress
        var muteAddr = muteAddress

        AudioObjectAddPropertyListenerBlock(deviceID, &volAddr, DispatchQueue.global(qos: .utility), block)
        AudioObjectAddPropertyListenerBlock(deviceID, &muteAddr, DispatchQueue.global(qos: .utility), block)

        observedDeviceID = deviceID
        listenerBlock = block
    }

    static func stopObservingVolumeAndMute() {
        guard observedDeviceID != kAudioObjectUnknown, let block = listenerBlock else { return }
        var volAddr = volumeAddress
        var muteAddr = muteAddress

        AudioObjectRemovePropertyListenerBlock(observedDeviceID, &volAddr, DispatchQueue.global(qos: .utility), block)
        AudioObjectRemovePropertyListenerBlock(observedDeviceID, &muteAddr, DispatchQueue.global(qos: .utility), block)

        observedDeviceID = kAudioObjectUnknown
        listenerBlock = nil
    }
}

enum MacWiFiControl {
    static func currentInterface() -> CWInterface? {
        CWWiFiClient.shared().interface()
    }

    static func isPowerOn() -> Bool {
        currentInterface()?.powerOn() ?? false
    }

    static func setPower(_ enabled: Bool) {
        guard let iface = currentInterface() else { return }
        try? iface.setPower(enabled)
    }

    static func networkName() -> String {
        guard let iface = currentInterface(), iface.powerOn() else { return "Off" }
        return iface.ssid() ?? "Connected"
    }
}

enum MacBrightnessControl {
    static var isUserDragging: Bool = false

    private typealias CoreDisplayGetBrightnessFn = @convention(c) (CGDirectDisplayID) -> Double
    private typealias CoreDisplaySetBrightnessFn = @convention(c) (CGDirectDisplayID, Double) -> Void

    private static var pollTimer: Timer?
    private static var lastSetTime: CFAbsoluteTime = 0
    private static var pendingBrightness: Double?
    private static var flushWorkItem: DispatchWorkItem?
    private static let brightnessQueue = DispatchQueue(label: "niru.brightness.control", qos: .userInteractive)

    private static let getBrightnessFn: CoreDisplayGetBrightnessFn? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY),
              let sym = dlsym(handle, "CoreDisplay_Display_GetUserBrightness") else {
            return nil
        }
        return unsafeBitCast(sym, to: CoreDisplayGetBrightnessFn.self)
    }()

    private static let setBrightnessFn: CoreDisplaySetBrightnessFn? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY),
              let sym = dlsym(handle, "CoreDisplay_Display_SetUserBrightness") else {
            return nil
        }
        return unsafeBitCast(sym, to: CoreDisplaySetBrightnessFn.self)
    }()

    private static func mainDisplayID() -> CGDirectDisplayID {
        var displayCount: UInt32 = 0
        var activeDisplays = [CGDirectDisplayID](repeating: 0, count: 8)
        if CGGetActiveDisplayList(8, &activeDisplays, &displayCount) == .success {
            for i in 0..<Int(displayCount) {
                if CGDisplayIsBuiltin(activeDisplays[i]) != 0 {
                    return activeDisplays[i]
                }
            }
        }
        return CGMainDisplayID()
    }

    static func getBrightness() -> Double {
        let displayID = mainDisplayID()
        if let fn = getBrightnessFn {
            let val = fn(displayID)
            if val.isFinite && (0.0...1.0).contains(val) {
                return val
            }
        }
        return 0.65
    }

    static func setBrightness(_ value: Double) {
        let displayID = mainDisplayID()
        let clamped = min(max(value, 0.0), 1.0)
        setBrightnessFn?(displayID, clamped)
    }

    /// Smoothly throttles system calls (~50ms min gap) and guarantees the final value is applied.
    static func setBrightnessThrottled(_ value: Double, minInterval: CFTimeInterval = 0.05) {
        let clamped = min(max(value, 0.0), 1.0)

        brightnessQueue.async {
            pendingBrightness = clamped
            let now = CFAbsoluteTimeGetCurrent()
            flushWorkItem?.cancel()

            if now - lastSetTime >= minInterval {
                lastSetTime = now
                let target = pendingBrightness ?? clamped
                pendingBrightness = nil
                setBrightness(target)
            } else {
                let remaining = max(0.01, minInterval - (now - lastSetTime))
                let item = DispatchWorkItem {
                    lastSetTime = CFAbsoluteTimeGetCurrent()
                    if let target = pendingBrightness {
                        pendingBrightness = nil
                        setBrightness(target)
                    }
                }
                flushWorkItem = item
                brightnessQueue.asyncAfter(deadline: .now() + remaining, execute: item)
            }
        }
    }

    static func startObservingBrightness(
        interval: TimeInterval = 0.6,
        onChange: @escaping @MainActor (_ brightness: Double) -> Void
    ) {
        stopObservingBrightness()
        var lastValue = getBrightness()

        let timer = Timer(timeInterval: interval, repeats: true) { _ in
            guard !isUserDragging else { return }
            let current = getBrightness()
            if abs(current - lastValue) > 0.005 {
                lastValue = current
                Task { @MainActor in
                    onChange(current)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    static func stopObservingBrightness() {
        pollTimer?.invalidate()
        pollTimer = nil
        brightnessQueue.async {
            flushWorkItem?.cancel()
            flushWorkItem = nil
            pendingBrightness = nil
        }
    }

    static func stepBrightness(up: Bool) {
        let keyCode = up ? 144 : 145
        let scriptSource = """
        tell application "System Events"
            key code \(keyCode)
        end tell
        """
        if let script = NSAppleScript(source: scriptSource) {
            var error: NSDictionary?
            script.executeAndReturnError(&error)
        }
    }
}

// MARK: - 11. Liquid Glass Control Page (NIRUControlBentoView)
struct NIRUControlBentoView: View {
    @Binding var wifiEnabled: Bool
    @Binding var activeContextName: String
    @Binding var audioEnabled: Bool
    @Binding var studioModeEnabled: Bool
    @Binding var brightnessValue: Double // 0.0 ... 1.0
    @Binding var volumeValue: Double     // 0.0 ... 1.0
    @Binding var inputSourceLabel: String
    @Binding var capsLockActive: Bool
    @Binding var micActive: Bool
    @Binding var cameraActive: Bool
    var theme: NIRUTheme = .obsidian
    let accentColor: Color
    var onInteraction: () -> Void

    private var shortContextLabel: String {
        let trimmed = activeContextName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 13 { return trimmed }
        return String(trimmed.prefix(12)) + "…"
    }

    var body: some View {
        VStack(spacing: 8) {
            // Top Row: 4 Equal Quick-State Glass Tiles
            HStack(spacing: 8) {
                controlTile(
                    icon: wifiEnabled ? "wifi" : "wifi.slash",
                    title: "Wi-Fi",
                    subtitle: wifiEnabled ? "Connected" : "Off",
                    isOn: wifiEnabled,
                    tint: .cyan
                ) {
                    onInteraction()
                    wifiEnabled.toggle()
                }

                controlTile(
                    icon: "sparkles.tv",
                    title: shortContextLabel,
                    subtitle: "Active",
                    isOn: true,
                    tint: Color(red: 0.42, green: 0.65, blue: 1.0)
                ) {
                    onInteraction()
                }

                controlTile(
                    icon: audioEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                    title: "Audio",
                    subtitle: audioEnabled ? "Output" : "Muted",
                    isOn: audioEnabled,
                    tint: .green
                ) {
                    onInteraction()
                    audioEnabled.toggle()
                }

                controlTile(
                    icon: "book.closed.fill",
                    title: "Book Studio",
                    subtitle: studioModeEnabled ? "Focus" : "Idle",
                    isOn: studioModeEnabled,
                    tint: .orange
                ) {
                    onInteraction()
                    studioModeEnabled.toggle()
                }
            }

            // Middle Row: Side-by-Side Brightness & Volume Sliders
            HStack(spacing: 8) {
                compactLevelBar(
                    icon: "sun.max.fill",
                    value: $brightnessValue,
                    gradientColors: [
                        theme.accent,
                        theme.secondaryAccent
                    ],
                    isBrightness: true
                )

                compactLevelBar(
                    icon: audioEnabled && volumeValue > 0 ? "speaker.wave.2.fill" : "speaker.slash.fill",
                    value: $volumeValue,
                    gradientColors: [
                        theme.secondaryAccent,
                        theme.accent
                    ],
                    isBrightness: false
                )
            }

            // Bottom Row: Input Source + Hardware Status Pills
            HStack(spacing: 7) {
                pillBadge(
                    icon: "globe",
                    text: inputSourceLabel,
                    isActive: true,
                    tint: .blue
                ) {
                    onInteraction()
                }

                pillBadge(
                    icon: "capslock.fill",
                    text: "Caps",
                    isActive: capsLockActive,
                    tint: .purple
                ) {
                    onInteraction()
                    capsLockActive.toggle()
                }

                Spacer(minLength: 2)

                pillBadge(
                    icon: micActive ? "mic.fill" : "mic.slash.fill",
                    text: micActive ? "Mic" : "Mic Off",
                    isActive: micActive,
                    tint: .orange
                ) {
                    onInteraction()
                    micActive.toggle()
                }

                pillBadge(
                    icon: cameraActive ? "video.fill" : "video.slash.fill",
                    text: "Cam",
                    isActive: cameraActive,
                    tint: .green
                ) {
                    onInteraction()
                    cameraActive.toggle()
                }
            }
        }
        .padding(10)
        .niruLiquidGlass(theme: theme, radius: 15)
    }

    // MARK: - Reusable Compact Liquid Glass Slider
    private func compactLevelBar(
        icon: String,
        value: Binding<Double>,
        gradientColors: [Color],
        isBrightness: Bool = false
    ) -> some View {
        let isBrightnessControl = isBrightness || icon.contains("sun")
        let clamped = min(max(value.wrappedValue, 0), 1)
        let percentText = "\(Int((clamped * 100).rounded()))%"

        return HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 12)

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let filledWidth = max(8, width * clamped)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                        .frame(height: 10)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: gradientColors,
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: filledWidth, height: 10)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            if isBrightnessControl {
                                MacBrightnessControl.isUserDragging = true
                            }
                            onInteraction()
                            let next = min(max(drag.location.x / width, 0), 1)
                            value.wrappedValue = next
                        }
                        .onEnded { drag in
                            let finalVal = min(max(drag.location.x / width, 0), 1)
                            value.wrappedValue = finalVal
                            if isBrightnessControl {
                                MacBrightnessControl.setBrightnessThrottled(finalVal, minInterval: 0)
                                MacBrightnessControl.isUserDragging = false
                            }
                        }
                )
            }
            .frame(height: 16)

            Text(percentText)
                .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.88))
                .frame(width: 30, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 0.7)
                )
        )
    }

    private func controlTile(
        icon: String,
        title: String,
        subtitle: String,
        isOn: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(isOn ? tint.opacity(0.24) : Color.white.opacity(0.08))
                        .frame(width: 28, height: 28)
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isOn ? tint : .white.opacity(0.5))
                }

                Text(title)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)

                Text(subtitle)
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isOn ? Color.white.opacity(0.08) : Color.white.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(isOn ? tint.opacity(0.32) : Color.white.opacity(0.10), lineWidth: 0.7)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func pillBadge(
        icon: String,
        text: String,
        isActive: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(isActive ? tint : .white.opacity(0.55))
                Text(text)
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background(Capsule().fill(isActive ? tint.opacity(0.18) : Color.white.opacity(0.07)))
            .overlay(Capsule().stroke(isActive ? tint.opacity(0.35) : Color.white.opacity(0.12), lineWidth: 0.65))
            .foregroundStyle(isActive ? .white : .white.opacity(0.65))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 12. Auto-Hide Controller
@MainActor
final class NIRUAutoHideController: ObservableObject {
    @Published var isIslandVisible: Bool = false
    @Published var isPointerInside: Bool = false
    var autoHideDelay: TimeInterval = 3.0
    @Published var isAIAgentOpen: Bool = false {
        didSet {
            if isAIAgentOpen {
                leaveTimer?.invalidate()
                isIslandVisible = false
            } else {
                startLeaveGraceTimer()
            }
        }
    }

    private var leaveTimer: Timer?

    func pointerEntered() {
        isPointerInside = true
        leaveTimer?.invalidate()

        guard !isAIAgentOpen else {
            isIslandVisible = false
            return
        }

        withAnimation(.easeInOut(duration: 0.15)) {
            isIslandVisible = true
        }
    }

    func pointerExited() {
        isPointerInside = false
        startLeaveGraceTimer()
    }

    func startLeaveGraceTimer() {
        leaveTimer?.invalidate()

        guard !isAIAgentOpen else {
            isIslandVisible = false
            return
        }

        // If delay is 0 or less, auto-hide is turned Off (Manual mode)
        guard autoHideDelay > 0.05 else { return }

        leaveTimer = Timer.scheduledTimer(withTimeInterval: autoHideDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isAIAgentOpen, !self.isPointerInside else { return }
                withAnimation(.easeOut(duration: 0.22)) {
                    self.isIslandVisible = false
                }
            }
        }
    }

    deinit {
        leaveTimer?.invalidate()
    }
}
