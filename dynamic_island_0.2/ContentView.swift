import AppKit
import ApplicationServices
import AVFoundation
import Carbon
import Combine
import CoreAudio
import CoreMediaIO
import IOBluetooth
import IOKit.ps
import ServiceManagement
import Speech
import SwiftUI
import UniformTypeIdentifiers

// MARK: - NIRU Island States
enum IslandState: String, Equatable, CaseIterable {
    case s1Collapsed = "Hidden"
    case s2Voice = "AI"
    case s3Tray = "Tray"
    case s4Music = "Music"
    case s5Home = "Home"
    case s6ControlCenter = "Control"
    case s7Alert = "Alert"
    case s8Focus = "Focus"

    static var s5Focus: IslandState { .s8Focus }

    var themeColor: Color {
        switch self {
        case .s1Collapsed: return Color(red: 0.72, green: 0.42, blue: 1.0)
        case .s2Voice: return Color(red: 0.20, green: 0.85, blue: 1.0)       // Neon Cyan
        case .s3Tray: return Color(red: 0.32, green: 0.62, blue: 1.0)        // Electric Blue
        case .s4Music: return Color(red: 0.78, green: 0.42, blue: 1.0)       // Electric Violet
        case .s5Home: return Color(red: 0.56, green: 0.45, blue: 1.0)        // Deep Indigo
        case .s6ControlCenter: return Color(red: 0.22, green: 0.88, blue: 0.62) // Emerald
        case .s7Alert: return Color(red: 0.95, green: 0.45, blue: 0.85)      // Magenta
        case .s8Focus: return Color(red: 1.0, green: 0.62, blue: 0.25)       // Vibrant Amber
        }
    }
}

// MARK: - Side-of-Notch Wing Alert Model
struct NotchAlert: Equatable {
    let leftIcon: String
    let leftColor: Color
    let rightIcon: String
    let rightColor: Color
    let title: String
    let subtitle: String
    var fileURL: URL? = nil
    var rightText: String? = nil
    var progress: Double? = nil
}

// MARK: - Live Customizable Metal-Accelerated Liquid Edge Glow
struct LiquidEdgeGlowView: View {
    @ObservedObject private var settings = IslandSettings.shared

    let cornerRadius: CGFloat
    let isIntense: Bool
    let isEnabled: Bool
    let overrideColor: Color?

    @State private var rotation: Double = 0
    @State private var breathe: Bool = false

    private var gradientColors: [Color] {
        let base = overrideColor ?? settings.accentColor
        return [base, .purple, .cyan, base.opacity(0.85), base]
    }

    var body: some View {
        let baseLine = CGFloat(settings.glowLineWidth)
        let baseBlur = CGFloat(settings.glowBlurRadius)
        let breathingActive = settings.glowBreathingEnabled && breathe

        ZStack {
            if isEnabled {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: gradientColors),
                            center: .center,
                            angle: .degrees(rotation)
                        ),
                        lineWidth: isIntense ? baseLine * 1.55 : baseLine
                    )
                    .blur(radius: isIntense ? baseBlur * 1.4 : baseBlur)
                    .opacity(breathingActive ? (isIntense ? 0.95 : 0.70) : (isIntense ? 0.65 : 0.42))

                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: gradientColors),
                            center: .center,
                            angle: .degrees(rotation)
                        ),
                        lineWidth: isIntense ? max(1.6, baseLine * 0.65) : max(1.0, baseLine * 0.45)
                    )
                    .opacity(isIntense ? 0.98 : 0.78)
            }
        }
        .drawingGroup()
        .onAppear {
            startAnimations()
        }
        .onChange(of: settings.glowRotationSpeed) { _, _ in
            rotation = 0
            startAnimations()
        }
    }

    private func startAnimations() {
        let duration = max(1.2, settings.glowRotationSpeed)
        withAnimation(.linear(duration: duration).repeatForever(autoreverses: false)) {
            rotation = 360
        }
        withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
            breathe = true
        }
    }
}

// MARK: - Live Customizable Frosted Glass Pill Navigation Bar
struct GlassNavTabItem: Identifiable {
    let id: IslandState
    let icon: String
    let badgeCount: Int
}

struct GlassPillTabBar: View {
    @ObservedObject private var settings = IslandSettings.shared

    let items: [GlassNavTabItem]
    let selectedState: IslandState
    var onSelect: (IslandState) -> Void

    @Namespace private var pillNamespace
    @State private var hoveredID: IslandState? = nil

    private func tint(for state: IslandState) -> Color {
        settings.usePerTabColors ? state.themeColor : settings.accentColor
    }

    var body: some View {
        let activeTint = tint(for: selectedState)
        let rim = settings.glassRimOpacity

        HStack(spacing: 3) {
            ForEach(items) { item in
                let isSelected = (selectedState == item.id)
                let isHovered = (hoveredID == item.id && settings.enableButtonHoverPhysics)
                let itemTint = tint(for: item.id)

                Button {
                    withAnimation(settings.islandSpring) {
                        onSelect(item.id)
                    }
                } label: {
                    ZStack(alignment: .topTrailing) {
                        ZStack {
                            if isSelected {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [itemTint.opacity(0.45), itemTint.opacity(0.18)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .overlay(
                                        Circle()
                                            .stroke(
                                                LinearGradient(
                                                    colors: [Color.white.opacity(min(1.0, rim * 1.5)), itemTint.opacity(0.55)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                ),
                                                lineWidth: 1.1
                                            )
                                    )
                                    .shadow(color: settings.showShadows ? itemTint.opacity(0.45) : .clear, radius: 6, y: 2)
                                    .matchedGeometryEffect(id: "activeGlassBubble", in: pillNamespace)
                            } else if isHovered {
                                Circle()
                                    .fill(Color.white.opacity(0.10))
                            }

                            Image(systemName: item.icon)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(isSelected ? .white : (isHovered ? .white.opacity(0.9) : Color.white.opacity(0.62)))
                                .scaleEffect(isHovered && !isSelected ? 1.08 : 1.0)
                        }
                        .frame(width: 30, height: 30)

                        if item.badgeCount > 0 {
                            Text("\(item.badgeCount)")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(itemTint))
                                .offset(x: 2, y: -2)
                        }
                    }
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    guard settings.enableButtonHoverPhysics else { return }
                    withAnimation(.easeOut(duration: 0.15)) {
                        hoveredID = hovering ? item.id : (hoveredID == item.id ? nil : hoveredID)
                    }
                }
                .help(item.id.rawValue)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [activeTint.opacity(settings.glassBloomIntensity * 0.4), Color.black.opacity(settings.glassTintOpacity)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .overlay(
                    Capsule()
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(rim), activeTint.opacity(rim * 0.8), Color.white.opacity(rim * 0.2)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
        )
        .shadow(color: settings.showShadows ? activeTint.opacity(0.22) : .clear, radius: 10, y: 3)
    }
}

// MARK: - macOS Notification Center Mirror (WhatsApp, Telegram, Gmail, AirDrop, Apps)
@MainActor
final class NotificationCenterMirror: ObservableObject {
    @Published var isAccessibilityGranted: Bool = AXIsProcessTrusted()
    var onNotification: ((NotchAlert) -> Void)?

    private var timer: Timer?
    private var lastBannerSignature: String = ""

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollNotificationCenter()
            }
        }
    }

    deinit {
        timer?.invalidate()
    }

    func requestAccessibilityPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        isAccessibilityGranted = AXIsProcessTrustedWithOptions(options)
    }

    private func pollNotificationCenter() {
        guard IslandSettings.shared.mirrorAppNotifications else { return }
        let trusted = AXIsProcessTrusted()
        if trusted != isAccessibilityGranted {
            isAccessibilityGranted = trusted
        }
        guard trusted else { return }

        guard let ncApp = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == "com.apple.notificationcenterui"
        }) else { return }

        let appElement = AXUIElementCreateApplication(ncApp.processIdentifier)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement], !windows.isEmpty else {
            lastBannerSignature = ""
            return
        }

        var collectedTexts: [String] = []
        for window in windows {
            extractStaticTexts(from: window, into: &collectedTexts, depth: 0)
        }

        let ignored: Set<String> = ["Close", "Options", "Reply", "Clear All", "Notification Center"]
        let meaningful = collectedTexts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !ignored.contains($0) }

        guard !meaningful.isEmpty else {
            lastBannerSignature = ""
            return
        }

        let title = meaningful.first ?? "Notification"
        let body = meaningful.dropFirst().joined(separator: " · ")
        let signature = "\(title)|\(body)"

        guard signature != lastBannerSignature else { return }
        lastBannerSignature = signature

        let combined = signature.lowercased()
        let (icon, color): (String, Color) = {
            if combined.contains("airdrop") {
                return ("airdrop", .blue)
            } else if combined.contains("whatsapp") {
                return ("message.fill", .green)
            } else if combined.contains("telegram") {
                return ("paperplane.fill", .blue)
            } else if combined.contains("gmail") || combined.contains("mail") {
                return ("envelope.fill", .red)
            } else if combined.contains("missed call") || combined.contains("facetime") {
                return ("phone.arrow.down.left.fill", .red)
            } else if combined.contains("calendar") {
                return ("calendar", .orange)
            } else {
                return ("bell.badge.fill", .cyan)
            }
        }()

        onNotification?(
            NotchAlert(
                leftIcon: icon,
                leftColor: color,
                rightIcon: "checkmark.circle.fill",
                rightColor: .green,
                title: title,
                subtitle: body.isEmpty ? "New Notification" : body
            )
        )
    }

    private func extractStaticTexts(from element: AXUIElement, into results: inout [String], depth: Int) {
        guard depth < 8 else { return }

        var roleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
        let role = roleRef as? String ?? ""

        if role == (kAXStaticTextRole as String) {
            var valueRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &valueRef) == .success,
               let text = valueRef as? String, !text.isEmpty {
                results.append(text)
            }
        }

        var childrenRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
           let children = childrenRef as? [AXUIElement] {
            for child in children {
                extractStaticTexts(from: child, into: &results, depth: depth + 1)
            }
        }
    }
}

// MARK: - Native Event-Driven Downloads Folder Monitor (Zero Idle Polling)
@MainActor
final class DownloadsMonitor: ObservableObject {
    var onDownloadComplete: ((NotchAlert) -> Void)?

    private var fileDescriptor: CInt = -1
    private var dispatchSource: DispatchSourceFileSystemObject?
    private let monitorQueue = DispatchQueue(label: "niru.downloads.monitor", qos: .utility)
    private var debounceTask: Task<Void, Never>?
    private var knownFiles: Set<String> = []
    private let downloadsURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first

    init() {
        knownFiles = currentCompletedFiles()
        startMonitoring()
    }

    deinit {
        debounceTask?.cancel()
        dispatchSource?.cancel()
    }

    private func startMonitoring() {
        guard let url = downloadsURL else { return }
        fileDescriptor = open(url.path, O_EVTONLY)
        guard fileDescriptor >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fileDescriptor,
            eventMask: [.write, .rename],
            queue: monitorQueue
        )

        source.setEventHandler { [weak self] in
            Task { @MainActor in
                self?.scheduleCheck()
            }
        }

        let fd = fileDescriptor
        source.setCancelHandler {
            close(fd)
        }

        dispatchSource = source
        source.resume()
    }

    private func scheduleCheck() {
        debounceTask?.cancel()
        debounceTask = Task {
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            checkDownloads()
        }
    }

    private func currentCompletedFiles() -> Set<String> {
        guard let url = downloadsURL,
              let items = try? FileManager.default.contentsOfDirectory(atPath: url.path) else {
            return []
        }
        let filtered = items.filter { name in
            !name.hasPrefix(".") &&
            !name.hasSuffix(".download") &&
            !name.hasSuffix(".crdownload") &&
            !name.hasSuffix(".part") &&
            !name.hasSuffix(".tmp")
        }
        return Set(filtered)
    }

    private func checkDownloads() {
        let current = currentCompletedFiles()
        let added = current.subtracting(knownFiles)
        knownFiles = current

        if let newest = added.first, let folder = downloadsURL {
            let fileURL = folder.appendingPathComponent(newest)
            onDownloadComplete?(
                NotchAlert(
                    leftIcon: "arrow.down.circle.fill",
                    leftColor: .cyan,
                    rightIcon: "checkmark.circle.fill",
                    rightColor: .green,
                    title: "Download Complete",
                    subtitle: newest,
                    fileURL: fileURL
                )
            )
        }
    }
}

