import AudioToolbox
import Foundation

import FlutterMacOS

/// Het papiergeluid bij het bladeren in een boekje (lib/boekje/ritsel.dart).
///
/// Een systeemgeluid raakt de audiosessie niet aan: de muziek speelt gewoon door, ook die van een andere app.
final class Ritsel {
  private let kanaal: FlutterMethodChannel
  private var geluiden: [String: SystemSoundID] = [:]

  init(boodschapper: FlutterBinaryMessenger) {
    kanaal = FlutterMethodChannel(name: "debridmusic/ritsel", binaryMessenger: boodschapper)
    kanaal.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "laad":
        for pad in call.arguments as? [String] ?? [] where self?.geluiden[pad] == nil {
          var nummer: SystemSoundID = 0
          if AudioServicesCreateSystemSoundID(URL(fileURLWithPath: pad) as CFURL, &nummer) == kAudioServicesNoError {
            self?.geluiden[pad] = nummer
          }
        }
        result(nil)
      case "speel":
        if let pad = call.arguments as? String, let nummer = self?.geluiden[pad] {
          AudioServicesPlaySystemSound(nummer)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
