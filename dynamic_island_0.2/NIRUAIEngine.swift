import AppKit
import Carbon
import SwiftUI

// MARK: - Global Hotkey Manager (Option + Space to Summon NIRU AI)
@MainActor
final class GlobalAIHotkeyManager {
    static let shared = GlobalAIHotkeyManager()
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    var onTrigger: (() -> Void)?

    func registerOptionSpace() {
        unregister()

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, _, _ in
            Task { @MainActor in
                GlobalAIHotkeyManager.shared.onTrigger?()
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )

        let hotKeyID = EventHotKeyID(signature: OSType(0x4E495255), id: 1) // "NIRU"
        // KeyCode 49 = Space, optionKey = Option modifier
        RegisterEventHotKey(
            49,
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    func unregister() {
        if let hk = hotKeyRef {
            UnregisterEventHotKey(hk)
            hotKeyRef = nil
        }
        if let eh = eventHandlerRef {
            RemoveEventHandler(eh)
            eventHandlerRef = nil
        }
    }
}

// MARK: - Context & Local Spotlight File Search Helper
enum NIRUContextHelper {
    /// Reads frontmost app + safe clipboard text (skips password managers)
    static func currentSystemContext() -> String {
        let activeApp = NSWorkspace.shared.frontmostApplication?.localizedName ?? "Desktop"
        let pb = NSPasteboard.general
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

        var clipSnippet = "Empty"
        if let types = pb.types, !types.contains(concealed),
           let str = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !str.isEmpty {
            clipSnippet = String(str.prefix(300))
        }

        return "Active App: \(activeApp)\nClipboard: \(clipSnippet)"
    }

    /// Fast local Mac file search via Spotlight (mdfind)
    static func searchLocalFile(query: String) -> URL? {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["-name", cleaned]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8) ?? ""
            if let firstPath = output.components(separatedBy: .newlines).first(where: { !$0.isEmpty }) {
                return URL(fileURLWithPath: firstPath)
            }
        } catch {
            return nil
        }
        return nil
    }
}