// MARK: - System Status Monitor (Idle-Optimized)
@MainActor
final class SystemStatusManager: ObservableObject {
    @Published var isCapsLockOn: Bool = false
    @Published var keyboardLanguage: String = "ABC"
    @Published var isBluetoothOn: Bool = false
    @Published var connectedAudioDevice: String? = nil
    @Published var isMicInUse: Bool = false
    @Published var isCameraInUse: Bool = false

    var onAlert: ((NotchAlert) -> Void)?

    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var pollTimer: Timer?
    private var lastConnectedDevice: String? = nil

    init() {
        isCapsLockOn = NSEvent.modifierFlags.contains(.capsLock)
        refreshAll()

        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let caps = event.modifierFlags.contains(.capsLock)
            Task { @MainActor in
                self?.handleCapsLockChange(caps)
            }
        }

        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let caps = event.modifierFlags.contains(.capsLock)
            Task { @MainActor in
                self?.handleCapsLockChange(caps)
            }
            return event
        }
    }

    deinit {
        if let m = globalFlagsMonitor { NSEvent.removeMonitor(m) }
        if let m = localFlagsMonitor { NSEvent.removeMonitor(m) }
        pollTimer?.invalidate()
    }

    func setPollingActive(_ active: Bool) {
        pollTimer?.invalidate()
        pollTimer = nil
        if active {
            refreshAll()
            pollTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshAll()
                }
            }
        }
    }

    private func handleCapsLockChange(_ newCapsState: Bool) {
        guard newCapsState != isCapsLockOn else { return }
        isCapsLockOn = newCapsState
        onAlert?(
            NotchAlert(
                leftIcon: newCapsState ? "capslock.fill" : "capslock",
                leftColor: newCapsState ? .yellow : .gray,
                rightIcon: newCapsState ? "checkmark.circle.fill" : "xmark.circle.fill",
                rightColor: newCapsState ? .green : .gray,
                title: newCapsState ? "Caps Lock On" : "Caps Lock Off",
                subtitle: "Keyboard"
            )
        )
    }

    func refreshAll() {
        updateKeyboardLanguage()
        updateBluetooth()
        isMicInUse = Self.checkMicRunning()
        isCameraInUse = Self.checkCameraRunning()
    }

    private func updateKeyboardLanguage() {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyLocalizedName) else {
            return
        }
        let name = Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
        keyboardLanguage = name
    }

    private func updateBluetooth() {
        if let controller = IOBluetoothHostController.default() {
            isBluetoothOn = (controller.powerState == kBluetoothHCIPowerStateON)
        } else {
            isBluetoothOn = false
        }

        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let connected = paired.filter { $0.isConnected() }

        let preferred = connected.first(where: {
            let name = ($0.name ?? "").lowercased()
            return name.contains("airpods") || name.contains("buds") || name.contains("headphone") || name.contains("beats") || name.contains("sony") || name.contains("audio")
        }) ?? connected.first

        let deviceName = preferred?.name
        connectedAudioDevice = deviceName

        if let deviceName, deviceName != lastConnectedDevice {
            let isAirPods = deviceName.lowercased().contains("airpods")
            onAlert?(
                NotchAlert(
                    leftIcon: isAirPods ? "airpodspro" : "headphones",
                    leftColor: .white,
                    rightIcon: "checkmark.circle.fill",
                    rightColor: .green,
                    title: deviceName,
                    subtitle: "Bluetooth Connected"
                )
            )
        }
        lastConnectedDevice = deviceName
    }

    nonisolated private static func checkMicRunning() -> Bool {
        var defaultInputID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &defaultInputID
        )
        guard status == noErr, defaultInputID != kAudioObjectUnknown else { return false }

        var isRunning: UInt32 = 0
        var runSize = UInt32(MemoryLayout<UInt32>.size)
        var runAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let runStatus = AudioObjectGetPropertyData(
            defaultInputID,
            &runAddress,
            0,
            nil,
            &runSize,
            &isRunning
        )
        return runStatus == noErr && isRunning != 0
    }

    nonisolated private static func checkCameraRunning() -> Bool {
        var propAddress = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )

        var dataSize: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &propAddress, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return false
        }

        let count = Int(dataSize) / MemoryLayout<CMIODeviceID>.size
        var devices = Array(repeating: CMIODeviceID(0), count: count)
        var dataUsed: UInt32 = 0

        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &propAddress, 0, nil, dataSize, &dataUsed, &devices) == noErr else {
            return false
        }

        var runAddress = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )

        for device in devices {
            var isRunning: UInt32 = 0
            var runUsed: UInt32 = 0
            let runSize = UInt32(MemoryLayout<UInt32>.size)
            if CMIOObjectGetPropertyData(device, &runAddress, 0, nil, runSize, &runUsed, &isRunning) == noErr,
               isRunning != 0 {
                return true
            }
        }
        return false
    }
}

// MARK: - Real macOS Wi-Fi & Audio Controller
@MainActor
final class SystemControlManager: ObservableObject {
    @Published var isWifiOn: Bool = true
    @Published var volume: Double = 50
    @Published var isMuted: Bool = false
    @Published var wifiNetworkName: String = "Connected"

    init() {
        refresh()
    }

    func refresh() {
        let wifiEnabled = MacWiFiControl.isPowerOn()
        let wifiName = MacWiFiControl.networkName()
        let currentVol = MacAudioControl.getVolume() * 100.0
        let muted = !MacAudioControl.isEffectivelyUnmuted()

        Task { @MainActor in
            self.isWifiOn = wifiEnabled
            self.wifiNetworkName = wifiName
            self.volume = currentVol
            self.isMuted = muted
        }
    }

    func toggleWiFi() {
        let targetOn = !isWifiOn
        isWifiOn = targetOn
        MacWiFiControl.setPower(targetOn)
        wifiNetworkName = MacWiFiControl.networkName()
    }

    func toggleMute() {
        let targetMuted = !isMuted
        isMuted = targetMuted
        MacAudioControl.setMuted(targetMuted)
    }

    func setVolume(_ newValue: Double) {
        let clamped = min(max(newValue, 0), 100)
        volume = clamped
        if clamped > 0 && isMuted {
            isMuted = false
            MacAudioControl.setMuted(false)
        }
        MacAudioControl.setVolume(clamped / 100.0)
    }
}

// MARK: - Live macOS System Monitor (Idle-Optimized)
@MainActor
final class SystemMonitor: ObservableObject {
    @Published var timeString: String = ""
    @Published var dateString: String = ""
    @Published var batteryLevel: Int = 100
    @Published var isCharging: Bool = false
    @Published var hasBattery: Bool = true
    @Published var cpuUsage: Double = 0.0
    @Published var ramUsedGB: Double = 0.0
    @Published var ramTotalGB: Double = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0

    var onLowBatteryAlert: ((NotchAlert) -> Void)?

