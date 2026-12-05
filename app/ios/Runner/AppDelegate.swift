import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let discordPresence = DiscordPresenceBridge()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "resong/discord_presence",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [discordPresence = self.discordPresence] call, result in
      switch call.method {
      case "getStatus":
        result(discordPresence.status)
      case "authorize":
        discordPresence.authorize { Self.completeDiscordCall(result, error: $0) }
      case "setActivity":
        guard discordPresence.status != "unavailable" else {
          Self.completeDiscordCall(result, error: "discord_unavailable")
          return
        }
        guard
          let arguments = call.arguments as? [String: Any],
          arguments["type"] as? String == "listening",
          let rawTitle = arguments["title"] as? String,
          let rawArtist = arguments["artist"] as? String
        else {
          Self.completeDiscordCall(result, error: "invalid_activity")
          return
        }
        let title = Self.discordActivityText(rawTitle)
        guard !title.isEmpty else {
          Self.completeDiscordCall(result, error: "invalid_activity")
          return
        }
        discordPresence.setActivity(title: title, artist: Self.discordActivityText(rawArtist)) {
          Self.completeDiscordCall(result, error: $0)
        }
      case "clearActivity":
        Self.completeDiscordCall(result, error: discordPresence.clearActivity())
      case "disconnect":
        discordPresence.disconnect { Self.completeDiscordCall(result, error: $0) }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func completeDiscordCall(_ result: FlutterResult, error: String?) {
    if let error {
      result(FlutterError(code: error, message: nil, details: nil))
    } else {
      result(nil)
    }
  }

  private static func discordActivityText(_ value: String) -> String {
    let cleaned = value.replacingOccurrences(
      of: "[\\x00-\\x1F\\x7F]", with: " ", options: .regularExpression
    ).trimmingCharacters(in: .whitespacesAndNewlines)
    var text = ""
    var bytes = 0
    for scalar in cleaned.unicodeScalars {
      let length = String(scalar).utf8.count
      guard bytes + length <= 128 else { break }
      text.unicodeScalars.append(scalar)
      bytes += length
    }
    // Discord's SDK accepts field lengths of 2–128; quote single-character titles.
    return text.unicodeScalars.count == 1 ? "\"\(text)\"" : text
  }
}
