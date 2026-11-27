import Flutter
import AVFoundation
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let navigationSpeech = AVSpeechSynthesizer()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "com.example.timeme/navigation-speech",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(code: "unavailable", message: "Speech service unavailable", details: nil))
        return
      }
      switch call.method {
      case "speak":
        guard let text = call.arguments as? String, !text.isEmpty else {
          result(FlutterError(code: "invalid_text", message: "Speech text is empty", details: nil))
          return
        }
        do {
          try AVAudioSession.sharedInstance().setCategory(.playback, options: [.duckOthers])
          try AVAudioSession.sharedInstance().setActive(true)
          let utterance = AVSpeechUtterance(string: text)
          utterance.voice = AVSpeechSynthesisVoice(language: Locale.current.identifier)
          self.navigationSpeech.speak(utterance)
          result(nil)
        } catch {
          result(FlutterError(code: "speech_failed", message: error.localizedDescription, details: nil))
        }
      case "stop":
        self.navigationSpeech.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