    private var timer: Timer?
    private var previousCPUInfo = host_cpu_load_info()
    private var hasPreviousCPU = false
    private var didAlertLowBattery = false
    private var didAlertHighCPU = false

    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f
    }()

    private let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE, MMM d"
        return f
    }()

    var ramUsageFraction: Double {
        guard ramTotalGB > 0 else { return 0 }
        return min(max(ramUsedGB / ramTotalGB, 0), 1)
    }

    init() {
        refresh()
        setPollingActive(false)
    }

    deinit {
        timer?.invalidate()
    }

    func setPollingActive(_ active: Bool) {
        timer?.invalidate()
        timer = nil
        if active {
            refresh()
            timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.refresh()
                }
            }
        } else {
            timer = Timer.scheduledTimer(withTimeInterval: 20.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.updateBattery()
                }
            }
        }
    }

    func refresh() {
        let now = Date()
        timeString = timeFormatter.string(from: now)
        dateString = dateFormatter.string(from: now)
        updateBattery()
        updateCPU()
        updateRAM()
    }

    private func updateBattery() {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef],
              let firstSource = sources.first,
              let desc = IOPSGetPowerSourceDescription(snapshot, firstSource)?.takeUnretainedValue() as? [String: Any] else {
            hasBattery = false
            return
        }

        hasBattery = true
        if let current = desc[kIOPSCurrentCapacityKey as String] as? Int,
           let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int, maxCap > 0 {
            batteryLevel = Int((Double(current) / Double(maxCap)) * 100.0)
        }
        if let charging = desc[kIOPSIsChargingKey as String] as? Bool {
            isCharging = charging
        }

        if batteryLevel <= 20 && !isCharging {
            if !didAlertLowBattery {
                didAlertLowBattery = true
                onLowBatteryAlert?(
                    NotchAlert(
                        leftIcon: "battery.25",
                        leftColor: .red,
                        rightIcon: "exclamationmark.circle.fill",
                        rightColor: .red,
                        title: "Low Battery (\(batteryLevel)%)",
                        subtitle: "Plug in your MacBook",
                        rightText: "\(batteryLevel)%",
                        progress: Double(batteryLevel) / 100.0
                    )
                )
            }
        } else {
            didAlertLowBattery = false
        }
    }

    private func updateCPU() {
        var size = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        var cpuInfo = host_cpu_load_info()

        let result = withUnsafeMutablePointer(to: &cpuInfo) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &size)
            }
        }

        guard result == KERN_SUCCESS else { return }

        if hasPreviousCPU {
            let userDiff = Double(cpuInfo.cpu_ticks.0 - previousCPUInfo.cpu_ticks.0)
            let sysDiff = Double(cpuInfo.cpu_ticks.1 - previousCPUInfo.cpu_ticks.1)
            let idleDiff = Double(cpuInfo.cpu_ticks.2 - previousCPUInfo.cpu_ticks.2)
            let niceDiff = Double(cpuInfo.cpu_ticks.3 - previousCPUInfo.cpu_ticks.3)
            let total = userDiff + sysDiff + idleDiff + niceDiff
            if total > 0 {
                cpuUsage = min(max((userDiff + sysDiff + niceDiff) / total, 0), 1)
                if cpuUsage >= 0.88 {
                    if !didAlertHighCPU {
                        didAlertHighCPU = true
                        onLowBatteryAlert?(
                            NotchAlert(
                                leftIcon: "flame.fill",
                                leftColor: .red,
                                rightIcon: "cpu.fill",
                                rightColor: .orange,
                                title: "High CPU Load",
                                subtitle: "System under heavy load",
                                rightText: "\(Int(cpuUsage * 100))%",
                                progress: cpuUsage
                            )
                        )
                    }
                } else if cpuUsage < 0.70 {
                    didAlertHighCPU = false
                }
            }
        }

        previousCPUInfo = cpuInfo
        hasPreviousCPU = true
    }

    private func updateRAM() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)

        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }

        guard result == KERN_SUCCESS else { return }

        let pageSize = UInt64(vm_kernel_page_size)
        let active = UInt64(stats.active_count) * pageSize
        let wired = UInt64(stats.wire_count) * pageSize
        let compressed = UInt64(stats.compressor_page_count) * pageSize
        ramUsedGB = Double(active + wired + compressed) / 1_073_741_824.0
    }

    func openApp(bundleIdentifier: String) {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

// MARK: - Complete Persistent Settings Store (Live Synced Across All Views)
@MainActor
final class IslandSettings: ObservableObject {
    static let shared = IslandSettings()

    @Published var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: "niru_isEnabled") }
    }
    @Published var hoverDelay: Double {
        didSet { UserDefaults.standard.set(hoverDelay, forKey: "niru_hoverDelay") }
    }
    @Published var autoCollapseSeconds: Double {
        didSet { UserDefaults.standard.set(autoCollapseSeconds, forKey: "niru_autoCollapse") }
    }
    @Published var defaultOpenTab: String {
        didSet { UserDefaults.standard.set(defaultOpenTab, forKey: "niru_defaultTab") }
    }
    @Published var mirrorAppNotifications: Bool {
        didSet { UserDefaults.standard.set(mirrorAppNotifications, forKey: "niru_mirrorNotifications") }
    }

    @Published var accentColorName: String {
        didSet { UserDefaults.standard.set(accentColorName, forKey: "niru_accentColor") }
    }
    @Published var usePerTabColors: Bool {
        didSet { UserDefaults.standard.set(usePerTabColors, forKey: "niru_usePerTabColors") }
    }
    @Published var glassTintOpacity: Double {
        didSet { UserDefaults.standard.set(glassTintOpacity, forKey: "niru_glassTintOpacity") }
    }
    @Published var glassBloomIntensity: Double {
        didSet { UserDefaults.standard.set(glassBloomIntensity, forKey: "niru_glassBloomIntensity") }
    }
    @Published var glassRimOpacity: Double {
        didSet { UserDefaults.standard.set(glassRimOpacity, forKey: "niru_glassRimOpacity") }
    }
    @Published var glassCardCornerRadius: Double {
        didSet { UserDefaults.standard.set(glassCardCornerRadius, forKey: "niru_glassCardCornerRadius") }
    }
    @Published var showShadows: Bool {
        didSet { UserDefaults.standard.set(showShadows, forKey: "niru_showShadows") }
    }

    @Published var showBorderGlow: Bool {
        didSet { UserDefaults.standard.set(showBorderGlow, forKey: "niru_borderGlow") }
    }
    @Published var glowLineWidth: Double {
        didSet { UserDefaults.standard.set(glowLineWidth, forKey: "niru_glowLineWidth") }
    }
    @Published var glowBlurRadius: Double {
        didSet { UserDefaults.standard.set(glowBlurRadius, forKey: "niru_glowBlurRadius") }
    }
    @Published var glowRotationSpeed: Double {
        didSet { UserDefaults.standard.set(glowRotationSpeed, forKey: "niru_glowRotationSpeed") }
    }
    @Published var glowBreathingEnabled: Bool {
        didSet { UserDefaults.standard.set(glowBreathingEnabled, forKey: "niru_glowBreathingEnabled") }
    }

    @Published var cornerRadius: Double {
        didSet { UserDefaults.standard.set(cornerRadius, forKey: "niru_cornerRadius") }
    }
    @Published var islandWidthScale: Double {
        didSet { UserDefaults.standard.set(islandWidthScale, forKey: "niru_islandWidthScale") }
    }
    @Published var springResponse: Double {
        didSet { UserDefaults.standard.set(springResponse, forKey: "niru_springResponse") }
    }
    @Published var springDamping: Double {
        didSet { UserDefaults.standard.set(springDamping, forKey: "niru_springDamping") }
    }
    @Published var enableButtonHoverPhysics: Bool {
        didSet { UserDefaults.standard.set(enableButtonHoverPhysics, forKey: "niru_enableButtonHoverPhysics") }
    }

    @Published var showMusicTab: Bool {
        didSet { UserDefaults.standard.set(showMusicTab, forKey: "niru_showMusic") }
    }
    @Published var showAITab: Bool {
        didSet { UserDefaults.standard.set(showAITab, forKey: "niru_showAI") }
    }
    @Published var showTrayTab: Bool {
        didSet { UserDefaults.standard.set(showTrayTab, forKey: "niru_showTray") }
    }
    @Published var showFocusTab: Bool {
        didSet { UserDefaults.standard.set(showFocusTab, forKey: "niru_showFocus") }
    }
    @Published var showHomeTab: Bool {
        didSet { UserDefaults.standard.set(showHomeTab, forKey: "niru_showHome") }
    }
    @Published var showControlTab: Bool {
        didSet { UserDefaults.standard.set(showControlTab, forKey: "niru_showControl") }
    }

    @Published var wingWidth: Double {
        didSet { UserDefaults.standard.set(wingWidth, forKey: "niru_wing_width") }
    }
    @Published var wingStyle: String {
        didSet { UserDefaults.standard.set(wingStyle, forKey: "niru_wing_style") }
    }
    @Published var showMusicWings: Bool {
        didSet { UserDefaults.standard.set(showMusicWings, forKey: "niru_wing_music") }
    }
    @Published var showTimerWings: Bool {
        didSet { UserDefaults.standard.set(showTimerWings, forKey: "niru_wing_timer") }
    }
    @Published var showAIWings: Bool {
        didSet { UserDefaults.standard.set(showAIWings, forKey: "niru_wing_ai") }
    }
    @Published var showHardwareHUDWings: Bool {
        didSet { UserDefaults.standard.set(showHardwareHUDWings, forKey: "niru_wing_hardware") }
    }
    @Published var showClipboardScreenshotWings: Bool {
        didSet { UserDefaults.standard.set(showClipboardScreenshotWings, forKey: "niru_wing_clip_shot") }
    }
    @Published var showPrivacyWings: Bool {
        didSet { UserDefaults.standard.set(showPrivacyWings, forKey: "niru_wing_privacy") }
    }
    @Published var showNetworkVPNWings: Bool {
        didSet { UserDefaults.standard.set(showNetworkVPNWings, forKey: "niru_wing_net_vpn") }
    }
    @Published var showDownloadAlerts: Bool {
        didSet { UserDefaults.standard.set(showDownloadAlerts, forKey: "niru_wing_downloads") }
    }
    @Published var alertDuration: Double {
        didSet { UserDefaults.standard.set(alertDuration, forKey: "niru_alert_duration") }
    }
    @Published var autoExpandAlertOnHover: Bool {
        didSet { UserDefaults.standard.set(autoExpandAlertOnHover, forKey: "niru_alert_auto_expand") }
    }

    @Published var aiProvider: String {
        didSet { UserDefaults.standard.set(aiProvider, forKey: "niru_ai_provider") }
    }
    @Published var localAIEndpoint: String {
        didSet { UserDefaults.standard.set(localAIEndpoint, forKey: "niru_local_ai_endpoint") }
    }
    @Published var localAIModel: String {
        didSet { UserDefaults.standard.set(localAIModel, forKey: "niru_local_ai_model") }
    }
    @Published var geminiAPIKey: String {
        didSet { UserDefaults.standard.set(geminiAPIKey, forKey: "niru_geminiKey") }
    }
    @Published var geminiModel: String {
        didSet { UserDefaults.standard.set(geminiModel, forKey: "niru_geminiModel") }
    }
    @Published var openRouterAPIKey: String {
        didSet { UserDefaults.standard.set(openRouterAPIKey, forKey: "niru_openrouter_key") }
    }
    @Published var openRouterModel: String {
        didSet { UserDefaults.standard.set(openRouterModel, forKey: "niru_openrouter_model") }
    }
    @Published var speakReplies: Bool {
        didSet { UserDefaults.standard.set(speakReplies, forKey: "niru_speakReplies") }
    }

    var accentColor: Color {
        switch accentColorName {
        case "Purple": return Color(red: 0.76, green: 0.44, blue: 1.0)
        case "Green": return Color(red: 0.22, green: 0.88, blue: 0.62)
        case "Pink": return Color(red: 1.0, green: 0.42, blue: 0.75)
        case "Orange": return Color(red: 1.0, green: 0.62, blue: 0.25)
        case "Blue": return Color(red: 0.30, green: 0.62, blue: 1.0)
        default: return Color(red: 0.20, green: 0.85, blue: 1.0)
        }
    }

    var islandSpring: Animation {
        .interactiveSpring(response: springResponse, dampingFraction: springDamping, blendDuration: 0.15)
    }

    var defaultState: IslandState {
        IslandState(rawValue: defaultOpenTab) ?? .s4Music
    }

    private init() {
        let d = UserDefaults.standard
        isEnabled = d.object(forKey: "niru_isEnabled") as? Bool ?? true
        hoverDelay = d.object(forKey: "niru_hoverDelay") as? Double ?? 0.25
        autoCollapseSeconds = d.object(forKey: "niru_autoCollapse") as? Double ?? 3.0
        defaultOpenTab = d.string(forKey: "niru_defaultTab") ?? IslandState.s4Music.rawValue
        mirrorAppNotifications = d.object(forKey: "niru_mirrorNotifications") as? Bool ?? true

        accentColorName = d.string(forKey: "niru_accentColor") ?? "Purple"
        usePerTabColors = d.object(forKey: "niru_usePerTabColors") as? Bool ?? true
        glassTintOpacity = d.object(forKey: "niru_glassTintOpacity") as? Double ?? 0.48
        glassBloomIntensity = d.object(forKey: "niru_glassBloomIntensity") as? Double ?? 0.35
        glassRimOpacity = d.object(forKey: "niru_glassRimOpacity") as? Double ?? 0.36
        glassCardCornerRadius = d.object(forKey: "niru_glassCardCornerRadius") as? Double ?? 18.0
        showShadows = d.object(forKey: "niru_showShadows") as? Bool ?? true

        showBorderGlow = d.object(forKey: "niru_borderGlow") as? Bool ?? true
        glowLineWidth = d.object(forKey: "niru_glowLineWidth") as? Double ?? 2.6
        glowBlurRadius = d.object(forKey: "niru_glowBlurRadius") as? Double ?? 5.5
        glowRotationSpeed = d.object(forKey: "niru_glowRotationSpeed") as? Double ?? 5.0
        glowBreathingEnabled = d.object(forKey: "niru_glowBreathingEnabled") as? Bool ?? true

        cornerRadius = d.object(forKey: "niru_cornerRadius") as? Double ?? 24.0
        islandWidthScale = d.object(forKey: "niru_islandWidthScale") as? Double ?? 1.0
        springResponse = d.object(forKey: "niru_springResponse") as? Double ?? 0.36
        springDamping = d.object(forKey: "niru_springDamping") as? Double ?? 0.78
        enableButtonHoverPhysics = d.object(forKey: "niru_enableButtonHoverPhysics") as? Bool ?? true

        showMusicTab = d.object(forKey: "niru_showMusic") as? Bool ?? true
        showAITab = d.object(forKey: "niru_showAI") as? Bool ?? true
        showTrayTab = d.object(forKey: "niru_showTray") as? Bool ?? true
        showFocusTab = d.object(forKey: "niru_showFocus") as? Bool ?? true
        showHomeTab = d.object(forKey: "niru_showHome") as? Bool ?? true
        showControlTab = d.object(forKey: "niru_showControl") as? Bool ?? true

        wingWidth = d.object(forKey: "niru_wing_width") as? Double ?? 56.0
        wingStyle = d.string(forKey: "niru_wing_style") ?? "Side Wings"
        showMusicWings = d.object(forKey: "niru_wing_music") as? Bool ?? true
        showTimerWings = d.object(forKey: "niru_wing_timer") as? Bool ?? true
        showAIWings = d.object(forKey: "niru_wing_ai") as? Bool ?? true
        showHardwareHUDWings = d.object(forKey: "niru_wing_hardware") as? Bool ?? true
        showClipboardScreenshotWings = d.object(forKey: "niru_wing_clip_shot") as? Bool ?? true
        showPrivacyWings = d.object(forKey: "niru_wing_privacy") as? Bool ?? true
        showNetworkVPNWings = d.object(forKey: "niru_wing_net_vpn") as? Bool ?? true
        showDownloadAlerts = d.object(forKey: "niru_wing_downloads") as? Bool ?? true
        alertDuration = d.object(forKey: "niru_alert_duration") as? Double ?? 2.8
        autoExpandAlertOnHover = d.object(forKey: "niru_alert_auto_expand") as? Bool ?? true

        aiProvider = d.string(forKey: "niru_ai_provider") ?? "Gemini"
        openRouterAPIKey = d.string(forKey: "niru_openrouter_key") ?? ""
        openRouterModel = d.string(forKey: "niru_openrouter_model") ?? "openrouter/free"
        localAIEndpoint = d.string(forKey: "niru_local_ai_endpoint") ?? "http://localhost:11434"
        localAIModel = d.string(forKey: "niru_local_ai_model") ?? "llama3.2:3b"
        geminiAPIKey = d.string(forKey: "niru_geminiKey") ?? ""
        geminiModel = d.string(forKey: "niru_geminiModel") ?? "gemini-2.5-flash"
        speakReplies = d.object(forKey: "niru_speakReplies") as? Bool ?? false
    }

    func resetAppearanceToDefaults() {
        accentColorName = "Purple"
        usePerTabColors = true
        glassTintOpacity = 0.48
        glassBloomIntensity = 0.35
        glassRimOpacity = 0.36
        glassCardCornerRadius = 18.0
        showShadows = true

        showBorderGlow = true
        glowLineWidth = 2.6
        glowBlurRadius = 5.5
        glowRotationSpeed = 5.0
        glowBreathingEnabled = true

        cornerRadius = 24.0
        islandWidthScale = 1.0
        springResponse = 0.36
        springDamping = 0.78
        enableButtonHoverPhysics = true

        wingWidth = 56.0
        wingStyle = "Side Wings"
        showMusicWings = true
        showTimerWings = true
        showAIWings = true
        showHardwareHUDWings = true
        showClipboardScreenshotWings = true
        showPrivacyWings = true
        showNetworkVPNWings = true
        showDownloadAlerts = true
        alertDuration = 2.8
        autoExpandAlertOnHover = true
    }
}

