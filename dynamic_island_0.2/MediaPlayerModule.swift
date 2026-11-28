import AppKit
import Combine
import CoreAudio
import Network
import SwiftUI

// MARK: - Live Customizable Liquid Glass Design System
struct LiquidGlassCardModifier: ViewModifier {
    @ObservedObject private var settings = IslandSettings.shared

    var cornerRadius: CGFloat? = nil
    var isHighlighted: Bool = false
    var highlightColor: Color = Color(red: 0.72, green: 0.42, blue: 1.0)

    private var effectiveRadius: CGFloat {
        cornerRadius ?? CGFloat(settings.glassCardCornerRadius)
    }

    private var effectiveColor: Color {
        settings.usePerTabColors ? highlightColor : settings.accentColor
    }

    func body(content: Content) -> some View {
        let bloom = settings.glassBloomIntensity
        let tint = settings.glassTintOpacity
        let rim = settings.glassRimOpacity

        content
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: effectiveRadius, style: .continuous)
                        .fill(.ultraThinMaterial)

                    RoundedRectangle(cornerRadius: effectiveRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    effectiveColor.opacity(isHighlighted ? bloom * 0.7 : bloom * 0.35),
                                    Color.black.opacity(tint)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )

                    if bloom > 0.01 {
                        RadialGradient(
                            colors: [
                                effectiveColor.opacity(isHighlighted ? bloom : bloom * 0.48),
                                Color.clear
                            ],
                            center: .topLeading,
                            startRadius: 4,
                            endRadius: 165
                        )
                        .clipShape(RoundedRectangle(cornerRadius: effectiveRadius, style: .continuous))
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: effectiveRadius, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isHighlighted ? min(1.0, rim * 1.25) : rim),
                                    effectiveColor.opacity(isHighlighted ? rim * 1.15 : rim * 0.55),
                                    Color.white.opacity(rim * 0.15)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.1
                        )
                )
            )
            .shadow(
                color: settings.showShadows ? effectiveColor.opacity(isHighlighted ? 0.28 : 0.12) : .clear,
                radius: settings.showShadows ? (isHighlighted ? 12 : 8) : 0,
                y: settings.showShadows ? 4 : 0
            )
    }
}

extension View {
    func liquidGlassCard(
        cornerRadius: CGFloat? = nil,
        isHighlighted: Bool = false,
        highlightColor: Color = Color(red: 0.72, green: 0.42, blue: 1.0)
    ) -> some View {
        modifier(
            LiquidGlassCardModifier(
                cornerRadius: cornerRadius,
                isHighlighted: isHighlighted,
                highlightColor: highlightColor
            )
        )
    }
}

struct GlassCircleButton: View {
    @ObservedObject private var settings = IslandSettings.shared

    let icon: String
    var size: CGFloat = 34
    var iconSize: CGFloat = 13
    var isActive: Bool = false
    var activeColor: Color = Color(red: 0.72, green: 0.42, blue: 1.0)
    var action: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    private var effectiveColor: Color {
        settings.usePerTabColors ? activeColor : settings.accentColor
    }

    var body: some View {
        let rim = settings.glassRimOpacity
        let hoverEnabled = settings.enableButtonHoverPhysics

        Button {
            if hoverEnabled {
                withAnimation(.spring(response: 0.2, dampingFraction: 0.6)) {
                    isPressed = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                        isPressed = false
                    }
                }
            }
            action()
        } label: {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .overlay(
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        isActive ? effectiveColor.opacity(0.42) : Color.white.opacity((hoverEnabled && isHovered) ? 0.18 : 0.08),
                                        Color.black.opacity(settings.glassTintOpacity * 0.7)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
                    .overlay(
                        Circle()
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity((hoverEnabled && isHovered) || isActive ? min(1.0, rim * 1.4) : rim),
                                        isActive ? effectiveColor.opacity(min(1.0, rim * 1.3)) : Color.white.opacity(rim * 0.2)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.1
                            )
                    )

                Image(systemName: icon)
                    .font(.system(size: iconSize, weight: .semibold))
                    .foregroundStyle(isActive || (hoverEnabled && isHovered) ? .white : Color.white.opacity(0.85))
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .scaleEffect(hoverEnabled ? (isPressed ? 0.90 : (isHovered ? 1.07 : 1.0)) : 1.0)
            .shadow(
                color: settings.showShadows ? (isActive ? effectiveColor : Color.black).opacity((hoverEnabled && isHovered) ? 0.45 : 0.28) : .clear,
                radius: settings.showShadows ? ((hoverEnabled && isHovered) ? 8 : 4) : 0,
                y: settings.showShadows ? 2 : 0
            )
            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hoverEnabled {
                isHovered = hovering
            }
        }
    }
}

