import AVFoundation
import Speech

#if os(iOS)
  import Flutter
  import UIKit
#else
  import FlutterMacOS
#endif

/// Inspreken bij "Zeg wat je wil horen" (Saber, 16-12-2026): de spraakherkenning van Apple, dus gratis. Dart regelt de
/// rest (lib/inspraak.dart): de stilte, de melding en de muziek die zachter gaat.
///
/// Hetzelfde bestand voor de iPad en de Mac (test/inspraak_test.dart kijkt of ze gelijk zijn). De geluidssessie gaat nooit
/// uit terwijl je muziek erin speelt.
final class Inspraak: NSObject, FlutterStreamHandler {
  private let motor = AVAudioEngine()
  private var vraag: SFSpeechAudioBufferRecognitionRequest?
  private var taak: SFSpeechRecognitionTask?
  private var oor: FlutterEventSink?
  private var tapt = false
  /// Welke beurt er loopt: een antwoord van een vorige telt niet meer.
  private var beurt = 0
  private var kanaal: FlutterMethodChannel?
  private var hoort: FlutterEventChannel?

  #if os(iOS)
    private var vorige: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    private var speelde = true
  #endif

  /// Je koos "Inspreken" op het icoon (Saber, 16-12-2026: ook "buiten de app"). Dart haalt het op met "gevraagd": nu,
  /// of zodra het scherm er staat.
  private static var gevraagd = false
  private static weak var laatste: Inspraak?
  static let snelkoppeling = "com.debridmedia.music.inspreken"

  static func vanBuiten() {
    gevraagd = true
    laatste?.kanaal?.invokeMethod("nu", arguments: nil)
  }

  init(boodschapper: FlutterBinaryMessenger) {
    super.init()
    Inspraak.laatste = self
    let h = FlutterEventChannel(name: "debridmusic/inspraak_hoort", binaryMessenger: boodschapper)
    h.setStreamHandler(self)
    hoort = h
    let k = FlutterMethodChannel(name: "debridmusic/inspraak", binaryMessenger: boodschapper)
    k.setMethodCallHandler { [weak self] call, result in
      guard let zelf = self else { return result(nil) }
      let a = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "kan":
        result(true)
      case "gevraagd":
        result(Inspraak.gevraagd)
        Inspraak.gevraagd = false
      case "begin":
        zelf.metRecht { mag in
          guard mag else { return result("recht") }
          result(
            zelf.begin(
              talen: a["talen"] as? [String] ?? ["nl-NL"], woorden: a["woorden"] as? [String] ?? [],
              speelt: a["speelt"] as? Bool ?? true))
        }
      case "stop":
        // Klaar met praten: geef wat je hebt.
        zelf.microfoonUit()
        zelf.vraag?.endAudio()
        result(nil)
      case "weg":
        zelf.weg()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    kanaal = k
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    oor = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    oor = nil
    weg()
    return nil
  }

  private func metRecht(_ dan: @escaping (Bool) -> Void) {
    SFSpeechRecognizer.requestAuthorization { stand in
      guard stand == .authorized else {
        DispatchQueue.main.async { dan(false) }
        return
      }
      AVCaptureDevice.requestAccess(for: .audio) { mag in
        DispatchQueue.main.async { dan(mag) }
      }
    }
  }

  private func herkenner(_ talen: [String]) -> SFSpeechRecognizer? {
    for t in talen {
      if let h = SFSpeechRecognizer(locale: Locale(identifier: t)), h.isAvailable { return h }
    }
    return nil
  }

  /// Nil als het luistert, anders waarom niet.
  private func begin(talen: [String], woorden: [String], speelt: Bool) -> String? {
    weg()
    let mijn = beurt
    guard let h = herkenner(talen) else { return "taal" }
    #if os(iOS)
      let sessie = AVAudioSession.sharedInstance()
      vorige = (sessie.category, sessie.mode, sessie.categoryOptions)
      speelde = speelt
      do {
        // Opnemen terwijl de muziek doorspeelt, uit dezelfde luidspreker.
        try sessie.setCategory(
          .playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
        try sessie.setActive(true)
      } catch {
        sessieTerug()
        return "microfoon"
      }
    #endif
    let invoer = motor.inputNode
    let vorm = invoer.outputFormat(forBus: 0)
    // Zonder microfoon is dit 0, en dan laat installTap de app omvallen.
    guard vorm.sampleRate > 0, vorm.channelCount > 0 else {
      sessieTerug()
      return "microfoon"
    }
    let v = SFSpeechAudioBufferRecognitionRequest()
    v.shouldReportPartialResults = true
    v.taskHint = .search
    // Namen van je artiesten, lijsten en kamers; Apple raadt hoogstens honderd aan.
    v.contextualStrings = Array(woorden.prefix(100))
    vraag = v
    invoer.installTap(onBus: 0, bufferSize: 1024, format: vorm) { [weak self] stuk, _ in
      v.append(stuk)
      guard let data = stuk.floatChannelData?[0], stuk.frameLength > 0 else { return }
      var som: Float = 0
      for i in 0..<Int(stuk.frameLength) { som += data[i] * data[i] }
      let db = 10 * log10(max(som / Float(stuk.frameLength), 1e-9))
      let niveau = Double(min(max((db + 50) / 40, 0), 1))
      DispatchQueue.main.async { self?.zeg(mijn, ["soort": "niveau", "waarde": niveau]) }
    }
    tapt = true
    taak = h.recognitionTask(with: v) { [weak self] uitslag, fout in
      DispatchQueue.main.async {
        guard let zelf = self, zelf.beurt == mijn else { return }
        if let u = uitslag {
          zelf.zeg(
            mijn,
            [
              "soort": "woorden",
              "tekst": u.bestTranscription.formattedString,
              "ook": u.isFinal ? u.transcriptions.dropFirst().prefix(3).map { $0.formattedString } : [],
              "klaar": u.isFinal,
            ])
          if u.isFinal { zelf.weg() }
        } else if let f = fout as NSError? {
          // 1110: geen spraak gehoord. 203 en 216: gestopt voor er iets gezegd was.
          zelf.zeg(mijn, ["soort": "fout", "code": [1110, 203, 216].contains(f.code) ? "niets" : "fout \(f.code)"])
          zelf.weg()
        }
      }
    }
    do {
      motor.prepare()
      try motor.start()
    } catch {
      weg()
      return "microfoon"
    }
    zeg(mijn, ["soort": "luistert"])
    return nil
  }

  private func zeg(_ voor: Int, _ wat: [String: Any]) {
    if voor == beurt { oor?(wat) }
  }

  private func microfoonUit() {
    if tapt {
      motor.inputNode.removeTap(onBus: 0)
      tapt = false
    }
    if motor.isRunning { motor.stop() }
    sessieTerug()
  }

  /// De sessie weer zoals ze was. Speelt de app, dan niet uitzetten: dan valt je muziek stil. Speelt hij niet, dan wel:
  /// anders legt de gewone sessie straks de muziek van een andere app stil.
  private func sessieTerug() {
    #if os(iOS)
      guard let v = vorige else { return }
      vorige = nil
      if !speelde { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
      try? AVAudioSession.sharedInstance().setCategory(v.0, mode: v.1, options: v.2)
    #endif
  }

  private func weg() {
    beurt += 1
    microfoonUit()
    taak?.cancel()
    taak = nil
    vraag = nil
  }
}
