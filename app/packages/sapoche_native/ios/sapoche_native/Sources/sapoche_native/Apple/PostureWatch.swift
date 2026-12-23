import Flutter
import UIKit

/// Tells the screen how the phone is held (posture.dart), whatever way up the screen is drawn: iOS turns the screen at once to
/// the way the phone is held when an app lets go of it. With the lock of the Control Center on it goes on saying upright.
@MainActor
final class PostureWatch {
    private let channel: FlutterMethodChannel
    private var observer: NSObjectProtocol?
    private var told: String?

    init(messenger: FlutterBinaryMessenger) {
        channel = FlutterMethodChannel(name: "app.sapoche/posture", binaryMessenger: messenger)
        channel.setMethodCallHandler { [weak self] call, result in
            switch call.method {
            case "watch":
                self?.start()
                result(true)
            case "stop":
                self?.stop()
                result(nil)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    private func start() {
        stop()
        told = nil
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        observer = NotificationCenter.default.addObserver(forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        look()
    }

    private func stop() {
        guard let observer else { return }
        NotificationCenter.default.removeObserver(observer)
        self.observer = nil
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
    }

    private func look() {
        let posture: String
        switch UIDevice.current.orientation {
        case .portrait: posture = "upright"
        case .landscapeLeft, .landscapeRight: posture = "side"
        case .faceUp, .faceDown: posture = "flat"
        default: return // Upside down, or not known yet: the last one stands
        }
        if posture == told { return }
        told = posture
        channel.invokeMethod("posture", arguments: posture)
    }
}