// MARK: - CoreAudio Output Device Model & Switcher
struct AudioOutputDevice: Identifiable, Equatable {
    let id: AudioDeviceID
    let name: String
    let isDefault: Bool
}

enum CoreAudioDeviceManager {
    static func listOutputDevices() -> [AudioOutputDevice] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize) == noErr,
              dataSize > 0 else { return [] }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = Array(repeating: AudioDeviceID(0), count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &deviceIDs) == noErr else {
            return []
        }

        let defaultID = getDefaultOutputDeviceID()
        var results: [AudioOutputDevice] = []

        for id in deviceIDs where hasOutputStreams(deviceID: id) {
            if let name = getDeviceName(deviceID: id) {
                results.append(AudioOutputDevice(id: id, name: name, isDefault: id == defaultID))
            }
        }
        return results
    }

    static func setDefaultOutputDevice(_ deviceID: AudioDeviceID) {
        var id = deviceID
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &id
        )
    }

    private static func getDefaultOutputDeviceID() -> AudioDeviceID {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID)
        return deviceID
    }

    private static func hasOutputStreams(deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr else { return false }
        return size > 0
    }

    private static func getDeviceName(deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfName: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let status = withUnsafeMutablePointer(to: &cfName) { ptr in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, ptr)
        }
        return status == noErr ? (cfName as String) : nil
    }
}

// MARK: - Local HTTP Bridge for Safari / Browser Web Snippet (Port 49152)
nonisolated struct WebMediaPayload: Codable, Sendable {
    let title: String
    let artist: String?
    let artwork: String?
    let isPlaying: Bool
    let position: Double?
    let duration: Double?
    let source: String?
}

nonisolated final class LocalMediaBridgeServer: @unchecked Sendable {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "niru.media.bridge")
    var onReceivePayload: ((WebMediaPayload) -> Void)?

    func start(port: UInt16 = 49152) {
        guard listener == nil, let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        do {
            let listener = try NWListener(using: .tcp, on: nwPort)
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            print("[NIRU WebBridge Error]: \(error.localizedDescription)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            if let data, let requestStr = String(data: data, encoding: .utf8) {
                if let bodyRange = requestStr.range(of: "\r\n\r\n") {
                    let bodyStr = String(requestStr[bodyRange.upperBound...])
                    if let bodyData = bodyStr.data(using: .utf8),
                       let payload = try? JSONDecoder().decode(WebMediaPayload.self, from: bodyData) {
                        self?.onReceivePayload?(payload)
                    }
                }
            }

            let response = """
            HTTP/1.1 200 OK\r
            Access-Control-Allow-Origin: *\r
            Access-Control-Allow-Methods: POST, OPTIONS\r
            Access-Control-Allow-Headers: Content-Type\r
            Content-Length: 2\r
            Connection: close\r
            \r
            OK
            """
            connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }
}

// MARK: - Media Controller (Push Bridges + Adaptive Background Polling for Live Music Wings)
@MainActor
final class MediaController: ObservableObject {
    @Published var trackTitle: String = "Not Playing"
    @Published var artistName: String = "Spotify, Music, or Safari"
    @Published var artworkURL: String? = nil
    @Published var isPlaying: Bool = false
    @Published var playbackStatus: String = "Stopped"
    @Published var currentTime: TimeInterval = 0 {
        didSet { currentPosition = currentTime }
    }
    @Published var currentPosition: Double = 0
    @Published var duration: TimeInterval = 0
    @Published var activeApp: String? = nil
    @Published var activeEngine: String = "Idle"
    @Published var isShuffling: Bool = false
    @Published var isRepeating: Bool = false

    @Published var lyricsText: String = ""
    @Published var isLoadingLyrics: Bool = false
    @Published var outputDevices: [AudioOutputDevice] = []

    @Published var spotifyWebToken: String {
        didSet { UserDefaults.standard.set(spotifyWebToken, forKey: "niru_spotifyToken") }
    }