// MARK: - macOS System Settings-Style Customization Window
enum NIRUSettingsCategory: String, CaseIterable, Identifiable {
    case general = "General"
    case liquidGlass = "Liquid Glass"
    case edgeGlow = "Edge Glow"
    case wingsAlerts = "Wings & Alerts"
    case layoutMotion = "Layout & Motion"
    case modules = "Modules"
    case aiEngine = "AI Engine"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .general: return "gearshape.fill"
        case .liquidGlass: return "drop.fill"
        case .edgeGlow: return "sparkles"
        case .wingsAlerts: return "bell.badge.fill"
        case .layoutMotion: return "square.grid.2x2.fill"
        case .modules: return "puzzlepiece.extension.fill"
        case .aiEngine: return "cpu.fill"
        }
    }
}

struct SettingsView: View {
    // Theme & Glass
    @AppStorage("niru.selectedTheme") private var selectedTheme: NIRUTheme = .obsidian
    @AppStorage("niru.glassRimOpacity") private var glassRimOpacity: Double = 0.28
    @AppStorage("niru.ultraDarkGlass") private var ultraDarkGlass: Bool = true

    // Edge Glow
    @AppStorage("niru.edgeGlowEnabled") private var edgeGlowEnabled: Bool = true
    @AppStorage("niru.edgeGlowIntensity") private var edgeGlowIntensity: Double = 0.65

    // Wings & Alerts
    @AppStorage("niru.wingStyle") private var wingStyle: String = "Side Wings"
    @AppStorage("niru.wingWidth") private var wingWidth: Double = 44
    @AppStorage("niru.wingMusic") private var wingMusic: Bool = true
    @AppStorage("niru.wingFocus") private var wingFocus: Bool = true
    @AppStorage("niru.wingAIWaveform") private var wingAIWaveform: Bool = true
    @AppStorage("niru.wingPrivacy") private var wingPrivacy: Bool = false
    @AppStorage("niru.wingVPN") private var wingVPN: Bool = false
    @AppStorage("niru.alertDuration") private var alertDuration: Double = 1.6

    // Layout & Motion
    @AppStorage("niru.notchGapWidth") private var notchGapWidth: Double = 186
    @AppStorage("niru.autoHideSeconds") private var autoHideSeconds: Double = 3.0
    @AppStorage("niru.hoverToExpand") private var hoverToExpand: Bool = true

    // Modules
    @AppStorage("niru.showCameraOnHome") private var showCameraOnHome: Bool = true
    @AppStorage("niru.showWaveformOnHome") private var showWaveformOnHome: Bool = true
    @AppStorage("niru.airDropShelfEnabled") private var airDropShelfEnabled: Bool = true

    // AI Engine (Local Ollama)
    @AppStorage("niru.ollamaEndpoint") private var ollamaEndpoint: String = "http://localhost:11434"
    @AppStorage("niru.ollamaModel") private var ollamaModel: String = "llama3.2"

    @State private var selectedCategory: NIRUSettingsCategory = .wingsAlerts
    @State private var launchAtLogin: Bool = (SMAppService.mainApp.status == .enabled)

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().opacity(0.14)
            detailPane
        }
        .frame(width: 720, height: 480)
        .background(
            ZStack {
                selectedTheme.baseSurface
                RadialGradient(
                    colors: [selectedTheme.accent.opacity(0.14), .clear],
                    center: .topTrailing,
                    startRadius: 20,
                    endRadius: 420
                )
            }
        )
        .preferredColorScheme(.dark)
        .onAppear {
            syncToIslandSettings()
        }
        .onChange(of: wingWidth) { _, val in IslandSettings.shared.wingWidth = val }
        .onChange(of: wingStyle) { _, val in IslandSettings.shared.wingStyle = val }
        .onChange(of: wingMusic) { _, val in IslandSettings.shared.showMusicWings = val }
        .onChange(of: wingFocus) { _, val in IslandSettings.shared.showTimerWings = val }
        .onChange(of: wingAIWaveform) { _, val in IslandSettings.shared.showAIWings = val }
        .onChange(of: wingPrivacy) { _, val in IslandSettings.shared.showPrivacyWings = val }
        .onChange(of: wingVPN) { _, val in IslandSettings.shared.showNetworkVPNWings = val }
        .onChange(of: alertDuration) { _, val in IslandSettings.shared.alertDuration = val }
        .onChange(of: edgeGlowEnabled) { _, val in IslandSettings.shared.showBorderGlow = val }
    }

    // MARK: - Left Sidebar
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [selectedTheme.accent, selectedTheme.secondaryAccent],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 28, height: 28)
                    .overlay(
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    )

                VStack(alignment: .leading, spacing: 1) {
                    Text("NIRU")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                    Text("Dynamic Island")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 10)

            ForEach(NIRUSettingsCategory.allCases) { category in
                let isSelected = (selectedCategory == category)
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        selectedCategory = category
                    }
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: category.icon)
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 18)
                            .foregroundStyle(isSelected ? selectedTheme.accent : .white.opacity(0.65))

                        Text(category.rawValue)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? .white : .white.opacity(0.78))

                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7.5)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(isSelected ? selectedTheme.accent.opacity(0.22) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(isSelected ? selectedTheme.accent.opacity(0.45) : Color.clear, lineWidth: 0.75)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            Spacer()

            Divider().opacity(0.14)

            HStack {
                Text("NIRU v0.2")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))

                Spacer()

                Button("Reset Defaults") {
                    resetDefaults()
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(selectedTheme.accent)
                .buttonStyle(.plain)
            }
            .padding(.top, 4)
            .padding(.horizontal, 4)
        }
        .padding(14)
        .frame(width: 200)
        .background(.ultraThinMaterial)
    }

    // MARK: - Right Detail Pane
    private var detailPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(selectedCategory.rawValue)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)

                if selectedCategory == .wingsAlerts || selectedCategory == .liquidGlass || selectedCategory == .edgeGlow {
                    liveMiniNotchPreview
                }

                switch selectedCategory {
                case .general:
                    generalSection
                case .liquidGlass:
                    liquidGlassSection
                case .edgeGlow:
                    edgeGlowSection
                case .wingsAlerts:
                    wingsAlertsSection
                case .layoutMotion:
                    layoutMotionSection
                case .modules:
                    modulesSection
                case .aiEngine:
                    aiEngineSection
                }
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Live Mini-Notch Preview
    private var liveMiniNotchPreview: some View {
        let previewWingWidth = wingStyle == "Compact" ? 26.0 : max(24, wingWidth)
        let glowOpacity = edgeGlowEnabled ? edgeGlowIntensity * 0.65 : 0.0

        return VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.black.opacity(0.45))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 0.75)
                    )

                HStack(spacing: 0) {
                    // Left Wing
                    HStack(spacing: 4) {
                        Image(systemName: "waveform")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(selectedTheme.accent)
                        if wingStyle == "Side Wings" {
                            Text("NIRU")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    }
                    .frame(width: previewWingWidth, height: 24)

                    // Physical Notch Center
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.black)
                        .frame(width: 96, height: 24)
                        .overlay(
                            Circle()
                                .fill(Color.white.opacity(0.14))
                                .frame(width: 6, height: 6)
                        )

                    // Right Wing
                    HStack(spacing: 4) {
                        Circle()
                            .fill(selectedTheme.secondaryAccent)
                            .frame(width: 6, height: 6)
                    }
                    .frame(width: previewWingWidth, height: 24)
                }
                .padding(.horizontal, 8)
                .background(
                    Capsule()
                        .fill(selectedTheme.baseSurface.opacity(ultraDarkGlass ? 0.94 : 0.75))
                        .overlay(
                            Capsule()
                                .stroke(
                                    LinearGradient(
                                        colors: [selectedTheme.accent.opacity(glassRimOpacity + 0.25), selectedTheme.secondaryAccent.opacity(glassRimOpacity)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    ),
                                    lineWidth: 1.0
                                )
                        )
                        .shadow(color: selectedTheme.accent.opacity(glowOpacity), radius: 10, x: 0, y: 0)
                )
            }
            .frame(height: 54)
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: wingWidth)
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: wingStyle)
            .animation(.easeInOut(duration: 0.2), value: selectedTheme)
        }
    }

    // MARK: - Sections
    private var generalSection: some View {
        glassCard {
            Toggle("Launch NIRU at Login", isOn: Binding(
                get: { launchAtLogin },
                set: { enabled in
                    launchAtLogin = enabled
                    do {
                        if enabled { try SMAppService.mainApp.register() }
                        else { try SMAppService.mainApp.unregister() }
                    } catch {
                        launchAtLogin = (SMAppService.mainApp.status == .enabled)
                    }
                }
            ))
            .toggleStyle(.switch)
            .tint(selectedTheme.accent)

            Divider().opacity(0.12)

            Toggle("Expand Notch on Top-Edge Hover", isOn: $hoverToExpand)
                .toggleStyle(.switch)
                .tint(selectedTheme.accent)
        }
    }

    private var liquidGlassSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(NIRUTheme.allCases) { theme in
                    let isSelected = (selectedTheme == theme)
                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            selectedTheme = theme
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [theme.accent, theme.secondaryAccent],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 24, height: 24)
                                .shadow(color: isSelected ? theme.accent.opacity(0.6) : .clear, radius: 6)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(theme.rawValue)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text(isSelected ? "Active Theme" : "Tap to apply")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(isSelected ? theme.accent : .white.opacity(0.5))
                            }

                            Spacer()

                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(theme.accent)
                            }
                        }
                        .padding(11)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(isSelected ? theme.accent.opacity(0.16) : Color.white.opacity(0.05))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(isSelected ? theme.accent.opacity(0.6) : Color.white.opacity(0.12), lineWidth: 0.9)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            glassCard {
                Toggle("High-Contrast Ultra-Dark Glass", isOn: $ultraDarkGlass)
                    .toggleStyle(.switch)
                    .tint(selectedTheme.accent)

                Divider().opacity(0.12)

                sliderRow(
                    title: "Specular Rim Intensity",
                    valueText: "\(Int((glassRimOpacity * 100).rounded()))%",
                    value: $glassRimOpacity,
                    range: 0.08...0.60,
                    step: 0.02
                )
            }
        }
    }

    private var edgeGlowSection: some View {
        glassCard {
            Toggle("Enable Ambient Edge Glow", isOn: $edgeGlowEnabled)
                .toggleStyle(.switch)
                .tint(selectedTheme.accent)

            Divider().opacity(0.12)

            sliderRow(
                title: "Glow Intensity",
                valueText: "\(Int((edgeGlowIntensity * 100).rounded()))%",
                value: $edgeGlowIntensity,
                range: 0.10...1.0,
                step: 0.05
            )
            .disabled(!edgeGlowEnabled)
            .opacity(edgeGlowEnabled ? 1 : 0.45)
        }
    }

    private var wingsAlertsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Wing Layout & Sizing")
            glassCard {
                HStack {
                    Text("Wing Style")
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Picker("", selection: $wingStyle) {
                        Text("Side Wings").tag("Side Wings")
                        Text("Compact").tag("Compact")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 190)
                }

                Divider().opacity(0.12)

                sliderRow(
                    title: "Wing Width",
                    valueText: "\(Int(wingWidth)) pt",
                    value: $wingWidth,
                    range: 28...90,
                    step: 2
                )
            }

            sectionTitle("Active Persistent Wings")
            glassCard {
                Toggle("Now Playing Music Wings", isOn: $wingMusic)
                    .toggleStyle(.switch).tint(selectedTheme.accent)
                Divider().opacity(0.10)
                Toggle("Focus Timer & Stopwatch Wings", isOn: $wingFocus)
                    .toggleStyle(.switch).tint(selectedTheme.accent)
                Divider().opacity(0.10)
                Toggle("NIRU AI Waveform Wings", isOn: $wingAIWaveform)
                    .toggleStyle(.switch).tint(selectedTheme.accent)
                Divider().opacity(0.10)
                Toggle("Mic & Camera Privacy Wings", isOn: $wingPrivacy)
                    .toggleStyle(.switch).tint(selectedTheme.accent)
                Divider().opacity(0.10)
                Toggle("VPN & High Network Speed Wings", isOn: $wingVPN)
                    .toggleStyle(.switch).tint(selectedTheme.accent)
            }

            sectionTitle("Notch Notification Alerts")
            glassCard {
                sliderRow(
                    title: "Alert Display Duration",
                    valueText: String(format: "%.1f s", alertDuration),
                    value: $alertDuration,
                    range: 0.8...5.0,
                    step: 0.2
                )
            }
        }
    }

    private var layoutMotionSection: some View {
        glassCard {
            sliderRow(
                title: "Notch Center Gap Width",
                valueText: "\(Int(notchGapWidth)) pt",
                value: $notchGapWidth,
                range: 0...240,
                step: 2
            )

            Divider().opacity(0.12)

            sliderRow(
                title: "Auto-Hide Delay",
                valueText: autoHideSeconds == 0 ? "Off" : String(format: "%.1f s", autoHideSeconds),
                value: $autoHideSeconds,
                range: 0...8,
                step: 0.5
            )
        }
    }

    private var modulesSection: some View {
        glassCard {
            Toggle("Show Camera Mirror on Home", isOn: $showCameraOnHome)
                .toggleStyle(.switch).tint(selectedTheme.accent)
            Divider().opacity(0.10)
            Toggle("Show Music Waveform on Home", isOn: $showWaveformOnHome)
                .toggleStyle(.switch).tint(selectedTheme.accent)
            Divider().opacity(0.10)
            Toggle("Enable AirDrop Drag-and-Drop Shelf", isOn: $airDropShelfEnabled)
                .toggleStyle(.switch).tint(selectedTheme.accent)
        }
    }

    private var aiEngineSection: some View {
        glassCard {
            VStack(alignment: .leading, spacing: 6) {
                Text("Local Ollama Endpoint")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                TextField("http://localhost:11434", text: $ollamaEndpoint)
                    .textFieldStyle(.roundedBorder)
            }

            Divider().opacity(0.12)

            VStack(alignment: .leading, spacing: 6) {
                Text("Default Local Model")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                TextField("llama3.2", text: $ollamaModel)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    // MARK: - Helpers
    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(0.7))
    }

    private func glassCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 0.8)
                )
        )
    }

    private func sliderRow(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white)
                Spacer()
                Text(valueText)
                    .font(.system(size: 12, weight: .bold).monospacedDigit())
                    .foregroundStyle(selectedTheme.accent)
            }
            Slider(value: value, in: range, step: step)
                .tint(selectedTheme.accent)
        }
    }

    private func syncToIslandSettings() {
        IslandSettings.shared.wingWidth = wingWidth
        IslandSettings.shared.wingStyle = wingStyle
        IslandSettings.shared.showMusicWings = wingMusic
        IslandSettings.shared.showTimerWings = wingFocus
        IslandSettings.shared.showAIWings = wingAIWaveform
        IslandSettings.shared.showPrivacyWings = wingPrivacy
        IslandSettings.shared.showNetworkVPNWings = wingVPN
        IslandSettings.shared.alertDuration = alertDuration
        IslandSettings.shared.showBorderGlow = edgeGlowEnabled
    }

    private func resetDefaults() {
        selectedTheme = .obsidian
        glassRimOpacity = 0.28
        ultraDarkGlass = true
        edgeGlowEnabled = true
        edgeGlowIntensity = 0.65
        wingStyle = "Side Wings"
        wingWidth = 44
        alertDuration = 1.6
        notchGapWidth = 186
        autoHideSeconds = 3.0
        hoverToExpand = true
        syncToIslandSettings()
    }
}

