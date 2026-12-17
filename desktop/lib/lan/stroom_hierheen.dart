/// Een nummer dat één keer over mobiele data gaat: het klinkt hier al terwijl het binnenkomt, en blijft daarna hier
/// staan.
///
/// **Waarom (Saber, 17-12-2026: "Meteen spelen en bewaren").** Op mobiele data speelt een gsm alleen wat erop staat
/// ("Buiten alleen gsm", 02-11-2026). Een tik op een nieuw nummer wachtte daarom tot het op de pc geland was, haalde
/// het dan helemaal hierheen, en begon pas daarna: de lange wacht waar Saber over klaagde, twee keer na elkaar. Gewoon
/// meestromen kon niet, want dan ging hetzelfde nummer twee keer over de bundel: één keer om te horen, één keer om te
/// bewaren.
///
/// Nu haalt dit toestel het bestand terwijl de pc het nog binnenkrijgt (`/groei/<id>.flac`), schrijft het weg, en voedt
/// er zijn eigen groeistroom mee (groeistroom.dart). mpv speelt van 127.0.0.1, met dezelfde rekensom als op de pc voor
/// "staat er genoeg om door te spelen". Is het heel, dan wordt datzelfde bestand de kopie ([OfflineStore.neemOver]).
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../flac_frames.dart';
import '../flac_tags.dart' show flacAudioBegin;
import '../groeistroom.dart';
import '../offline.dart' show verzoekZonderSleutel;

/// Zo vaak na elkaar mag een vraag niets opleveren voordat dit het opgeeft. Met de pauzes ertussen ruim een minuut: een
/// tunnel of een parkeergarage.
const kStroomMislukt = 10;

/// De map van deze app waar zulke nummers binnenkomen (paths.dart).
const kStroomMap = 'stroom';

class StroomHierheen {
  StroomHierheen({
    required this.groei,
    required this.map,
    required this.adres,
    this.volgende,
    this.mag,
    this.stilte = const Duration(seconds: 60),
    this.pauze = const Duration(seconds: 1),
    this.spoor,
    http.Client? client,
  }) : _http = client ?? http.Client() {
    groei.bijSluiten = _ruimOp;
    unawaited(_haal().then(_klaar.complete));
  }

  /// De groeistroom van dit toestel die hiermee gevoed wordt; [Groei.adres] is wat mpv speelt.
  final Groei groei;

  /// Waar het bestand binnenkomt.
  final Directory map;

  /// Het adres op de pc, NU: bij elke vraag opnieuw, want onderweg wisselt de verbinding. Null: even geen pc.
  final String? Function() adres;

  /// Het bestand op de pc is weg (de uploader haakte af): wacht tot de volgende er is. False: er komt er geen meer.
  /// Null: het bestand staat er al helemaal, en er komt dus nooit een ander.
  final Future<bool> Function()? volgende;

  /// Mag dit bestand zo over mobiele data, gezien zijn kop? Null: altijd.
  final bool Function(FlacStroominfo kop)? mag;

  /// Zo lang niets is een verbinding die weg is.
  final Duration stilte;

  /// De eerste pauze na een mislukte vraag; elke volgende twee keer zo lang, tot vijftien keer.
  final Duration pauze;

  final void Function(String regel)? spoor;
  final http.Client _http;
  final _klaar = Completer<File?>();
  final _gestopt = Completer<void>();
  final _bestanden = <File>[];

  /// Het hele bestand, zodra het er is. Null: het kwam er niet, of je stopte het.
  Future<File?> get bestand => _klaar.future;

  bool get _stop => _gestopt.isCompleted;

  /// Niet meer nodig. Is het er al helemaal, dan verandert dit niets.
  void stop() {
    if (_stop) return;
    _gestopt.complete();
    // Ook een verbinding die zwijgt: anders wacht dit nog een minuut op het volgende stuk.
    _http.close();
  }

  void _zeg(String s) => spoor?.call('hierheen "${groei.naam}": $s');

  Future<File?> _haal() async {
    final klok = Stopwatch()..start();
    File? f;
    try {
      f = await _haalAlles();
    } catch (e) {
      _zeg('mislukt: $e');
    }
    if (f == null) {
      groei.opgegeven(waarom: _stop ? 'gestopt' : 'kwam niet hierheen');
    } else {
      groei.compleet();
      final mb = f.lengthSync() / 1048576, s = klok.elapsedMilliseconds / 1000;
      _zeg('${mb.toStringAsFixed(1)} MB in ${s.toStringAsFixed(1)} s');
    }
    _http.close();
    return f;
  }

