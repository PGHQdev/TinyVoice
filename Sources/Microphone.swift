import AVFoundation
import CoreAudio
import IOKit

enum Microphone {
    struct Choice: Identifiable { let id: String, name: String, isBluetooth: Bool }

    /// The user's choice in Settings. Nil: automatic.
    static var preferred: Choice? {
        get {
            guard let saved = UserDefaults.standard.dictionary(forKey: "microphone") as? [String: String],
                  let id = saved["id"], let name = saved["name"] else { return nil }
            return Choice(id: id, name: name, isBluetooth: false)
        }
        set { UserDefaults.standard.set(newValue.map { ["id": $0.id, "name": $0.name] }, forKey: "microphone") }
    }

    static func all() -> [Choice] {
        let types: [AVCaptureDevice.DeviceType]
        if #available(macOS 14, *) { types = [.microphone] } else { types = [.builtInMicrophone, .externalUnknown] }
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .audio, position: .unspecified)
            .devices.map { Choice(id: $0.uniqueID, name: $0.localizedName, isBluetooth: isBluetooth($0)) }
    }

    /// The user's choice while it is connected, or the automatic one.
    static func choose() -> AVCaptureDevice? {
        if let id = preferred?.id, let device = AVCaptureDevice(uniqueID: id), device.isConnected,
           !(isBuiltIn(device) && lidIsClosed) { return device }
        return automatic()
    }

    /// The default microphone, or the built-in one if the default is Bluetooth.
    /// A headset drops to call quality, and media goes quiet, when an app opens its microphone.
    static func automatic() -> AVCaptureDevice? {
        guard let device = AVCaptureDevice.default(for: .audio) else { return nil }
        // A closed lid turns the built-in microphone off.
        guard isBluetooth(device), !lidIsClosed else { return device }
        return AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInMicrophone], mediaType: .audio, position: .unspecified)
            .devices.first(where: isBuiltIn) ?? device
    }

    static func isBluetooth(_ device: AVCaptureDevice) -> Bool {
        [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(UInt32(bitPattern: device.transportType))
    }

    private static func isBuiltIn(_ device: AVCaptureDevice) -> Bool {
        UInt32(bitPattern: device.transportType) == kAudioDeviceTransportTypeBuiltIn
    }

    private static var lidIsClosed: Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, nil, 0)?.takeRetainedValue() as? Bool ?? false
    }
}