// MARK: - Mic + Speech + Gemini / Local AI Automation Manager
@MainActor
final class VoiceAssistantManager: ObservableObject {
    @Published var isListening: Bool = false
    @Published var isThinking: Bool = false
    @Published var statusText: String = "Tap mic or type a command"
    @Published var replyText: String = ""
    @Published var levels: [CGFloat] = Array(repeating: 0.15, count: 12)

    var onActionCommand: ((AIActionCommand) -> Void)?

    private let audioEngine = AVAudioEngine()
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var liveTranscript: String = ""
    private var history: [(role: String, text: String)] = []

    func toggleListening() {
        if isListening {
            stopAndSendVoice()
        } else {
            requestPermissionsAndStart()
        }
    }

    func sendTextPrompt(_ rawText: String) {
        let prompt = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isThinking else { return }
        if isListening {
            stopAudioEngineOnly()
            isListening = false
            levels = Array(repeating: 0.15, count: 12)
        }
        Task {
            await sendPrompt(prompt)
        }
    }

    private func requestPermissionsAndStart() {
        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            Task { @MainActor in
                guard let self else { return }
                guard authStatus == .authorized else {
                    self.statusText = "Enable Speech Recognition in System Settings"
                    return
                }
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    Task { @MainActor in
                        if granted {
                            self.startRecording()
                        } else {
                            self.statusText = "Enable Microphone in System Settings"
                        }
                    }
                }
            }
        }
    }

    private func startRecording() {
        stopAudioEngineOnly()
        speechSynthesizer.stopSpeaking(at: .immediate)

        liveTranscript = ""
        replyText = ""
        statusText = "Listening... (tap stop to send)"
        isListening = true

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        recognitionRequest = request

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            request.append(buffer)

            guard let channelData = buffer.floatChannelData?[0] else { return }
            let frameCount = Int(buffer.frameLength)
            guard frameCount > 0 else { return }

            var sum: Float = 0
            for i in 0..<frameCount {
                let sample = channelData[i]
                sum += sample * sample
            }
            let rms = sqrt(sum / Float(frameCount))
            let normalized = min(max(CGFloat(rms * 14.0), 0.15), 1.0)

            Task { @MainActor in
                guard let self, self.isListening else { return }
                var updated = self.levels
                updated.removeFirst()
                updated.append(normalized)
                self.levels = updated
            }
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            statusText = "Mic error: \(error.localizedDescription)"
            isListening = false
            return
        }

        recognitionTask = speechRecognizer?.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    self.liveTranscript = result.bestTranscription.formattedString
                    if self.isListening && !self.liveTranscript.isEmpty {
                        self.statusText = self.liveTranscript
                    }
                }
                if error != nil && self.isListening {
                    self.stopAudioEngineOnly()
                    self.isListening = false
                }
            }
        }
    }

    func stopListening() {
        guard isListening else { return }
        stopAudioEngineOnly()
        speechSynthesizer.stopSpeaking(at: .immediate)
        isListening = false
        isThinking = false
        levels = Array(repeating: 0.15, count: 12)
        if replyText.isEmpty {
            statusText = "Tap mic or type a command"
        }
    }

    private func stopAndSendVoice() {
        stopAudioEngineOnly()
        isListening = false
        levels = Array(repeating: 0.15, count: 12)

        let prompt = liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            statusText = "Didn't catch that. Tap mic to try again."
            return
        }

        Task {
            await sendPrompt(prompt)
        }
    }

    private func stopAudioEngineOnly() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
    }

    private func buildPromptWithContext(_ prompt: String) -> String {
        let recent = history.suffix(4).map { "\($0.role): \($0.text)" }.joined(separator: "\n")
        return """
        You are NIRU, a macOS Dynamic Island AI agent.
        Respond ONLY with a valid JSON object matching:
        {"reply": "1 short sentence reply", "action": "action_name", "target": "target_value"}

        Available actions:
        - "open_app" (target: macOS app name like "Safari", "Spotify", "Notes", "Terminal", "Xcode")
        - "close_app" (target: macOS app name to quit)
        - "open_url" (target: full URL like "https://youtube.com")
        - "run_shortcut" (target: Apple Shortcut name)
        - "toggle_dark_mode" (target: "")
        - "screenshot" (target: "")
        - "sleep_display" (target: "")
        - "empty_trash" (target: "")
        - "set_volume" (target: "0"-"100", "mute", or "unmute")
        - "toggle_wifi" (target: "on" or "off")
        - "start_timer" (target: "pomodoro", "study", "focus", "timer", or "stopwatch")
        - "run_workflow" (target: "study_mode" or "dev_mode")
        - "none" (target: "" — use for normal questions)

        \(recent.isEmpty ? "" : "Recent context:\n\(recent)\n")User: \(prompt)
        """
    }

    private func sendPrompt(_ prompt: String) async {
        let settings = IslandSettings.shared
        let fullPrompt = buildPromptWithContext(prompt)

        isThinking = true
        statusText = settings.aiProvider == "Local" ? "Thinking locally..." : "Thinking..."

        do {
            let rawResponse: String
            if settings.aiProvider == "Local" {
                rawResponse = try await queryLocalOllama(
                    endpoint: settings.localAIEndpoint,
                    model: settings.localAIModel,
                    prompt: fullPrompt
                )
            } else {
                let apiKey = settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !apiKey.isEmpty else {
                    statusText = "Open Settings → AI Engine to add API key or switch to Local"
                    isThinking = false
                    return
                }
                rawResponse = try await queryGemini(
                    apiKey: apiKey,
                    model: settings.geminiModel,
                    prompt: fullPrompt
                )
            }

            let cleaned = rawResponse
                .replacingOccurrences(of: "```json", with: "")
                .replacingOccurrences(of: "```", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if let cmdData = cleaned.data(using: .utf8),
               let command = try? JSONDecoder().decode(AIActionCommand.self, from: cmdData) {
                replyText = command.reply
                statusText = prompt
                history.append((role: "User", text: prompt))
                history.append((role: "NIRU", text: command.reply))

                if command.action != "none" {
                    onActionCommand?(command)
                }

                if settings.speakReplies {
                    let utterance = AVSpeechUtterance(string: command.reply)
                    utterance.rate = 0.52
                    speechSynthesizer.speak(utterance)
                }
            } else {
                replyText = cleaned
                statusText = prompt
            }
        } catch {
            statusText = settings.aiProvider == "Local"
                ? "Local AI unreachable — check Ollama (\(settings.localAIEndpoint))"
                : "Network error: \(error.localizedDescription)"
        }

        isThinking = false
    }

    private func queryGemini(apiKey: String, model: String, prompt: String) async throws -> String {
        let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)"
        guard let url = URL(string: endpoint) else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": prompt]]]
            ],
            "generationConfig": [
                "responseMimeType": "application/json"
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.first?["text"] as? String else {
            throw URLError(.cannotParseResponse)
        }
        return text
    }

    private func queryLocalOllama(endpoint: String, model: String, prompt: String) async throws -> String {
        let trimmed = endpoint.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmed)/api/generate") else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 25

        let body: [String: Any] = [
            "model": model,
            "prompt": prompt,
            "stream": false,
            "format": "json"
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let response = json["response"] as? String else {
            throw URLError(.cannotParseResponse)
        }
        return response
    }
}

// MARK: - File Tray Manager
@MainActor
final class FileTrayManager: ObservableObject {
    @Published var files: [URL] = []
    var onFileAdded: ((NotchAlert) -> Void)?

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

                guard let url = resolvedURL else { return }
                Task { @MainActor in
                    if !self.files.contains(url) {
                        self.files.append(url)
                        self.onFileAdded?(
                            NotchAlert(
                                leftIcon: "tray.and.arrow.down.fill",
                                leftColor: .cyan,
                                rightIcon: "checkmark.circle.fill",
                                rightColor: .green,
                                title: "Stashed in Tray",
                                subtitle: url.lastPathComponent,
                                fileURL: url
                            )
                        )
                    }
                }
            }
        }
        return accepted
    }

    func remove(_ url: URL) {
        files.removeAll { $0 == url }
    }

    func clearAll() {
        files.removeAll()
    }
}

// MARK: - Liquid Hover, Multi-Display Resilience & Side-Wing Alert Engine
@MainActor
final class IslandStateManager: ObservableObject {
    @Published var state: IslandState = .s1Collapsed {
        didSet { updateMousePassThrough() }
    }
    @Published var isHovering: Bool = false {
        didSet { updateMousePassThrough() }
    }
    @Published var activeAlert: NotchAlert? = nil
    @Published var isAlertExpanded: Bool = false
    @Published var notchHeight: CGFloat = 38
    @Published var notchWidth: CGFloat = 200
    @Published var hasPhysicalNotch: Bool = true
    @Published var topOffset: CGFloat = 0

    private var hoverDelayTask: Task<Void, Never>?
    private var inactivityTask: Task<Void, Never>?
    private var alertDismissTask: Task<Void, Never>?
    nonisolated(unsafe) private var globalClickMonitor: Any?
    nonisolated(unsafe) private var globalMouseMonitor: Any?
    nonisolated(unsafe) private var localMouseMonitor: Any?
    nonisolated(unsafe) private var screenObserver: NSObjectProtocol?

    var isSpotifyActive: () -> Bool = { false }
    var isVoiceActive: () -> Bool = { false }
    var isTimerRunning: () -> Bool = { false }
    var isMusicPlaying: () -> Bool = { false }
    var hasPersistentWings: () -> Bool = { false }

