import AVFoundation
import CoreAudio
import IOKit

enum Microphone {
    /// The default microphone, or the built-in one if the default is Bluetooth.
    /// A headset drops to call quality, and media goes quiet, when an app opens its microphone.
    static func choose() -> AVCaptureDevice? {
        guard let device = AVCaptureDevice.default(for: .audio) else { return nil }
        // A closed lid turns the built-in microphone off.
        guard isBluetooth(device), !lidIsClosed else { return device }
        return AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInMicrophone], mediaType: .audio, position: .unspecified)
            .devices.first { UInt32(bitPattern: $0.transportType) == kAudioDeviceTransportTypeBuiltIn } ?? device
    }

    static func isBluetooth(_ device: AVCaptureDevice) -> Bool {
        [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(UInt32(bitPattern: device.transportType))
    }

    private static var lidIsClosed: Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, nil, 0)?.takeRetainedValue() as? Bool ?? false
    }
}
