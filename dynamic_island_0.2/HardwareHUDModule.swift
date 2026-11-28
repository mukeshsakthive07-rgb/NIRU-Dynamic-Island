import AppKit
import AudioToolbox
import Combine
import CoreAudio
import SwiftUI

@MainActor
final class HardwareHUDManager: ObservableObject {
    var onHUDAlert: ((NotchAlert, Double) -> Void)?

    nonisolated(unsafe) private var globalKeyMonitor: Any?
    nonisolated(unsafe) private var localKeyMonitor: Any?
    nonisolated(unsafe) private var defaultOutputDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var lastVolume: Float = -1
    private var lastMuted: Bool = false

    // Dynamically load Apple's DisplayServicesGetBrightness for live macOS brightness %
    private typealias DisplayServicesGetBrightnessFunc = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private var getBrightnessFunc: DisplayServicesGetBrightnessFunc?

    init() {
        loadDisplayServices()
        setupCoreAudioVolumeListener()
        setupMediaKeyMonitor()
    }

    deinit {
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m) }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m) }
    }

    // MARK: - 1. Live Volume & Mute (CoreAudio Listener — Instant, Zero Polling)
    private func setupCoreAudioVolumeListener() {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address, 0, nil, &size, &deviceID
        ) == noErr, deviceID != kAudioObjectUnknown else { return }

        defaultOutputDeviceID = deviceID
        lastVolume = currentSystemVolume(deviceID: deviceID)
        lastMuted = currentSystemMute(deviceID: deviceID)

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                self?.handleVolumeChanged()
            }
        }

        // Listen to Master (0) and Left Channel (1) volume + mute
        for element: UInt32 in [0, 1] {
            var volAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            AudioObjectAddPropertyListenerBlock(deviceID, &volAddr, DispatchQueue.main, block)

            var muteAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            AudioObjectAddPropertyListenerBlock(deviceID, &muteAddr, DispatchQueue.main, block)
        }
    }

    private func handleVolumeChanged() {
        guard defaultOutputDeviceID != kAudioObjectUnknown else { return }
        let vol = currentSystemVolume(deviceID: defaultOutputDeviceID)
        let muted = currentSystemMute(deviceID: defaultOutputDeviceID)

        guard abs(vol - lastVolume) > 0.005 || muted != lastMuted else { return }
        lastVolume = vol
        lastMuted = muted

        let pct = muted ? 0 : Int(round(vol * 100))
        let icon: String = {
            if muted || pct == 0 { return "speaker.slash.fill" }
            if pct < 34 { return "speaker.wave.1.fill" }
            if pct < 67 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        }()

        onHUDAlert?(
            NotchAlert(
                leftIcon: icon,
                leftColor: muted ? .red : .cyan,
                rightIcon: icon,
                rightColor: muted ? .red : .cyan,
                title: muted ? "Muted" : "Volume",
                subtitle: "System Audio",
                rightText: muted ? "Mute" : "\(pct)%",
                progress: Double(pct) / 100.0
            ),
            1.6
        )
    }

    private func currentSystemVolume(deviceID: AudioDeviceID) -> Float {
        for element: UInt32 in [0, 1] {
            var vol: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &vol) == noErr {
                return vol
            }
        }
        return 0.5
    }

    private func currentSystemMute(deviceID: AudioDeviceID) -> Bool {
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &addr),
           AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &muted) == noErr {
            return muted != 0
        }
        return false
    }

    // MARK: - 2. Live Display Brightness & Keyboard Backlight Keys
    private func setupMediaKeyMonitor() {
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { [weak self] event in
            self?.processMediaKey(event)
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .systemDefined) { [weak self] event in
            self?.processMediaKey(event)
            return event
        }
    }

    nonisolated private func processMediaKey(_ event: NSEvent) {
        guard event.subtype.rawValue == 8 else { return } // NX_SUBTYPE_AUX_CONTROL_BUTTONS
        let keyCode = (event.data1 & 0xFFFF0000) >> 16
        let keyFlags = event.data1 & 0x0000FFFF
        let isKeyDown = ((keyFlags & 0xFF00) >> 8) == 0x0A
        guard isKeyDown else { return }

        // 2 = Brightness Up, 3 = Brightness Down, 21 = Kbd Backlight Up, 22 = Kbd Backlight Down
        if keyCode == 2 || keyCode == 3 {
            Task { @MainActor in
                // Brief 40ms wait so macOS applies the new brightness value before we read it
                try? await Task.sleep(nanoseconds: 15_000_000)
                self.emitBrightnessHUD()
            }
        } else if keyCode == 21 || keyCode == 22 {
            Task { @MainActor in
                let isUp = (keyCode == 21)
                self.onHUDAlert?(
                    NotchAlert(
                        leftIcon: isUp ? "light.max" : "light.min",
                        leftColor: .white,
                        rightIcon: "keyboard",
                        rightColor: .white,
                        title: "Keyboard Backlight",
                        subtitle: isUp ? "Increased" : "Decreased",
                        rightText: isUp ? "Up" : "Down"
                    ),
                    1.4
                )
            }
        }
    }

    // Replace your existing brightness typealias & properties with these:
    // Replace your existing brightness typealias & properties with these:
        private typealias CoreDisplayGetBrightnessFunc = @convention(c) (CGDirectDisplayID) -> Double

        private var coreDisplayGetBrightnessFunc: CoreDisplayGetBrightnessFunc?

        private func loadDisplayServices() {
            let dsPaths = [
                "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
                "/System/Library/PrivateFrameworks/DisplayServices.framework/Versions/A/DisplayServices"
            ]
            for path in dsPaths {
                if let handle = dlopen(path, RTLD_LAZY),
                   let sym = dlsym(handle, "DisplayServicesGetBrightness") {
                    getBrightnessFunc = unsafeBitCast(sym, to: DisplayServicesGetBrightnessFunc.self)
                    break
                }
            }

            if let cdHandle = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY),
               let cdSym = dlsym(cdHandle, "CoreDisplay_Display_GetUserBrightness") {
                coreDisplayGetBrightnessFunc = unsafeBitCast(cdSym, to: CoreDisplayGetBrightnessFunc.self)
            }
        }

        private func builtInDisplayID() -> CGDirectDisplayID {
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

        private func readCurrentBrightness() -> Float {
            let displayID = builtInDisplayID()

            if let fn = getBrightnessFunc {
                var value: Float = -1
                if fn(displayID, &value) == 0, value >= 0 {
                    return value
                }
            }

            if let cdFn = coreDisplayGetBrightnessFunc {
                let value = Float(cdFn(displayID))
                if value >= 0 && value <= 1 {
                    return value
                }
            }

            return 0.5
        }

        private func emitBrightnessHUD() {
            let brightness = readCurrentBrightness()
            let pct = Int(round(min(max(brightness, 0), 1) * 100))

            onHUDAlert?(
                NotchAlert(
                    leftIcon: pct < 45 ? "sun.min.fill" : "sun.max.fill",
                    leftColor: .yellow,
                    rightIcon: "sun.max.fill",
                    rightColor: .yellow,
                    title: "Display Brightness",
                    subtitle: "Built-in Display",
                    rightText: "\(pct)%",
                    progress: Double(pct) / 100.0
                ),
                1.6
            )
        }
    }