    init() {
        updateNotchMetrics()
        updateMousePassThrough()

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleScreenConfigurationChanged()
            }
        }

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            Task { @MainActor in
                self?.checkMousePosition()
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            Task { @MainActor in
                self?.checkMousePosition()
            }
            return event
        }

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.checkMousePosition()
                if self.state == .s1Collapsed && self.isHovering {
                    self.handleNotchClick()
                } else if self.state == .s6ControlCenter && !self.isHovering {
                    self.collapseToS1()
                }
            }
        }
    }

    deinit {
        if let m = globalClickMonitor { NSEvent.removeMonitor(m) }
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m) }
        if let m = localMouseMonitor { NSEvent.removeMonitor(m) }
        if let s = screenObserver { NotificationCenter.default.removeObserver(s) }
        hoverDelayTask?.cancel()
        inactivityTask?.cancel()
        alertDismissTask?.cancel()
    }

    func handleScreenConfigurationChanged() {
        updateNotchMetrics()
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  let screen = self.activeTargetScreen(),
                  let panel = AppDelegate.shared?.panel else { return }
            if panel.frame != screen.frame {
                panel.setFrame(screen.frame, display: true)
            }
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            self.checkMousePosition()
        }
    }

    private func activeTargetScreen() -> NSScreen? {
        if let notched = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) {
            return notched
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    func showTemporaryAlert(_ alert: NotchAlert, duration: Double? = nil) {
        let settings = IslandSettings.shared
        guard settings.isEnabled else { return }
        guard state == .s1Collapsed || state == .s7Alert else { return }

        let activeDuration = duration ?? settings.alertDuration
        alertDismissTask?.cancel()
        activeAlert = alert
        isAlertExpanded = false
        withAnimation(settings.islandSpring) {
            state = .s7Alert
        }

        alertDismissTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(activeDuration * 1_000_000_000))
            guard !Task.isCancelled, self.state == .s7Alert, !self.isHovering else { return }
            self.collapseToS1()
        }
    }

    func updateMousePassThrough() {
        let enabled = IslandSettings.shared.isEnabled
        let shouldCaptureClicks = enabled && (state != .s1Collapsed || isHovering)
        AppDelegate.shared?.panel?.ignoresMouseEvents = !shouldCaptureClicks
    }

    func updateNotchMetrics() {
        guard let screen = activeTargetScreen() else { return }
        let topInset = screen.safeAreaInsets.top

        if topInset > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            hasPhysicalNotch = true
            notchHeight = topInset
            notchWidth = max(180, screen.frame.width - left.width - right.width)
            topOffset = 0
        } else {
            hasPhysicalNotch = false
            let menuBarHeight = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
            topOffset = menuBarHeight + 6
            notchHeight = 36
            notchWidth = 176
        }
    }

    private func checkMousePosition() {
        let settings = IslandSettings.shared
        guard settings.isEnabled else {
            if state != .s1Collapsed { collapseToS1() }
            return
        }
        guard let screen = activeTargetScreen() else { return }
        let mouse = NSEvent.mouseLocation
        let frame = screen.frame
        let scale = CGFloat(settings.islandWidthScale)
        let wingSpan = CGFloat(settings.wingWidth) * 2

        let (width, height): (CGFloat, CGFloat) = {
            switch state {
            case .s1Collapsed:
                let w = max(notchWidth + wingSpan, 380)
                return (w, max(38, notchHeight))
            case .s2Voice: return (380 * scale, notchHeight + 220)
            case .s3Tray, .s4Music: return (380 * scale, notchHeight + 165)
            case .s5Home, .s8Focus: return (640 * scale, notchHeight + 255)
            case .s6ControlCenter: return (390 * scale, notchHeight + 235)
            case .s7Alert:
                return isAlertExpanded
                    ? (max(310, notchWidth + wingSpan), max(38, notchHeight) + 56)
                    : (notchWidth + wingSpan, max(38, notchHeight))
            }
        }()

        let targetRect = NSRect(
            x: frame.midX - (width / 2),
            y: frame.maxY - topOffset - height,
            width: width,
            height: height
        )

        let inside = targetRect.contains(mouse)
        if inside != isHovering {
            handleHover(inside)
        }
    }

    func handleHover(_ hovering: Bool) {
        let settings = IslandSettings.shared
        guard settings.isEnabled else { return }
        isHovering = hovering

        if hovering {
            inactivityTask?.cancel()
            alertDismissTask?.cancel()

            if state == .s7Alert {
                if settings.autoExpandAlertOnHover {
                    withAnimation(settings.islandSpring) {
                        isAlertExpanded = true
                    }
                }
            } else if state == .s1Collapsed {
                hoverDelayTask?.cancel()
                let isDragging = (NSEvent.pressedMouseButtons & 1) != 0

                if isDragging && settings.showTrayTab {
                    withAnimation(settings.islandSpring) {
                        self.state = .s3Tray
                    }
                } else {
                    let delayNS = UInt64(settings.hoverDelay * 1_000_000_000)
                    let targetState: IslandState = isVoiceActive()
                        ? .s2Voice
                        : (isTimerRunning() ? .s8Focus : (isMusicPlaying() ? .s4Music : settings.defaultState))
                    hoverDelayTask = Task {
                        if delayNS > 0 {
                            try? await Task.sleep(nanoseconds: delayNS)
                        }
                        guard !Task.isCancelled, self.isHovering else { return }
                        withAnimation(settings.islandSpring) {
                            self.state = targetState
                        }
                    }
                }
            }
        } else {
            hoverDelayTask?.cancel()
            if state == .s7Alert {
                withAnimation(settings.islandSpring) {
                    isAlertExpanded = false
                }
            }
            scheduleInactivityCollapseIfNeeded()
        }
    }

    func handleNotchClick() {
        let settings = IslandSettings.shared
        guard settings.isEnabled else { return }
        hoverDelayTask?.cancel()
        inactivityTask?.cancel()
        alertDismissTask?.cancel()
        if state == .s1Collapsed || state == .s7Alert {
            isAlertExpanded = false
            let targetState: IslandState = isVoiceActive()
                ? .s2Voice
                : (isTimerRunning() ? .s8Focus : (isMusicPlaying() ? .s4Music : settings.defaultState))
            withAnimation(settings.islandSpring) {
                state = targetState
            }
        }
    }

    func switchTo(_ newState: IslandState) {
        alertDismissTask?.cancel()
        isAlertExpanded = false
        registerInteraction()
        withAnimation(IslandSettings.shared.islandSpring) {
            state = newState
        }
    }

    func registerInteraction() {
        inactivityTask?.cancel()
        if !isHovering {
            scheduleInactivityCollapseIfNeeded()
        }
    }

    func collapseToS1() {
        hoverDelayTask?.cancel()
        inactivityTask?.cancel()
        alertDismissTask?.cancel()
        isAlertExpanded = false
        withAnimation(IslandSettings.shared.islandSpring) {
            state = .s1Collapsed
        }
    }

    private func scheduleInactivityCollapseIfNeeded() {
        inactivityTask?.cancel()
        let timeout = IslandSettings.shared.autoCollapseSeconds

        switch state {
        case .s1Collapsed:
            return
        case .s2Voice:
            if !isVoiceActive() {
                startCollapseTimer(seconds: max(timeout, 3.0))
            }
        case .s3Tray:
            startCollapseTimer(seconds: timeout)
        case .s4Music:
            if !isSpotifyActive() {
                startCollapseTimer(seconds: timeout)
            }
        case .s7Alert:
            startCollapseTimer(seconds: 1.4)
        case .s5Home, .s6ControlCenter, .s8Focus:
            return
        }
    }

    private func startCollapseTimer(seconds: Double) {
        inactivityTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, !self.isHovering else { return }
            self.collapseToS1()
        }
    }
}

// MARK: - Real-Time Voice Waveform Visualizer (12 Bars)
struct VoiceWaveformVisualizer: View {
    let levels: [CGFloat]
    let isListening: Bool
    let accentColor: Color

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: isListening ? [accentColor, .purple, .cyan] : [.white.opacity(0.35), .white.opacity(0.18)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 4, height: max(6, level * 36))
                    .animation(.spring(response: 0.14, dampingFraction: 0.68), value: level)
            }
        }
        .frame(height: 38)
    }
}

// MARK: - Main Dynamic Island SwiftUI View
struct ContentView: View {
    @ObservedObject private var settings = IslandSettings.shared
    @ObservedObject private var studio = WritingStudioManager.shared
    @ObservedObject private var focus = NIRUFocusController.shared
    @StateObject private var island = IslandStateManager()
    @StateObject private var media = MediaController()
    @StateObject private var tray = FileTrayManager()
    @StateObject private var voice = VoiceAssistantManager()
    @StateObject private var autoHide = NIRUAutoHideController()
    @StateObject private var system = SystemMonitor()
    @StateObject private var controls = SystemControlManager()
    @StateObject private var status = SystemStatusManager()
    @StateObject private var downloads = DownloadsMonitor()
    @StateObject private var notifications = NotificationCenterMirror()
    @StateObject private var productivity = ProductivityManager()
    @StateObject private var hardwareHUD = HardwareHUDManager()
    @StateObject private var extendedWings = ExtendedWingsManager()
    @StateObject private var fileShelf = NIRUFileShelfManager()
    @State private var showAirDropShelf: Bool = false
    @State private var isDropTargeted = false
    @State private var draftPrompt: String = ""
    @State private var pendingConfirmation: PendingActionConfirmation? = nil
    @State private var isStudioOpen = false
    @State private var brightnessLevel: Double = 0.65
    @State private var volumeLevel: Double = MacAudioControl.getVolume()
    @State private var audioEnabled: Bool = MacAudioControl.isEffectivelyUnmuted()
    @State private var isSyncingAudioFromSystem: Bool = false
    @State private var isSyncingBrightnessFromSystem: Bool = false
    @AppStorage("niru.selectedTheme") private var selectedTheme: NIRUTheme = .obsidian

    private var wingWidth: CGFloat {
        CGFloat(settings.wingWidth)
    }
    private func isAppRunning(bundleID: String) -> Bool {
            NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
        }
    private var totalWingSpan: CGFloat {
        wingWidth * 2
    }

    private var isFocusActive: Bool {
        focus.isRunning || (focus.remainingSeconds < focus.totalSeconds && focus.remainingSeconds > 0)
    }

    private var hasActiveWings: Bool {
        studio.isSprintRunning ||
        (settings.showAIWings && (voice.isListening || voice.isThinking)) ||
        (settings.showMusicWings && media.isPlaying) ||
        (settings.showPrivacyWings && (status.isMicInUse || status.isCameraInUse)) ||
        (settings.showNetworkVPNWings && (extendedWings.isHighNetworkActivity || extendedWings.isVPNConnected)) ||
        !fileShelf.stagedFiles.isEmpty ||
        !tray.files.isEmpty
    }

    private var shouldShowCollapsedPill: Bool {
        hasActiveWings || !island.hasPhysicalNotch
    }

    private var visibleNavItems: [GlassNavTabItem] {
        var items: [GlassNavTabItem] = []
        if settings.showHomeTab {
            items.append(GlassNavTabItem(id: .s5Home, icon: "house.fill", badgeCount: 0))
        }
        if settings.showMusicTab {
            items.append(GlassNavTabItem(id: .s4Music, icon: "music.note", badgeCount: 0))
        }
        if settings.showFocusTab {
            items.append(GlassNavTabItem(id: .s8Focus, icon: "timer", badgeCount: 0))
        }
        if settings.showTrayTab {
            items.append(GlassNavTabItem(id: .s3Tray, icon: "list.clipboard.fill", badgeCount: tray.files.count))
        }
        if settings.showControlTab {
            items.append(GlassNavTabItem(id: .s6ControlCenter, icon: "gearshape.fill", badgeCount: 0))
        }
        if settings.showAITab {
            items.append(GlassNavTabItem(id: .s2Voice, icon: "sparkles", badgeCount: 0))
        }
        return items
    }

    private func colorFor(_ state: IslandState) -> Color {
        settings.usePerTabColors ? state.themeColor : selectedTheme.accent
    }

    private var islandWidth: CGFloat {
        guard settings.isEnabled else { return 0 }
        let scale = CGFloat(settings.islandWidthScale)
        switch island.state {
        case .s1Collapsed:
            if hasActiveWings { return island.notchWidth + totalWingSpan }
            return island.hasPhysicalNotch ? 0 : island.notchWidth
        case .s2Voice: return 380 * scale
        case .s3Tray, .s4Music: return 380 * scale
        case .s5Home, .s8Focus: return 640 * scale
        case .s6ControlCenter: return 390 * scale
        case .s7Alert:
            return island.isAlertExpanded
                ? max(310, island.notchWidth + totalWingSpan)
                : (island.notchWidth + totalWingSpan)
        }
    }