  Future<File?> _haalAlles() async {
    File? f;
    RandomAccessFile? uit;
    var al = 0, totaal = 0, mislukt = 0;
    var kopKlaar = false;

    // Het halve bestand weg: het volgende is een ander bestand.
    Future<void> overnieuw() async {
      await uit?.close();
      uit = null;
      groei.afgebroken();
      _gooiWeg(f);
      f = null;
      al = 0;
      kopKlaar = false;
    }

    try {
      while (!_stop) {
        if (mislukt > 0) {
          if (mislukt >= kStroomMislukt) {
            _zeg('opgegeven op $al van $totaal bytes');
            return null;
          }
          await _wacht(pauze * min(15, 1 << min(mislukt - 1, 4)));
          if (_stop) return null;
        }
        final naar = adres();
        if (naar == null) {
          mislukt++;
          continue;
        }
        final http.StreamedResponse res;
        try {
          final vraag = verzoekZonderSleutel(naar);
          if (al > 0) vraag.headers[HttpHeaders.rangeHeader] = 'bytes=$al-';
          res = await _http.send(vraag).timeout(stilte);
        } catch (_) {
          mislukt++;
          continue;
        }
        final code = res.statusCode, heel = _geheel(res);
        if (al > 0 && (code != HttpStatus.partialContent || heel != totaal)) {
          _laat(res);
          if (code >= 500) {
            mislukt++;
            continue;
          }
          // Hetzelfde antwoord als waar mpv het mee doet (`Groeistroom._verzoek`): dit bestand houdt hier op.
          _zeg('het bestand op de pc is weg op $al van $totaal bytes');
          await overnieuw();
          if (!(await volgende?.call() ?? false)) return null;
          mislukt++;
          continue;
        }
        if (al == 0 && code != HttpStatus.ok && code != HttpStatus.partialContent) {
          _laat(res);
          if (code == HttpStatus.unauthorized || code == HttpStatus.forbidden) return null;
          if (code < 500 && !(await volgende?.call() ?? false)) return null;
          mislukt++;
          continue;
        }
        if (al == 0) {
          if (heel <= 0) {
            _laat(res);
            return null;
          }
          totaal = heel;
          await overnieuw();
          f = File('${map.path}${Platform.pathSeparator}${groei.id}_${_bestanden.length + 1}.flac');
          _bestanden.add(f!);
          uit = await f!.open(mode: FileMode.write);
          groei.poging(pad: f!.path, totaal: totaal);
        }
        final begon = al;
        var weigert = false;
        try {
          await for (final stuk in res.stream.timeout(stilte)) {
            if (_stop) return null;
            await uit!.writeFrom(stuk);
            al += stuk.length;
            if (!kopKlaar) {
              if (flacAudioBegin(f!) case final k?) {
                kopKlaar = true;
                final si = flacStroominfo(await _kop(f!, k));
                if (si == null || si.frequentie <= 0) {
                  _zeg('geen leesbare kop');
                  return null;
                }
                if (!(mag?.call(si) ?? true)) {
                  weigert = true;
                  break;
                }
                groei.goedgekeurd(Duration(milliseconds: si.monsters * 1000 ~/ si.frequentie), kopBytes: k);
              }
            }
          }
        } on FileSystemException {
          rethrow; // geen ruimte meer
        } catch (_) {
          // De verbinding viel weg, of de uploader op de pc haakte af: de volgende vraag zegt welke van de twee.
        }
        if (weigert) {
          _zeg('te groot om zo over mobiele data te gaan');
          return null;
        }
        if (al >= totaal && kopKlaar) return f;
        if (al >= totaal) return null;
        mislukt = al > begon ? 1 : mislukt + 1;
      }
      return null;
    } finally {
      await uit?.close();
    }
  }

  Future<void> _wacht(Duration d) => Future.any([Future<void>.delayed(d), _gestopt.future]);

  static void _laat(http.StreamedResponse res) => unawaited(res.stream.listen(null, onError: (_) {}).cancel());

  /// Hoe groot het hele bestand is, ook als er maar een stuk gevraagd werd.
  static int _geheel(http.StreamedResponse res) {
    final m = RegExp(r'/(\d+)\s*$').firstMatch(res.headers[HttpHeaders.contentRangeHeader] ?? '');
    return m != null ? int.parse(m.group(1)!) : (res.contentLength ?? 0);
  }

  static Future<Uint8List> _kop(File f, int lengte) async {
    final b = BytesBuilder(copy: false);
    await for (final s in f.openRead(0, lengte)) {
      b.add(s);
    }
    return b.takeBytes();
  }

  static void _gooiWeg(File? f) {
    try {
      f?.deleteSync();
    } catch (_) {/* wordt nog gelezen: dan bij het sluiten, of bij de volgende start ([ruimOp]) */}
  }

  void _ruimOp() {
    stop();
    _bestanden.forEach(_gooiWeg);
  }

  /// Bij het opstarten: wat er nog ligt van een app die midden in een nummer stopte.
  static void ruimOp(Directory map) {
    try {
      for (final f in map.listSync()) {
        if (f is File) _gooiWeg(f);
      }
    } catch (_) {/* dan blijft het een keer liggen */}
  }
}
