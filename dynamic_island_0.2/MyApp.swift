import AppKit
import SwiftUI

@main
struct MyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            SettingsView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?
    var statusItem: NSStatusItem?
    var panel: NSPanel!
    var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self

        setupFloatingPanel()
        setupMenuBarItem()
        // Settings stays closed on startup; open anytime from the ✦ menu bar icon or ⚙️ in the notch
    }

    private func setupFloatingPanel() {
        let panelWidth: CGFloat = 680
        let panelHeight: CGFloat = 320

        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true

        let hostingView = NSHostingView(rootView: ContentView())
        panel.contentView = hostingView

        positionAtTopCenter()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(positionAtTopCenter),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }
    private func setupMenuBarIcon() {
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            if let button = statusItem?.button {
                button.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "NIRU")
            }

            let menu = NSMenu()
            menu.addItem(NSMenuItem(title: "Open Book Studio", action: #selector(openBookStudioObjC), keyEquivalent: "b"))
            menu.addItem(NSMenuItem(title: "NIRU Settings...", action: #selector(openSettingsObjC), keyEquivalent: ","))
            menu.addItem(.separator())
            menu.addItem(NSMenuItem(title: "Quit NIRU", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

            statusItem?.menu = menu
        }

        @objc private func openBookStudioObjC() {
            openBookStudio()
        }

        @objc private func openSettingsObjC() {
            openSettings()
        }
    private func setupMenuBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "NIRU Dynamic Island")
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "NIRU Settings...", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Toggle Dynamic Island", action: #selector(toggleIslandEnabled), keyEquivalent: "t"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit NIRU", action: #selector(quitApp), keyEquivalent: "q"))
        statusItem?.menu = menu
    }

    @objc func openSettings() {
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 480),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "NIRU Dynamic Island Settings"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView())
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = window
    }

    @objc private func toggleIslandEnabled() {
        Task { @MainActor in
            IslandSettings.shared.isEnabled.toggle()
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    @objc private func positionAtTopCenter() {
        guard let screen = NSScreen.main else { return }
        let screenFrame = screen.frame
        let x = screenFrame.midX - (panel.frame.width / 2)
        let y = screenFrame.maxY - panel.frame.height
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}