    private var islandHeight: CGFloat {
        guard settings.isEnabled else { return 0 }
        switch island.state {
        case .s1Collapsed:
            return shouldShowCollapsedPill ? max(38, island.notchHeight) : 0
        case .s2Voice: return island.notchHeight + (voice.replyText.isEmpty ? 190 : 220)
        case .s3Tray, .s4Music: return island.notchHeight + 165
        case .s5Home, .s8Focus: return island.notchHeight + 255
        case .s6ControlCenter: return island.notchHeight + 235
        case .s7Alert:
            let base = max(38, island.notchHeight)
            return island.isAlertExpanded ? (base + 56) : base
        }
    }

    private var activeCornerRadius: CGFloat {
        if settings.wingStyle == "Compact" && island.state == .s1Collapsed && hasActiveWings {
            return 18
        }
        if (island.state == .s7Alert && !island.isAlertExpanded) || (island.state == .s1Collapsed && shouldShowCollapsedPill) {
            return island.hasPhysicalNotch ? 14 : 18
        }
        return CGFloat(settings.cornerRadius)
    }

    private var isGlowIntense: Bool {
        voice.isListening || voice.isThinking || isDropTargeted || fileShelf.isTargeted || island.state == .s7Alert || (island.state == .s4Music && media.isPlaying)
    }

    private var glowOverrideColor: Color? {
        if island.state == .s7Alert {
            return island.activeAlert?.rightColor
        }
        if island.state == .s1Collapsed && hasActiveWings {
            if studio.isSprintRunning { return .orange }
            if settings.showAIWings && (voice.isListening || voice.isThinking) { return colorFor(.s2Voice) }
            if settings.showMusicWings && media.isPlaying { return colorFor(.s4Music) }
            if settings.showPrivacyWings && status.isCameraInUse { return .green }
            if settings.showPrivacyWings && status.isMicInUse { return .orange }
            if settings.showNetworkVPNWings && extendedWings.isHighNetworkActivity { return .cyan }
            if !tray.files.isEmpty { return colorFor(.s3Tray) }
            if settings.showNetworkVPNWings && extendedWings.isVPNConnected { return .green }
        }
        return colorFor(island.state)
    }

    var body: some View {
        ZStack(alignment: .top) {
            if !autoHide.isAIAgentOpen {
                fullIslandView
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            autoHide.isIslandVisible = (island.state != .s1Collapsed)
            island.updateNotchMetrics()
            island.isSpotifyActive = {
                media.activeApp == "Spotify" && media.isPlaying
            }
            island.isVoiceActive = {
                voice.isListening || voice.isThinking
            }
            island.isTimerRunning = {
                isFocusActive || (settings.showTimerWings && productivity.isRunning) || studio.isSprintRunning
            }
            island.isMusicPlaying = {
                settings.showMusicWings && media.isPlaying
            }
            island.hasPersistentWings = {
                studio.isSprintRunning ||
                (settings.showAIWings && (voice.isListening || voice.isThinking)) ||
                (settings.showMusicWings && media.isPlaying) ||
                (settings.showPrivacyWings && (status.isMicInUse || status.isCameraInUse)) ||
                (settings.showNetworkVPNWings && (extendedWings.isHighNetworkActivity || extendedWings.isVPNConnected)) ||
                !tray.files.isEmpty
            }
            focus.onTimerAlert = { alert, duration in
                island.showTemporaryAlert(alert, duration: duration)
            }
            status.onAlert = { alert in
                island.showTemporaryAlert(alert)
            }
            system.onLowBatteryAlert = { alert in
                guard settings.showHardwareHUDWings else { return }
                island.showTemporaryAlert(alert, duration: max(4.0, settings.alertDuration))
            }
            downloads.onDownloadComplete = { alert in
                guard settings.showDownloadAlerts else { return }
                island.showTemporaryAlert(alert, duration: max(3.2, settings.alertDuration))
            }
            tray.onFileAdded = { alert in
                island.showTemporaryAlert(alert, duration: min(2.2, settings.alertDuration))
            }
            notifications.onNotification = { alert in
                island.showTemporaryAlert(alert, duration: max(3.5, settings.alertDuration))
            }
            productivity.onTimerFinished = { alert in
                guard settings.showTimerWings else { return }
                island.showTemporaryAlert(alert, duration: max(4.0, settings.alertDuration))
            }
            studio.onGoalOrSprintAlert = { alert in
                island.showTemporaryAlert(alert, duration: max(3.5, settings.alertDuration))
            }
            AITrayManager.shared.onTrayAlert = { alert in
                island.showTemporaryAlert(alert)
            }
            hardwareHUD.onHUDAlert = { alert, duration in
                guard settings.showHardwareHUDWings else { return }
                island.showTemporaryAlert(alert, duration: min(duration, settings.alertDuration))
            }
            extendedWings.onWingAlert = { alert, duration in
                let isClipboardOrScreenshot = (alert.title == "Copied to Clipboard" || alert.title == "Screenshot Saved")
                if isClipboardOrScreenshot && !settings.showClipboardScreenshotWings {
                    return
                }
                island.showTemporaryAlert(alert, duration: duration)
            }
            voice.onActionCommand = { command in
                            if NIRUActionGuard.requiresConfirmation(command) {
                                pendingConfirmation = PendingActionConfirmation(
                                    command: command,
                                    summary: NIRUActionGuard.summary(for: command)
                                )
                                return
                            }
                            if let alert = AutomationEngine.execute(command, controls: controls, productivity: productivity) {
                                island.collapseToS1()
                                island.showTemporaryAlert(alert)
                            }
                        }
                    } // <-- closes .onAppear
                    .onChange(of: settings.isEnabled) { _, enabled in
                        if !enabled {
                            island.collapseToS1()
                        }
                        island.updateMousePassThrough()
                    }
                    .onChange(of: island.state) { _, newState in
                        autoHide.isIslandVisible = (newState != .s1Collapsed)
                        let isExpanded = (newState != .s1Collapsed && newState != .s7Alert)
                        media.setPollingActive(isExpanded)
                        system.setPollingActive(newState == .s5Home)
                        status.setPollingActive(isExpanded)
                        if newState == .s6ControlCenter || newState == .s4Music {
                            controls.refresh()
                        }
                    }
                    .onChange(of: autoHide.isIslandVisible) { _, visible in
                        if !visible && island.state != .s1Collapsed {
                            island.collapseToS1()
                        }
                    }
                } // <-- closes var body: some View

    private var fullIslandView: some View {
        VStack {
            ZStack {
                if settings.isEnabled && (island.state != .s1Collapsed || shouldShowCollapsedPill) {
                    RoundedRectangle(cornerRadius: activeCornerRadius, style: .continuous)
                        .fill(selectedTheme.baseSurface)
                        .overlay(
                            LinearGradient(
                                colors: [
                                    selectedTheme.accent.opacity(0.12),
                                    selectedTheme.secondaryAccent.opacity(0.08),
                                    Color.clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .clipShape(RoundedRectangle(cornerRadius: activeCornerRadius, style: .continuous))
                        )
                        .overlay(
                            LiquidEdgeGlowView(
                                cornerRadius: activeCornerRadius,
                                isIntense: isGlowIntense,
                                isEnabled: settings.showBorderGlow,
                                overrideColor: glowOverrideColor
                            )
                        )
                        .shadow(
                            color: settings.showShadows ? (glowOverrideColor ?? selectedTheme.accent).opacity(settings.showBorderGlow ? 0.36 : 0.22) : .clear,
                            radius: settings.showShadows ? (isGlowIntense ? 18 : 12) : 0,
                            y: settings.showShadows ? 6 : 0
                        )

                    Group {
                        if island.state == .s7Alert {
                            s7SideWingsAlertView
                                .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
                        } else if island.state == .s1Collapsed && hasActiveWings {
                            if studio.isSprintRunning {
                                LiveWritingWingsView(
                                    studio: studio,
                                    notchWidth: island.notchWidth,
                                    notchHeight: island.notchHeight
                                )
                                .transition(.opacity)
                            } else if settings.showAIWings && (voice.isListening || voice.isThinking) {
                                LiveAIWingsView(
                                    levels: voice.levels,
                                    isThinking: voice.isThinking,
                                    notchWidth: island.notchWidth,
                                    notchHeight: island.notchHeight
                                )
                                .transition(.opacity)
                            } else if settings.showMusicWings && media.isPlaying {
                                LiveMusicWingsView(
                                    media: media,
                                    accentColor: colorFor(.s4Music),
                                    notchWidth: island.notchWidth,
                                    notchHeight: island.notchHeight
                                )
                                .transition(.opacity)
                            } else if settings.showPrivacyWings && (status.isMicInUse || status.isCameraInUse) {
                                LivePrivacyWingsView(
                                    isMicInUse: status.isMicInUse,
                                    isCameraInUse: status.isCameraInUse,
                                    notchWidth: island.notchWidth,
                                    notchHeight: island.notchHeight
                                )
                                .transition(.opacity)
                            } else if settings.showNetworkVPNWings && extendedWings.isHighNetworkActivity {
                                LiveStatusWingsView(
                                    leftIcon: "arrow.down.circle.fill",
                                    leftColor: .cyan,
                                    rightText: extendedWings.downloadSpeedText,
                                    rightColor: .white,
                                    notchWidth: island.notchWidth,
                                    notchHeight: island.notchHeight
                                )
                                .transition(.opacity)
                            } else if !tray.files.isEmpty {
                                LiveStatusWingsView(
                                    leftIcon: "tray.full.fill",
                                    leftColor: colorFor(.s3Tray),
                                    rightText: "\(tray.files.count) files",
                                    rightColor: .white,
                                    notchWidth: island.notchWidth,
                                    notchHeight: island.notchHeight
                                )
                                .transition(.opacity)
                            } else if settings.showNetworkVPNWings && extendedWings.isVPNConnected {
                                LiveStatusWingsView(
                                    leftIcon: "lock.shield.fill",
                                    leftColor: .green,
                                    rightText: "VPN",
                                    rightColor: .green,
                                    notchWidth: island.notchWidth,
                                    notchHeight: island.notchHeight
                                )
                                .transition(.opacity)
                            }
                        } else if island.state == .s1Collapsed && !island.hasPhysicalNotch {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(settings.accentColor)
                                    .frame(width: 6, height: 6)
                                Text("NIRU")
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                            .transition(.opacity)
                        } else {
                            VStack(spacing: 10) {
                                Color.clear
                                    .frame(height: island.hasPhysicalNotch ? island.notchHeight : 8)

                                HStack(spacing: 8) {
                                    GlassPillTabBar(
                                        items: visibleNavItems,
                                        selectedState: island.state
                                    ) { targetState in
                                        if targetState == .s2Voice {
                                            AppDelegate.shared?.toggleAITray(controls: controls, productivity: productivity)
                                        } else {
                                            island.switchTo(targetState)
                                        }
                                    }

                                    Spacer(minLength: 4)

                                    if status.isMicInUse {
                                        Circle()
                                            .fill(Color.orange)
                                            .frame(width: 7, height: 7)
                                            .help("Microphone Active")
                                    }
                                    if status.isCameraInUse {
                                        Circle()
                                            .fill(Color.green)
                                            .frame(width: 7, height: 7)
                                            .help("Camera Active")
                                    }

                                    GlassCircleButton(
                                        icon: "slider.horizontal.3",
                                        size: 28,
                                        iconSize: 11,
                                        activeColor: colorFor(island.state)
                                    ) {
                                        AppDelegate.shared?.openSettings()
                                    }
                                    .help("NIRU Settings")

                                    GlassCircleButton(
                                        icon: "xmark",
                                        size: 28,
                                        iconSize: 10,
                                        activeColor: .pink
                                    ) {
                                        island.collapseToS1()
                                    }
                                    .help("Collapse Island")
                                }
                                .padding(.horizontal, 14)

                                Group {
                                    switch island.state {
                                    case .s2Voice:
                                        s2VoiceView
                                    case .s3Tray:
                                        s3TrayView
                                    case .s4Music:
                                        s4MusicView
                                    case .s5Home:
                                        s5HomeView
                                    case .s6ControlCenter:
                                        s6ControlCenterView
                                    case .s8Focus:
                                        focusTabView
                                    case .s1Collapsed, .s7Alert:
                                        EmptyView()
                                    }
                                }
                                .id(island.state)
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                                .padding(.horizontal, 14)
                                .padding(.bottom, 12)

                                Spacer(minLength: 0)
                            }
                            .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: activeCornerRadius, style: .continuous))
                }
            }
            .frame(width: islandWidth, height: islandHeight)
            .padding(.top, island.topOffset)
            .animation(settings.islandSpring, value: island.state)
            .animation(settings.islandSpring, value: island.isAlertExpanded)
            .animation(settings.islandSpring, value: voice.replyText.isEmpty)
            .animation(settings.islandSpring, value: settings.islandWidthScale)
            .animation(settings.islandSpring, value: settings.wingWidth)
            .onHover { hovering in
                if hovering {
                    autoHide.pointerEntered()
                } else {
                    autoHide.pointerExited()
                }
            }
            .onDrop(of: [UTType.fileURL], isTargeted: $fileShelf.isTargeted) { providers in
                autoHide.pointerEntered()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    showAirDropShelf = true
                    if island.state == .s1Collapsed {
                        island.switchTo(.s5Home)
                    }
                }
                return fileShelf.handleDrop(providers: providers)
            }

            Spacer()
        }
    }

    // MARK: - S7 Sideways-Expanding Notch Wings Alert & Hardware HUDs
    private var s7SideWingsAlertView: some View {
        VStack(spacing: 0) {
            if let alert = island.activeAlert {
                HStack(spacing: 0) {
                    ZStack {
                        Circle()
                            .fill(alert.leftColor.opacity(0.18))
                            .frame(width: 26, height: 26)
                        Image(systemName: alert.leftIcon)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(alert.leftColor)
                    }
                    .frame(width: wingWidth, height: max(38, island.notchHeight))
                    .transition(.move(edge: .trailing).combined(with: .opacity))

                    Spacer(minLength: island.notchWidth)

                    Group {
                        if let rightText = alert.rightText {
                            VStack(spacing: 3) {
                                Text(rightText)
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.white)

                                if let progress = alert.progress {
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.white.opacity(0.18))
                                            Capsule()
                                                .fill(alert.rightColor)
                                                .frame(width: max(3, geo.size.width * CGFloat(min(max(progress, 0), 1))))
                                        }
                                    }
                                    .frame(width: 34, height: 3.5)
                                }
                            }
                        } else {
                            ZStack {
                                Circle()
                                    .fill(alert.rightColor.opacity(0.18))
                                    .frame(width: 26, height: 26)
                                Image(systemName: alert.rightIcon)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(alert.rightColor)
                            }
                        }
                    }
                    .frame(width: wingWidth, height: max(38, island.notchHeight))
                    .transition(.move(edge: .leading).combined(with: .opacity))
                }

                if island.isAlertExpanded {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(alert.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(alert.subtitle)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.70))
                                .lineLimit(1)
                        }