    private var timer: Timer?
    private var lastLyricsQuery: String = ""
    private let webBridge = LocalMediaBridgeServer()
    private var lastWebBridgeUpdate: Date = .distantPast
    private var safariExtensionObserver: NSObjectProtocol?
    private var lastAnchorTime: TimeInterval = 0
    private var lastPollDate: Date = .distantPast
    private var interpolationTimer: Timer?

    static let safariWebSnippet = """
    javascript:(function(){if(window.__niruTimer)clearInterval(window.__niruTimer);window.__niruTimer=setInterval(()=>{const m=document.querySelector('video,audio');const md=navigator.mediaSession&&navigator.mediaSession.metadata;if(!m&&!md)return;fetch('http://127.0.0.1:49152/media',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({title:(md&&md.title)||document.title.replace(' - YouTube',''),artist:(md&&md.artist)||location.hostname,artwork:(md&&md.artwork&&md.artwork.length)?md.artwork[md.artwork.length-1].src:null,isPlaying:m?!m.paused:true,position:m?m.currentTime:0,duration:(m&&isFinite(m.duration))?m.duration:0,source:'Safari Web'})}).catch(()=>{});},1500);alert('NIRU Web Bridge Connected!');})();
    """

    var accentColor: Color {
        switch activeApp {
        case "Spotify", "Spotify Web": return .green
        case "Music": return .pink
        case "Safari", "Safari Web": return .blue
        default: return Color(red: 0.75, green: 0.45, blue: 1.0)
        }
    }

    var iconName: String {
        (activeApp?.contains("Safari") == true) ? "safari.fill" : "music.note"
    }

    init() {
        spotifyWebToken = UserDefaults.standard.string(forKey: "niru_spotifyToken") ?? ""
        refreshDevices()

        webBridge.onReceivePayload = { [weak self] payload in
            Task { @MainActor in
                guard let self else { return }
                self.lastWebBridgeUpdate = Date()
                self.activeApp = payload.source ?? "Safari Web"
                self.activeEngine = "Web Bridge"
                self.trackTitle = payload.title.isEmpty ? "Browser Media" : payload.title
                self.artistName = (payload.artist?.isEmpty == false) ? payload.artist! : "Browser"
                self.artworkURL = (payload.artwork?.isEmpty == false) ? payload.artwork : nil
                self.applyPolledPlayback(
                    position: payload.position ?? 0,
                    totalDuration: payload.duration ?? 0,
                    playing: payload.isPlaying
                )
            }
        }
        webBridge.start()

        safariExtensionObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.niru.safariMediaUpdate"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let jsonString = notification.object as? String,
                  let data = jsonString.data(using: .utf8),
                  let payload = try? JSONDecoder().decode(WebMediaPayload.self, from: data) else { return }

            MainActor.assumeIsolated {
                guard let self else { return }
                self.lastWebBridgeUpdate = Date()
                self.activeApp = "Safari"
                self.activeEngine = "Safari Extension"
                self.trackTitle = payload.title.isEmpty ? "Safari Media" : payload.title
                self.artistName = (payload.artist?.isEmpty == false) ? payload.artist! : "Safari"
                self.artworkURL = (payload.artwork?.isEmpty == false) ? payload.artwork : nil
                self.applyPolledPlayback(
                    position: payload.position ?? 0,
                    totalDuration: payload.duration ?? 0,
                    playing: payload.isPlaying
                )
            }
        }

