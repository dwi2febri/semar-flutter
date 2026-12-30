import Flutter
import LocalAuthentication
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "com.bkkjateng.siabsen/biometrics",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "isAvailable", "authenticate":
        let context = LAContext()
        context.localizedFallbackTitle = ""
        let policy = LAPolicy.deviceOwnerAuthenticationWithBiometrics
        guard context.canEvaluatePolicy(policy, error: nil) else {
          result(false)
          return
        }
        if call.method == "isAvailable" {
          result(true)
          return
        }
        context.evaluatePolicy(policy, localizedReason: "Buka aplikasi Ruang Hadir") { success, _ in
          context.invalidate()
          DispatchQueue.main.async { result(success) }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
