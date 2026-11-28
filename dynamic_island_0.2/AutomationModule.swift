import AppKit
import SwiftUI

// MARK: - Structured Command Returned by Gemini AI
struct AIActionCommand: Codable {
    let reply: String
    let action: String
    let target: String
}

// MARK: - macOS Voice Automation Engine
@MainActor
enum AutomationEngine {
    static func execute(
        _ cmd: AIActionCommand,
        controls: SystemControlManager,
        productivity: ProductivityManager
    ) -> NotchAlert? {
        let action = cmd.action.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let target = cmd.target.trimmingCharacters(in: .whitespacesAndNewlines)

        switch action {
        case "open_app":
            guard !target.isEmpty else { return nil }
            runShell("/usr/bin/open", args: ["-a", target])
            return NotchAlert(
                leftIcon: "app.badge.checkmark.fill",
                leftColor: .cyan,
                rightIcon: "checkmark.circle.fill",
                rightColor: .green,
                title: "Opened \(target)",
                subtitle: "AI Automation"
            )

        case "close_app":
            guard !target.isEmpty else { return nil }
            let match = NSWorkspace.shared.runningApplications.first {
                ($0.localizedName ?? "").localizedCaseInsensitiveContains(target)
            }
            if let app = match {
                app.terminate()
            } else {
                runShell("/usr/bin/osascript", args: ["-e", "tell application \"\(target)\" to quit"])
            }
            return NotchAlert(
                leftIcon: "xmark.app.fill",
                leftColor: .red,
                rightIcon: "checkmark.circle.fill",
                rightColor: .green,
                title: "Closed \(target)",
                subtitle: "AI Automation"
            )

        case "open_url":
            guard !target.isEmpty else { return nil }
            let urlStr = target.hasPrefix("http") ? target : "https://\(target)"
            if let url = URL(string: urlStr) {
                NSWorkspace.shared.open(url)
            }
            return NotchAlert(
                leftIcon: "safari.fill",
                leftColor: .blue,
                rightIcon: "checkmark.circle.fill",
                rightColor: .green,
                title: "Launched Website",
                subtitle: target
            )

        case "run_shortcut":
            guard !target.isEmpty else { return nil }
            runShell("/usr/bin/shortcuts", args: ["run", target])
            return NotchAlert(
                leftIcon: "bolt.fill",
                leftColor: .purple,
                rightIcon: "checkmark.circle.fill",
                rightColor: .green,
                title: "Ran Shortcut",
                subtitle: target
            )

        case "toggle_dark_mode":
            runShell("/usr/bin/osascript", args: [
                "-e", "tell app \"System Events\" to tell appearance preferences to set dark mode to not dark mode"
            ])
            return NotchAlert(
                leftIcon: "moon.stars.fill",
                leftColor: .indigo,
                rightIcon: "checkmark.circle.fill",
                rightColor: .green,
                title: "Toggled Dark Mode",
                subtitle: "Appearance"
            )

        case "screenshot":
            let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!
            let filename = "NIRU_Shot_\(Int(Date().timeIntervalSince1970)).png"
            let path = desktop.appendingPathComponent(filename).path
            runShell("/usr/sbin/screencapture", args: ["-i", path])
            return NotchAlert(
                leftIcon: "camera.viewfinder",
                leftColor: .cyan,
                rightIcon: "checkmark.circle.fill",
                rightColor: .green,
                title: "Screenshot Ready",
                subtitle: "Drag to capture → Desktop"
            )

        case "sleep_display":
            runShell("/usr/bin/pmset", args: ["displaysleepnow"])
            return nil

        case "empty_trash":
            runShell("/usr/bin/osascript", args: ["-e", "tell application \"Finder\" to empty trash"])
            return NotchAlert(
                leftIcon: "trash.fill",
                leftColor: .orange,
                rightIcon: "checkmark.circle.fill",
                rightColor: .green,
                title: "Emptied Trash",
                subtitle: "Desktop Action"
            )

        case "set_volume":
            let lower = target.lowercased()
            if lower == "mute" {
                if !controls.isMuted { controls.toggleMute() }
            } else if lower == "unmute" {
                if controls.isMuted { controls.toggleMute() }
            } else if let val = Double(lower) {
                controls.setVolume(val)
            }
            return NotchAlert(
                leftIcon: "speaker.wave.2.fill",
                leftColor: .green,
                rightIcon: "checkmark.circle.fill",
                rightColor: .green,
                title: "Volume Updated",
                subtitle: target
            )

        case "toggle_wifi":
            let lower = target.lowercased()
            if (lower == "on" && !controls.isWifiOn) || (lower == "off" && controls.isWifiOn) || lower.isEmpty {
                controls.toggleWiFi()
            }
            return NotchAlert(
                leftIcon: "wifi",
                leftColor: .blue,
                rightIcon: "checkmark.circle.fill",
                rightColor: .green,
                title: "Wi-Fi Updated",
                subtitle: controls.isWifiOn ? "Wi-Fi On" : "Wi-Fi Off"
            )

        case "start_timer":
            let lower = target.lowercased()
            if lower.contains("study") {
                productivity.selectMode(.study)
            } else if lower.contains("focus") {
                productivity.selectMode(.focus)
            } else if lower.contains("stopwatch") {
                productivity.selectMode(.stopwatch)
            } else if lower.contains("timer") {
                productivity.selectMode(.timer)
            } else {
                productivity.selectMode(.pomodoro)
            }
            productivity.startTimer()
            return NotchAlert(
                leftIcon: productivity.mode.icon,
                leftColor: productivity.mode.color,
                rightIcon: "checkmark.circle.fill",
                rightColor: .green,
                title: "\(productivity.mode.rawValue) Started",
                subtitle: productivity.formattedTime
            )

        case "run_workflow":
            let lower = target.lowercased()
            if lower.contains("study") {
                runShell("/usr/bin/open", args: ["-a", "Notes"])
                runShell("/usr/bin/open", args: ["-a", "Safari"])
                productivity.selectMode(.study)
                productivity.startTimer()
                return NotchAlert(
                    leftIcon: "book.fill",
                    leftColor: .cyan,
                    rightIcon: "checkmark.circle.fill",
                    rightColor: .green,
                    title: "Study Mode Active",
                    subtitle: "Notes + Safari + 50m Timer"
                )
            } else {
                runShell("/usr/bin/open", args: ["-a", "Terminal"])
                runShell("/usr/bin/open", args: ["-a", "Visual Studio Code"])
                if let url = URL(string: "https://github.com") {
                    NSWorkspace.shared.open(url)
                }
                return NotchAlert(
                    leftIcon: "terminal.fill",
                    leftColor: .green,
                    rightIcon: "checkmark.circle.fill",
                    rightColor: .green,
                    title: "Dev Mode Active",
                    subtitle: "VS Code + Terminal + GitHub"
                )
            }

        default:
            return nil
        }
    }

    private static func runShell(_ launchPath: String, args: [String]) {
        Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: launchPath)
            process.arguments = args
            process.standardOutput = Pipe()
            process.standardError = Pipe()
            try? process.run()
        }
    }
}