        refresh()
        setPollingActive(false)
    }

    deinit {
        timer?.invalidate()
        interpolationTimer?.invalidate()
        webBridge.stop()
        if let observer = safariExtensionObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }

    func setPollingActive(_ active: Bool) {
        timer?.invalidate()
        timer = nil
        if active {
            refresh()
        }
        let interval: TimeInterval = active ? 1.0 : 3.0
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
    }

    func refreshDevices() {
        outputDevices = CoreAudioDeviceManager.listOutputDevices()
    }

    func selectOutputDevice(_ device: AudioOutputDevice) {
        CoreAudioDeviceManager.setDefaultOutputDevice(device.id)
        refreshDevices()
    }

    func copyWebSnippetToClipboard() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.safariWebSnippet, forType: .string)
    }

    func refresh() {
        if Date().timeIntervalSince(lastWebBridgeUpdate) < 5.0 {
            return
        }

        let token = spotifyWebToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let pollStartDate = Date()

        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }

            if await self.fetchViaMediaRemoteCLI(pollStartDate: pollStartDate) {
                return
            }

            let runningIDs = Set(
                NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier }
            )

            if runningIDs.contains("com.spotify.client") {
                let script = """
                tell application "Spotify"
                    set pState to (player state as string)
                    if pState is "playing" or pState is "paused" then
                        set tName to ""
                        set tArtist to ""
                        set tArt to ""
                        set tPos to 0
                        set durMs to 0
                        try
                            set tName to (name of current track as string)
                        end try
                        try
                            set tArtist to (artist of current track as string)
                        end try
                        try
                            set tArt to (artwork url of current track as string)
                        end try
                        try
                            set tPos to (player position as real)
                        end try
                        try
                            set durMs to (duration of current track as real)
                        end try
                        return pState & "|||" & tName & "|||" & tArtist & "|||" & tArt & "|||" & (tPos as string) & "|||" & (durMs as string)
                    end if
                end tell
                """
                if let output = Self.runAppleScript(script, label: "Spotify"), !output.isEmpty {
                    await self.applyParsedTrack(output: output, appName: "Spotify", engine: "AppleScript", pollStartDate: pollStartDate)
                    return
                }
            }

            if runningIDs.contains("com.apple.Music") {
                let script = """
                tell application "Music"
                    set pState to (player state as string)
                    if pState is "playing" or pState is "paused" then
                        set tName to ""
                        set tArtist to ""
                        set tArt to ""
                        set tPos to 0
                        set tDur to 0
                        try
                            set tName to (name of current track as string)
                        end try
                        try
                            set tArtist to (artist of current track as string)
                        end try
                        try
                            set tPos to (player position as real)
                        end try
                        try
                            set tDur to (duration of current track as real)
                        end try
                        return pState & "|||" & tName & "|||" & tArtist & "|||" & tArt & "|||" & (tPos as string) & "|||" & (tDur as string)
                    end if
                end tell
                """
                if let output = Self.runAppleScript(script, label: "Music"), !output.isEmpty {
                    await self.applyParsedTrack(output: output, appName: "Music", engine: "AppleScript", pollStartDate: pollStartDate)
                    return
                }
            }

            if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").isEmpty {
                let script = """
                tell application "Safari"
                    if (count of windows) > 0 then
                        set tabList to tabs of front window
                        repeat with t in tabList
                            set u to (URL of t as string)
                            if u contains "youtube.com" or u contains "youtu.be" or u contains "spotify.com" or u contains "music.apple.com" or u contains "soundcloud.com" or u contains "netflix.com" or u contains "hotstar.com" or u contains "jiocinema.com" or u contains "primevideo.com" then
                                return (name of t as string) & "|||" & u
                            end if
                        end repeat
                    end if
                end tell
                """
                if let output = Self.runAppleScript(script, label: "Safari"), !output.isEmpty {
                    let parts = output.components(separatedBy: "|||")
                    if parts.count >= 2 {
                        let cleanTitle = parts[0]
                            .replacingOccurrences(of: " - YouTube", with: "")
                            .replacingOccurrences(of: " - YouTube Music", with: "")
                            .trimmingCharacters(in: .whitespacesAndNewlines)

                        await MainActor.run {
                            self.activeApp = "Safari"
                            self.activeEngine = "AppleScript"
                            self.trackTitle = cleanTitle.isEmpty ? "Safari Media" : cleanTitle
                            self.artistName = "Playing in Safari"
                            self.artworkURL = nil
                            self.applyPolledPlayback(position: 0, totalDuration: 0, playing: true, pollStartDate: pollStartDate)
                        }
                        return
                    }
                }
            }

            if !token.isEmpty, await self.fetchSpotifyWebAPI(token: token, pollStartDate: pollStartDate) {
                return
            }

            await MainActor.run {
                self.activeApp = nil
                self.activeEngine = "Idle"
                self.trackTitle = "Not Playing"
                self.artistName = "Spotify, Music, or Safari"
                self.artworkURL = nil
                self.applyPolledPlayback(position: 0, totalDuration: 0, playing: false, pollStartDate: pollStartDate)
            }
        }
    }

    nonisolated private static func mediaControlPath() -> String? {
        let candidates = ["/opt/homebrew/bin/media-control", "/usr/local/bin/media-control"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func fetchViaMediaRemoteCLI(pollStartDate: Date? = nil) async -> Bool {
        guard let bin = Self.mediaControlPath() else { return false }
        guard let out = Self.runProcess(bin, args: ["get"]),
              let data = out.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let title = json["title"] as? String, !title.isEmpty else {
            return false
        }

        let artist = (json["artist"] as? String) ?? "Now Playing"
        let playing = (json["playing"] as? Bool) ?? false
        let duration = (json["duration"] as? Double) ?? 0
        let elapsed = (json["elapsedTime"] as? Double) ?? 0
        let bundle = (json["bundleIdentifier"] as? String) ?? ""

        let appLabel: String = {
            if bundle.contains("spotify") { return "Spotify" }
            if bundle.contains("Music") { return "Music" }
            if bundle.contains("Safari") { return "Safari" }
            if bundle.contains("Chrome") { return "Chrome" }
            return "Now Playing"
        }()

        await MainActor.run {
            self.activeApp = appLabel
            self.activeEngine = "MediaRemote"
            self.trackTitle = title
            self.artistName = artist
            self.applyPolledPlayback(position: elapsed, totalDuration: duration, playing: playing, pollStartDate: pollStartDate)
        }
        return true
    }

    func playPause() {
        if activeEngine == "MediaRemote", let bin = Self.mediaControlPath() {
            Task.detached { _ = Self.runProcess(bin, args: ["toggle-play-pause"]) }
            isPlaying.toggle()
            playbackStatus = isPlaying ? "Playing" : "Paused"
            if isPlaying {
                lastPollDate = Date()
                startInterpolationTimer()
            } else {
                stopInterpolationTimer()
                lastAnchorTime = currentTime
            }
            return
        }

        guard let app = activeApp else {
            Self.sendSystemMediaKey(16)
            refresh()
            return
        }
        if app == "Spotify Web" {
            sendSpotifyWebCommand(method: "PUT", endpoint: isPlaying ? "pause" : "play")
            isPlaying.toggle()
            playbackStatus = isPlaying ? "Playing" : "Paused"
            if isPlaying {
                lastPollDate = Date()
                startInterpolationTimer()
            } else {
                stopInterpolationTimer()
                lastAnchorTime = currentTime
            }
        } else if app.contains("Safari") || activeEngine == "Web Bridge" || activeEngine == "Safari Extension" {
            Self.sendSystemMediaKey(16)
            isPlaying.toggle()
            playbackStatus = isPlaying ? "Playing" : "Paused"
            if isPlaying {
                lastPollDate = Date()
                startInterpolationTimer()
            } else {
                stopInterpolationTimer()
                lastAnchorTime = currentTime
            }
        } else {
            sendAppCommand("playpause", app: app)
        }
    }

    func nextTrack() {
        if activeEngine == "MediaRemote", let bin = Self.mediaControlPath() {
            Task.detached { _ = Self.runProcess(bin, args: ["next-track"]) }
            return
        }
        guard let app = activeApp else { return }
        if app == "Spotify Web" {
            sendSpotifyWebCommand(method: "POST", endpoint: "next")
        } else if app.contains("Safari") || activeEngine == "Web Bridge" || activeEngine == "Safari Extension" {
            Self.sendSystemMediaKey(17)
        } else {
            sendAppCommand("next track", app: app)
        }
    }

    func previousTrack() {
        if activeEngine == "MediaRemote", let bin = Self.mediaControlPath() {
            Task.detached { _ = Self.runProcess(bin, args: ["previous-track"]) }
            return
        }
        guard let app = activeApp else { return }
        if app == "Spotify Web" {
            sendSpotifyWebCommand(method: "POST", endpoint: "previous")
        } else if app.contains("Safari") || activeEngine == "Web Bridge" || activeEngine == "Safari Extension" {
            Self.sendSystemMediaKey(18)
        } else {
            sendAppCommand("previous track", app: app)
        }
    }

    private func clampedTime(_ value: TimeInterval) -> TimeInterval {
        if duration > 0 {
            return min(max(value, 0), duration)
        }
        return max(value, 0)
    }

    /// Call this whenever a 1-second AppleScript poll returns a fresh `position` and `totalDuration`.
    func applyPolledPlayback(position: TimeInterval, totalDuration: TimeInterval, playing: Bool, pollStartDate: Date? = nil) {
        // Ignore stale poll results if user sought after this poll began
        if let pollStartDate, pollStartDate < lastPollDate {
            return
        }

        self.duration = max(0, totalDuration)
        self.isPlaying = playing
        self.playbackStatus = playing ? "Playing" : "Paused"
        self.lastAnchorTime = max(0, position)
        self.lastPollDate = Date()
        self.currentTime = clampedTime(self.lastAnchorTime)

        if playing {
            startInterpolationTimer()
        } else {
            stopInterpolationTimer()
        }
    }

    func seek(to seconds: TimeInterval) {
        let clamped = clampedTime(seconds)
        self.currentTime = clamped
        self.lastAnchorTime = clamped
        self.lastPollDate = Date()

        if isAppRunning("com.spotify.client") {
            Task.detached(priority: .userInitiated) {
                _ = Self.runAppleScript("""
                tell application "Spotify"
                    set player position to \(clamped)
                end tell
                """, label: "Spotify Seek")
            }
        } else if isAppRunning("com.apple.Music") {
            Task.detached(priority: .userInitiated) {
                _ = Self.runAppleScript("""
                tell application "Music"
                    set player position to \(clamped)
                end tell
                """, label: "Music Seek")
            }
        } else if activeEngine == "MediaRemote", let bin = Self.mediaControlPath() {
            Task.detached { _ = Self.runProcess(bin, args: ["seek", "\(clamped)"]) }
        } else if activeApp == "Spotify Web" {
            let ms = Int(clamped * 1000)
            sendSpotifyWebCommand(method: "PUT", endpoint: "seek?position_ms=\(ms)")
        }
    }

    private func startInterpolationTimer() {
        guard interpolationTimer == nil else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isPlaying else { return }
                let elapsedSincePoll = Date().timeIntervalSince(self.lastPollDate)
                self.currentTime = self.clampedTime(self.lastAnchorTime + elapsedSincePoll)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        interpolationTimer = timer
    }

    private func stopInterpolationTimer() {
        interpolationTimer?.invalidate()
        interpolationTimer = nil
    }

    func isAppRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    func scrub(to position: Double) {
        seek(to: position)
    }

    func toggleShuffle() {
        isShuffling.toggle()
        guard let app = activeApp else { return }
        let stateBool = isShuffling ? "true" : "false"
        if app == "Spotify Web" {
            sendSpotifyWebCommand(method: "PUT", endpoint: "shuffle?state=\(stateBool)")
        } else if app == "Spotify" {
            Task.detached { _ = Self.runAppleScript("tell application \"Spotify\" to set shuffling to \(stateBool)", label: "Shuffle") }
        } else if app == "Music" {
            Task.detached { _ = Self.runAppleScript("tell application \"Music\" to set shuffle enabled to \(stateBool)", label: "Shuffle") }
        }
    }

    func toggleRepeat() {
        isRepeating.toggle()
        guard let app = activeApp else { return }
        let stateBool = isRepeating ? "true" : "false"
        if app == "Spotify Web" {
            sendSpotifyWebCommand(method: "PUT", endpoint: "repeat?state=\(isRepeating ? "track" : "off")")
        } else if app == "Spotify" {
            Task.detached { _ = Self.runAppleScript("tell application \"Spotify\" to set repeating to \(stateBool)", label: "Repeat") }
        } else if app == "Music" {
            let mode = isRepeating ? "all" : "off"
            Task.detached { _ = Self.runAppleScript("tell application \"Music\" to set song repeat to \(mode)", label: "Repeat") }
        }
    }

    func openActivePlayerApp() {
        let bundleID: String = {
            switch activeApp {
            case "Spotify": return "com.spotify.client"
            case "Music": return "com.apple.Music"
            case "Safari", "Safari Web": return "com.apple.Safari"
            default: return "com.spotify.client"
            }
        }()
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func fetchLyrics() {
        guard trackTitle != "Not Playing" else {
            lyricsText = "Play a song to view lyrics."
            return
        }
        let queryKey = "\(artistName)-\(trackTitle)"
        if queryKey == lastLyricsQuery && !lyricsText.isEmpty { return }
        lastLyricsQuery = queryKey
        isLoadingLyrics = true

        let encodedTrack = trackTitle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let encodedArtist = artistName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let url = URL(string: "https://lrclib.net/api/get?artist_name=\(encodedArtist)&track_name=\(encodedTrack)") else {
            isLoadingLyrics = false
            return
        }

        Task {
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let plain = json["plainLyrics"] as? String, !plain.isEmpty {
                    self.lyricsText = plain
                } else {
                    self.lyricsText = "No lyrics found for \"\(self.trackTitle)\"."
                }
            } catch {
                self.lyricsText = "Could not load lyrics."
            }
            self.isLoadingLyrics = false
        }
    }

    private func fetchSpotifyWebAPI(token: String, pollStartDate: Date? = nil) async -> Bool {
        guard let url = URL(string: "https://api.spotify.com/v1/me/player") else { return false }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let item = json["item"] as? [String: Any] else { return false }

            let playing = (json["is_playing"] as? Bool) ?? false
            let progressMs = (json["progress_ms"] as? Double) ?? 0
            let durationMs = (item["duration_ms"] as? Double) ?? 0
            let title = (item["name"] as? String) ?? "Unknown Track"
            let artists = (item["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ") ?? "Spotify"
            let images = (item["album"] as? [String: Any])?["images"] as? [[String: Any]]
            let art = images?.first?["url"] as? String

            await MainActor.run {
                self.activeApp = "Spotify Web"
                self.activeEngine = "Spotify API"
                self.trackTitle = title
                self.artistName = artists
                self.artworkURL = art
                self.applyPolledPlayback(
                    position: progressMs / 1000.0,
                    totalDuration: durationMs / 1000.0,
                    playing: playing,
                    pollStartDate: pollStartDate
                )
            }
            return true
        } catch {
            return false
        }
    }

    private func sendSpotifyWebCommand(method: String, endpoint: String) {
        let token = spotifyWebToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, let url = URL(string: "https://api.spotify.com/v1/me/player/\(endpoint)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        Task.detached { [weak self] in
            _ = try? await URLSession.shared.data(for: req)
            try? await Task.sleep(nanoseconds: 300_000_000)
            await self?.refresh()
        }
    }

    private func sendAppCommand(_ command: String, app: String) {
        Task.detached(priority: .userInitiated) { [weak self] in
            _ = Self.runAppleScript("tell application \"\(app)\" to \(command)", label: app)
            try? await Task.sleep(nanoseconds: 250_000_000)
            await self?.refresh()
        }
    }

    @MainActor
    private func applyParsedTrack(output: String, appName: String, engine: String, pollStartDate: Date? = nil) {
        let parts = output.components(separatedBy: "|||")
        guard parts.count >= 3 else { return }

        let stateStr = parts[0].lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let playing = (stateStr == "playing")
        let statusLabel = playing ? "Playing" : (stateStr == "paused" ? "Paused" : "Stopped")
        let title = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = parts[2].trimmingCharacters(in: .whitespacesAndNewlines)
        let art = (parts.count >= 4 && !parts[3].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            ? parts[3].trimmingCharacters(in: .whitespacesAndNewlines)
            : nil

        let rawPosStr = (parts.count >= 5) ? parts[4].trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".") : "0"
        let rawDurStr = (parts.count >= 6) ? parts[5].trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".") : "0"

        let posSeconds = max(0, Double(rawPosStr) ?? 0)
        let rawDur = max(0, Double(rawDurStr) ?? 0)

        // Spotify AppleScript returns duration in milliseconds (pos in seconds); Apple Music returns duration in seconds.
        let durSeconds: Double
        if appName == "Spotify" {
            durSeconds = rawDur > 1000 ? (rawDur / 1000.0) : rawDur
        } else {
            durSeconds = rawDur
        }

        self.activeApp = appName
        self.activeEngine = engine
        self.playbackStatus = statusLabel
        self.trackTitle = title.isEmpty ? "Unknown Track" : title
        self.artistName = artist.isEmpty ? appName : artist
        self.artworkURL = art
        self.applyPolledPlayback(position: posSeconds, totalDuration: durSeconds, playing: playing, pollStartDate: pollStartDate)
    }

    nonisolated private static func sendSystemMediaKey(_ keyCode: Int32) {
        func post(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((keyCode << 16) | (down ? 0xa00 : 0xb00))
            if let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ), let cgEvent = event.cgEvent {
                cgEvent.post(tap: .cghidEventTap)
            }
        }
        post(down: true)
        post(down: false)
    }

    nonisolated private static func runProcess(_ path: String, args: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }

    nonisolated private static func runAppleScript(_ script: String, label: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
            process.waitUntilExit()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let errorText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)

            if process.terminationStatus != 0, let errorText, !errorText.isEmpty {
                let lower = errorText.lowercased()
                if !lower.contains("isn't running") &&
                   !lower.contains("isn’t running") &&
                   !lower.contains("-600") &&
                   !lower.contains("procnotfound") {
                    print("[NIRU MediaController \(label) Error]: \(errorText)")
                }
            }
            return (output?.isEmpty == false) ? output : nil
        } catch {
            return nil
        }
    }
}

