import AppKit
import SwiftUI

private enum StudioWindowHolder {
    static var window: NSWindow?
}

extension AppDelegate {
    func openBookStudio() {
        if let existing = StudioWindowHolder.window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "NIRU Book & Writing Studio"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: BookStudioWindowView(studio: WritingStudioManager.shared))

        StudioWindowHolder.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
