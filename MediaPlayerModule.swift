import AppKit
import Combine
import SwiftUI

// MARK: - Rebuilt Media Controller (Spotify, Apple Music, Safari)
@MainActor
final class MediaController: ObservableObject {
    @Published var trackTitle: String = "Not Playing"
    @Published var artistName: String = "Spotify, Music, or Safari"
    @Published var artworkURL: String? = nil
    @Published var isPlaying: Bool = false
    @Published var playbackStatus: String = "Stopped"
    @Published var currentPosition: Double = 0
    @Published var duration: Double = 0
    @Published var activeApp: String? = nil
    @Published var lastError: String? = nil

    private var timer: Timer?

    var accentColor: Color {
        switch activeApp {
        case "Spotify": return .green
        case "Music": return .pink
        case "Safari": return .blue
        default: return .cyan
        }
    }

    var iconName: String {
        activeApp == "Safari" ? "safari.fill" : "music.note"
    }

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    deinit {
        timer?.invalidate()
    }

    func refresh() {
        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }

            let runningIDs = Set(
                NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier }
            )

            // 1. Spotify
            if runningIDs.contains("com.spotify.client") {
                let script = """
                tell application "Spotify"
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
                            set tArt to (artwork url of current track as string)
                        end try
                        try
                            set tPos to (player position as real)
                        end try
                        try
                            set tDur to ((duration of current track as real) / 1000.0)
                        end try
                        return pState & "|||" & tName & "|||" & tArtist & "|||" & tArt & "|||" & (tPos as string) & "|||" & (tDur as string)
                    end if
                end tell
                """
                if let output = Self.runAppleScript(script, label: "Spotify"), !output.isEmpty {
                    await self.applyParsedTrack(output: output, appName: "Spotify")
                    return
                }
            }

            // 2. Apple Music
            if runningIDs.contains("com.apple.Music") {
                let script = """
                tell application "Music"
                    set pState to (player state as string)
                    if pState is "playing" or pState is "paused" then
                        set tName to ""
                        set tArtist to ""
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
                        return pState & "|||" & tName & "|||" & tArtist & "||||||" & (tPos as string) & "|||" & (tDur as string)
                    end if
                end tell
                """
                if let output = Self.runAppleScript(script, label: "Music"), !output.isEmpty {
                    await self.applyParsedTrack(output: output, appName: "Music")
                    return
                }
            }

            // 3. Safari
            if runningIDs.contains("com.apple.Safari") {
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
                            self.isPlaying = true
                            self.playbackStatus = "Playing"
                            self.trackTitle = cleanTitle.isEmpty ? "Safari Media" : cleanTitle
                            self.artistName = parts[1]
                            self.artworkURL = nil
                            self.currentPosition = 0
                            self.duration = 0
                            self.lastError = nil
                        }
                        return
                    }
                }
            }

            await MainActor.run {
                self.activeApp = nil
                self.isPlaying = false
                self.playbackStatus = "Stopped"
                self.trackTitle = "Not Playing"
                self.artistName = "Spotify, Music, or Safari"
                self.artworkURL = nil
                self.currentPosition = 0
                self.duration = 0
            }
        }
    }

    func playPause() {
        guard let app = activeApp else {
            refresh()
            return
        }

        if app == "Safari" {
            Self.sendSystemMediaKey(16)
            isPlaying.toggle()
            playbackStatus = isPlaying ? "Playing" : "Paused"
        } else {
            sendAppCommand("playpause", app: app)
        }
    }

    func nextTrack() {
        guard let app = activeApp else { return }
        if app == "Safari" {
            Self.sendSystemMediaKey(17)
        } else {
            sendAppCommand("next track", app: app)
        }
    }

    func previousTrack() {
        guard let app = activeApp else { return }
        if app == "Safari" {
            Self.sendSystemMediaKey(18)
        } else {
            sendAppCommand("previous track", app: app)
        }
    }

    func scrub(to position: Double) {
        currentPosition = position
        guard let app = activeApp, app == "Spotify" || app == "Music" else { return }
        Task.detached(priority: .userInitiated) {
            _ = Self.runAppleScript("tell application \"\(app)\" to set player position to \(position)", label: "Seek")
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
    private func applyParsedTrack(output: String, appName: String) {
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
        let pos = (parts.count >= 5) ? (Double(parts[4]) ?? 0) : 0
        let dur = (parts.count >= 6) ? (Double(parts[5]) ?? 0) : 0

        self.activeApp = appName
        self.isPlaying = playing
        self.playbackStatus = statusLabel
        self.trackTitle = title.isEmpty ? "Unknown Track" : title
        self.artistName = artist.isEmpty ? appName : artist
        self.artworkURL = art
        self.currentPosition = max(0, pos)
        self.duration = max(0, dur)
        self.lastError = nil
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
                print("[NIRU MediaController \(label) Error]: \(errorText)")
            }
            return (output?.isEmpty == false) ? output : nil
        } catch {
            print("[NIRU MediaController \(label) Launch Error]: \(error.localizedDescription)")
            return nil
        }
    }
}