                        Spacer()

                        if alert.title == "Copied to Clipboard", alert.subtitle != "Image copied" {
                            GlassCircleButton(icon: "doc.on.doc", size: 24, iconSize: 10, isActive: true, activeColor: alert.leftColor) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(alert.subtitle, forType: .string)
                                island.collapseToS1()
                            }
                            .help("Copy Again")
                        }

                        if let fileURL = alert.fileURL {
                            GlassCircleButton(icon: "folder.fill", size: 24, iconSize: 10, isActive: true, activeColor: .cyan) {
                                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                                island.collapseToS1()
                            }
                            .help("Show in Finder")
                        }

                        GlassCircleButton(icon: "xmark", size: 24, iconSize: 9) {
                            island.collapseToS1()
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    // MARK: - S2 Liquid Glass AI Voice View
    private var s2VoiceView: some View {
            NIRUAgentInterfaceView(
                voice: voice,
                draftPrompt: $draftPrompt,
                pendingConfirmation: $pendingConfirmation,
                accentColor: colorFor(.s2Voice),
                onInteraction: { island.registerInteraction() },
                onApproveAction: { command in
                    if let alert = AutomationEngine.execute(command, controls: controls, productivity: productivity) {
                        island.collapseToS1()
                        island.showTemporaryAlert(alert)
                    }
                }
            )
        }
    // MARK: - S3 Liquid Glass File Tray View
    private var s3TrayView: some View {
        let tint = colorFor(.s3Tray)
        return VStack(spacing: 8) {
            if tray.files.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: isDropTargeted ? "arrow.down.doc.fill" : "tray.and.arrow.down.fill")
                        .font(.title2)
                        .foregroundStyle(isDropTargeted ? tint : tint.opacity(0.85))
                    Text(isDropTargeted ? "Release to stash in notch" : "Drop files here to hold them")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.82))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .liquidGlassCard(isHighlighted: isDropTargeted, highlightColor: tint)
            } else {
                HStack(spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(tray.files, id: \.self) { url in
                                VStack(spacing: 4) {
                                    ZStack(alignment: .topTrailing) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 38, height: 38)
                                            .onTapGesture {
                                                NSWorkspace.shared.open(url)
                                            }

                                        GlassCircleButton(icon: "xmark", size: 18, iconSize: 8, activeColor: .red) {
                                            island.registerInteraction()
                                            tray.remove(url)
                                        }
                                        .offset(x: 6, y: -6)
                                    }

                                    Text(url.lastPathComponent)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.white.opacity(0.88))
                                        .lineLimit(1)
                                        .frame(width: 62)
                                }
                                .padding(8)
                                .liquidGlassCard(cornerRadius: 12, highlightColor: tint)
                                .onDrag {
                                    NSItemProvider(object: url as NSURL)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    GlassCircleButton(icon: "airdrop", size: 34, iconSize: 13, isActive: true, activeColor: .blue) {
                                                island.registerInteraction()
                                                AirDropHelper.share(tray.files)
                                            }
                                            .help("AirDrop Stashed Files")
                    GlassCircleButton(icon: "trash", size: 34, iconSize: 13, isActive: true, activeColor: .red) {
                        island.registerInteraction()
                        tray.clearAll()
                    }
                    .help("Clear Tray")
                    
                }
                .padding(10)
                .frame(maxHeight: .infinity)
                .liquidGlassCard(highlightColor: tint)
            }
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: - S4 Liquid Glass Music Player View
    private var s4MusicView: some View {
        PurpleMusicPlayerCard(media: media, accentColor: selectedTheme.accent) {
            autoHide.pointerEntered()
            island.registerInteraction()
        }
    }

    private var s5HomeView: some View {
        Group {
            if showAirDropShelf {
                NIRUAirDropShelfView(
                    shelf: fileShelf,
                    theme: selectedTheme,
                    onClose: {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            showAirDropShelf = false
                        }
                    },
                    onInteraction: { autoHide.pointerEntered() }
                )
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
            } else {
                NIRUHomeBentoView(
                    cpuPercent: system.cpuUsage,
                    ramPercent: system.ramTotalGB > 0 ? (system.ramUsedGB / system.ramTotalGB) * 100.0 : 0.0,
                    batteryPercent: Double(system.batteryLevel),
                    trackTitle: media.trackTitle,
                    artistName: media.artistName,
                    artworkURL: media.artworkURL,
                    isPlaying: media.isPlaying,
                    isIslandActive: (island.state != .s1Collapsed) && autoHide.isIslandVisible && !autoHide.isAIAgentOpen,
                    stashedFiles: fileShelf.stagedFiles.map(\.url),
                    stagedFileCount: fileShelf.stagedFiles.count,
                    theme: selectedTheme,
                    accentColor: selectedTheme.accent,
                    onPlayPause: { media.playPause() },
                    onPrevious: { media.previousTrack() },
                    onNext: { media.nextTrack() },
                    onInteraction: { autoHide.pointerEntered() },
                    onOpenAirDrop: {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            showAirDropShelf = true
                        }
                    },
                    onDropProviders: { providers in
                        autoHide.pointerEntered()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            showAirDropShelf = true
                        }
                        return fileShelf.handleDrop(providers: providers)
                    }
                )
            }
        }
    }

    private var focusTabView: some View {
        NIRUFocusBentoView(
            theme: selectedTheme,
            accentColor: selectedTheme.accent,
            onInteraction: { autoHide.pointerEntered() }
        )
    }
    private func quickAppButton(icon: String, color: Color, bundleID: String) -> some View {
        GlassCircleButton(icon: icon, size: 32, iconSize: 13, isActive: true, activeColor: color) {
            island.registerInteraction()
            system.openApp(bundleIdentifier: bundleID)
        }
    }

    private func statBar(label: String, valueText: String, fraction: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.78))
                Spacer()
                Text(valueText)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.14))
                    Capsule()
                        .fill(color)
                        .frame(width: max(6, geo.size.width * CGFloat(min(max(fraction, 0), 1))))
                        .animation(.easeOut(duration: 0.35), value: fraction)
                }
            }
            .frame(height: 6)
        }
    }

    // MARK: - S6 Liquid Glass Control Center
    private var s6ControlCenterView: some View {
        VStack(spacing: 8) {
            NIRUControlBentoView(
                wifiEnabled: Binding(
                    get: { controls.isWifiOn },
                    set: { newVal in
                        if controls.isWifiOn != newVal {
                            controls.toggleWiFi()
                        }
                    }
                ),
                activeContextName: Binding(
                    get: { status.connectedAudioDevice ?? (status.isBluetoothOn ? "Bluetooth" : "Nearby") },
                    set: { _ in status.refreshAll() }
                ),
                audioEnabled: $audioEnabled,
                studioModeEnabled: Binding(
                    get: { studio.isSprintRunning || isStudioOpen },
                    set: { newVal in
                        isStudioOpen = newVal
                        AppDelegate.shared?.openBookStudio()
                    }
                ),
                brightnessValue: $brightnessLevel,
                volumeValue: $volumeLevel,
                inputSourceLabel: Binding(
                    get: { status.keyboardLanguage },
                    set: { _ in }
                ),
                capsLockActive: $status.isCapsLockOn,
                micActive: $status.isMicInUse,
                cameraActive: $status.isCameraInUse,
                theme: selectedTheme,
                accentColor: selectedTheme.accent,
                onInteraction: {
                    autoHide.pointerEntered()
                    island.registerInteraction()
                    status.refreshAll()
                }
            )

            NIRUThemePickerStrip(selectedTheme: $selectedTheme) {
                autoHide.pointerEntered()
                island.registerInteraction()
            }
            .padding(.horizontal, 2)
        }
        .onAppear {
            brightnessLevel = MacBrightnessControl.getBrightness()
            MacBrightnessControl.startObservingBrightness { systemBrightness in
                isSyncingBrightnessFromSystem = true
                brightnessLevel = systemBrightness
                Task { @MainActor in
                    isSyncingBrightnessFromSystem = false
                }
            }
            volumeLevel = MacAudioControl.getVolume()
            audioEnabled = MacAudioControl.isEffectivelyUnmuted()
            controls.isMuted = !audioEnabled
            controls.volume = volumeLevel * 100.0
            MacAudioControl.startObservingVolumeAndMute { systemVolume, systemUnmuted in
                isSyncingAudioFromSystem = true
                volumeLevel = systemVolume
                audioEnabled = systemUnmuted
                controls.isMuted = !systemUnmuted
                controls.volume = systemVolume * 100.0
                Task { @MainActor in
                    isSyncingAudioFromSystem = false
                }
            }
        }
        .onDisappear {
            MacBrightnessControl.stopObservingBrightness()
            MacAudioControl.stopObservingVolumeAndMute()
        }
        .onChange(of: audioEnabled) { _, enabled in
            guard !isSyncingAudioFromSystem else { return }
            MacAudioControl.setMuted(!enabled)
            controls.isMuted = !enabled
            if enabled && volumeLevel <= 0.001 {
                let restored = 0.25
                volumeLevel = restored
                MacAudioControl.setVolume(restored)
                controls.volume = restored * 100.0
            }
        }
        .onChange(of: volumeLevel) { _, newVolume in
            guard !isSyncingAudioFromSystem else { return }
            MacAudioControl.setVolume(newVolume)
            controls.volume = newVolume * 100.0
            if newVolume > 0.001 && !audioEnabled {
                audioEnabled = true
                MacAudioControl.setMuted(false)
                controls.isMuted = false
            }
        }
        .onChange(of: brightnessLevel) { _, newBrightness in
            guard !isSyncingBrightnessFromSystem else { return }
            MacBrightnessControl.setBrightnessThrottled(newBrightness)
        }
        .onChange(of: autoHide.isIslandVisible) { _, visible in
            extendedWings.setThrottled(!visible || island.state == .s1Collapsed)
        }
        .onChange(of: island.state) { _, newState in
            extendedWings.setThrottled(!autoHide.isIslandVisible || newState == .s1Collapsed)
            if newState != .s5Home {
                showAirDropShelf = false
            }
        }
        .onDisappear {
            extendedWings.cleanup()
        }
    }
}