// MARK: - Compact S3-Sized Customizable Liquid Glass Music Card
struct PurpleMusicPlayerCard: View {
    @ObservedObject var media: MediaController
    @ObservedObject private var settings = IslandSettings.shared
    var accentColor: Color? = nil
    var onInteract: () -> Void = {}

    private let defaultViolet = Color(red: 0.76, green: 0.44, blue: 1.00)
    private let niruSecondary = Color(red: 0.84, green: 0.82, blue: 0.92)

    private var themeColor: Color {
        accentColor ?? (settings.usePerTabColors ? defaultViolet : settings.accentColor)
    }

    var body: some View {
        HStack(spacing: 10) {
            artworkBox
                .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 2) {
                Text(media.trackTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Text(media.artistName)
                        .font(.system(size: 10.5))
                        .foregroundStyle(niruSecondary)
                        .lineLimit(1)

                    if media.isPlaying {
                        Image(systemName: "waveform")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.green)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                GlassCircleButton(icon: "backward.end.fill", size: 26, iconSize: 10, activeColor: themeColor) {
                    onInteract()
                    media.previousTrack()
                }

                GlassCircleButton(
                    icon: media.isPlaying ? "pause.fill" : "play.fill",
                    size: 32,
                    iconSize: 12,
                    isActive: media.isPlaying,
                    activeColor: themeColor
                ) {
                    onInteract()
                    media.playPause()
                }

                GlassCircleButton(icon: "forward.end.fill", size: 26, iconSize: 10, activeColor: themeColor) {
                    onInteract()
                    media.nextTrack()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .liquidGlassCard(isHighlighted: media.isPlaying, highlightColor: themeColor)
    }

    @ViewBuilder
    private var artworkBox: some View {
        if let urlString = media.artworkURL, let url = URL(string: urlString) {
            AsyncImage(url: url) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                fallbackArtwork
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.white.opacity(settings.glassRimOpacity * 0.7), lineWidth: 1)
            )
        } else {
            fallbackArtwork
        }
    }

    private var fallbackArtwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(themeColor.opacity(0.18))
            Image(systemName: "music.note")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(themeColor)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.white.opacity(settings.glassRimOpacity * 0.7), lineWidth: 1)
        )
    }

    private func formatTimestamp(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds > 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Live Music Side-Wings (Shown Automatically When Collapsed & Playing)
struct LiveMusicWingsView: View {
    @ObservedObject var media: MediaController
    let accentColor: Color
    let notchWidth: CGFloat
    let notchHeight: CGFloat

    @State private var animateBars = false

    var body: some View {
        HStack(spacing: 0) {
            // Left Wing: Mini Album Artwork or Music Icon
            Group {
                if let urlString = media.artworkURL, let url = URL(string: urlString) {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        fallbackIcon
                    }
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.white.opacity(0.3), lineWidth: 0.8)
                    )
                } else {
                    fallbackIcon
                }
            }
            .frame(width: 56, height: max(38, notchHeight))

            // Center Spacer behind physical notch
            Spacer(minLength: notchWidth)

            // Right Wing: Animated 4-Bar Mini Equalizer
            HStack(spacing: 2.5) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.white, accentColor],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 2.5, height: barHeight(for: index))
                        .animation(
                            .easeInOut(duration: 0.30 + Double(index) * 0.08)
                                .repeatForever(autoreverses: true),
                            value: animateBars
                        )
                }
            }
            .frame(width: 56, height: max(38, notchHeight))
        }
        .onAppear { animateBars = true }
    }

    private var fallbackIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(accentColor.opacity(0.25))
            Image(systemName: "music.note")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(accentColor)
        }
        .frame(width: 22, height: 22)
    }

    private func barHeight(for index: Int) -> CGFloat {
        let high: [CGFloat] = [14, 8, 16, 10]
        let low: [CGFloat] = [6, 15, 7, 13]
        return animateBars ? high[index] : low[index]
    }
}
