import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../uitvoerbaar.dart';

import 'package:flutter/foundation.dart';

/// Converts a track on the fly when a speaker cannot take the original.
///
/// This exists for one reason: **Sonos plays FLAC to 24 bit but only to 48 kHz, and skips a file
/// above that instead of downsampling it.** No error is raised anywhere — the track simply does
/// not play, and a hi-res album goes quiet song by song. Converting to 24/48 keeps the best
/// quality Sonos will actually accept.
///
/// Only ever used for a speaker with a stated ceiling. The Shield, the KEF and this app all get
/// the untouched file.
/// Hoe er omgezet wordt: welke vlaggen bij welk doel horen.
///
/// **Waarom dit een ding is en geen paar losse parameters.** Er zijn nu twee afnemers van dezelfde
/// omzetter met tegengestelde wensen. Een speaker krijgt een weggooikopie en wil hem SNEL; een
/// telefoon op mobiele data wil hem KLEIN en bewaart hem even. Die twee met één set vlaggen
/// bedienen betekent dat de een altijd de verkeerde krijgt.
///
/// De [naam] gaat mee in de cachesleutel. Zonder dat zou een wijziging aan de vlaggen hieronder
/// stilzwijgend oude bestanden blijven serveren die met de vórige vlaggen gemaakt zijn — en dat is
/// precies het soort fout dat maanden meegaat.
class Omzetrecept {
  const Omzetrecept(
      {required this.naam, required this.compressie, required this.bewaar, this.zonderHoes = false, this.eq, String? basis})
      : _basis = basis;

  /// Een EQ-keten van Speaker & Room DSP ([lavfiKeten] in dsp.dart), vóór het herbemonsteren. Null: geen bewerking.
  final String? eq;
  final String? _basis;

  /// Het recept waar dit van afgeleid is: [receptCast] of [receptStroom], ook met een EQ erbij. Voor de cachemap.
  String get basis => _basis ?? naam;

  /// Dit recept met een EQ-keten. De keten gaat (als hash) in de [naam] en dus in de cachesleutel: een ander profiel is
  /// een andere omzetting, en een oude mag nooit doorgaan voor een nieuwe.
  Omzetrecept metEq(String keten) => Omzetrecept(
        naam: '${basis}q${sha1.convert(utf8.encode(keten)).toString().substring(0, 10)}',
        compressie: compressie,
        bewaar: bewaar,
        zonderHoes: zonderHoes,
        eq: keten,
        basis: basis,
      );

  /// Kort, en uniek per set vlaggen. Gaat in de cachesleutel.
  final String naam;

  /// FLAC-compressieniveau. Hoger is kleiner en trager.
  final int compressie;

  /// Hoeveel omgezette bestanden er in deze map bewaard blijven.
  final int bewaar;

  /// De hoes uit het origineel NIET meenemen (`-vn`). Voor een speaker: die krijgt zijn hoes apart, als adres. Gezien
  /// 01-11-2026: "Bad" (24/192 → 24/96 voor een Nest) droeg een PICTURE-blok van 14 MB, dat bij elk nummer eerst over het
  /// netwerk moest; de Nest "Hal" begon pas na ~8 s en bleef aan het eind van het nummer hangen.
  ///
  /// Anders gaat de hoes ongewijzigd mee (`-c:v copy`). Zonder die vlag codeerde ffmpeg hem opnieuw, als PNG, en die is
  /// vele malen groter dan de JPEG in het origineel. Gemeten op Adele "Hello" (24/192, hoes 1,45 MB), 20 s: naar de gsm
  /// 4,36 MB met een hoes van 3,23 MB, met `copy` 2,58 MB; naar een speaker 12,1 MB (hoes 6,0 MB), met `-vn` 6,1 MB.
  final bool zonderHoes;
}

/// Voor een speaker: snelheid boven grootte, want de kopie wordt na het spelen weggegooid.
const receptCast = Omzetrecept(naam: 'c1', compressie: 0, bewaar: 24, zonderHoes: true);

/// Voor een gekoppeld toestel: grootte boven snelheid, want elke byte gaat over iemands databundel.
///
/// Niveau 5 scheelt tegenover 0 ruwweg acht tot twaalf procent, en dat is precies waar deze stroom
/// voor bestaat. Meer bewaren dan bij cast, want dit is een ALBUM dat iemand aan het luisteren is en
/// niet één nummer op een speaker: vierentwintig is minder dan één plaat.
const receptStroom = Omzetrecept(naam: 's6', compressie: 5, bewaar: 60);

/// De opdracht voor ffmpeg. Zuiver, want hier zitten de fouten die je pas op het toestel hoort.
///
/// **`-sample_fmt` volgt de bitdiepte, en dat is een reparatie.** Hier stond altijd `s32`, met een
/// commentaar dat zelf al waarschuwde dat die vlag alleen zegt in welk vak de monsters staan. Voor
/// een speaker maakte dat niets uit — dat pad ging nooit onder 24 bit. Voor de cd-stand van de
/// stroom wél: de FLAC-codeerder leidt de opgeslagen diepte af uit het monsterformaat, dus met
/// `s32` schrijf je een 24-bits stroom waar `-bits_per_raw_sample 16` niets aan verandert. Je
/// stuurt dan ruwweg anderhalf keer te veel bytes onder het etiket "16 bit".
///
/// **Dither, en alleen bij het zakken naar 16 bit.** 24 naar 16 zonder dither is afkappen, en dat
/// hoor je in stille passages als korrel. `triangular_hp` is de gebruikelijke keuze en kost niets.
/// Boven 16 bit heeft het geen zin en blijft het weg.
///
/// **soxr alleen als deze ffmpeg hem heeft ([soxr]).** Veel ffmpeg-bouwsels komen zonder soxr, en er
/// dan blind om vragen laat de hele filterketen mislukken: "Requested resampling engine is
/// unavailable", niets geschreven, en een lege stroom bij de speaker. Dus vraagt [Transcoder] het één
/// keer na. Heeft hij hem, dan is het de moeite: gemeten op 06-10-2026 op Sabers pc, een 24/192 van
/// 325 s naar 16/44.1 — swr met `filter_size=256` 2,5 s, soxr op precisie 28 0,9 s. Het verschil
/// tussen de twee uitkomsten: −82 dB RMS tegen een muziekniveau van −22,6 dB, op de hoogte van de
/// dither. Zonder soxr blijft het het swr-filter van hiervoor.
///
/// **`-f flac` is niet optioneel.** ffmpeg kiest de doos op de EXTENSIE van het uitvoerbestand, en
/// die is hier `.tmp` — een naam die hij niet kent. Zonder deze regel stopt hij met "Unable to
/// choose an output format" en schrijft hij niets. Gemeten op deze pc: exitcode 127 zonder, 0 met.
List<String> omzetArgumenten({
  required String bronPad,
  required String doelPad,
  required int maxSampleRate,
  required int maxBits,
  required Omzetrecept recept,
  bool soxr = false,
}) {
  final naarZestien = maxBits <= 16;
  // Speaker & Room DSP eerst, in 64-bit (de keten begint met aformat=dbl); dan pas herbemonsteren en de diepte. Bij
  // 16 bit komt de dither dus NA de EQ, waar hij hoort.
  final keten = StringBuffer(recept.eq == null ? '' : '${recept.eq},');
  keten.write(soxr
      ? 'aresample=$maxSampleRate:resampler=soxr:precision=28'
      : 'aresample=$maxSampleRate:filter_size=256');
  if (naarZestien) keten.write(':out_sample_fmt=s16:dither_method=triangular_hp');
  return [
    '-hide_banner', '-loglevel', 'error',
    '-y',
    '-i', bronPad,
    if (recept.zonderHoes) '-vn' else ...['-c:v', 'copy'],
    '-af', keten.toString(),
    '-sample_fmt', naarZestien ? 's16' : 's32',
    // De bitdiepte UITSPREKEN in plaats van ffmpeg hem laten kiezen.
    '-bits_per_raw_sample', '$maxBits',
    '-c:a', 'flac',
    '-compression_level', '${recept.compressie}',
    '-f', 'flac',
    doelPad,
  ];
}

/// Frequentie en diepte uit wat `ffmpeg -i` over de eerste geluidsstroom zegt, of null.
///
/// Drie vormen, alle drie gezien op deze pc op 06-10-2026:
///
///     Audio: ape (APE  / 0x20455041), 192000 Hz, stereo, s32p (24 bit)
///     Audio: wavpack, 176400 Hz, stereo, fltp
///     Audio: pcm_s16be, 48000 Hz, stereo, s16, 1536 kb/s
///
/// Staat "(N bit)" erbij, dan is dat de echte diepte; een s32 zonder is ook écht 32. Zwevende komma
/// telt als 32, net als in `wavpack_kop.dart`.
({int rate, int bits})? maatUitFfmpeg(String uitvoer) {
  final regel = RegExp(r'Stream #\d+:\d+.*?: Audio: ([^\n]*)').firstMatch(uitvoer)?.group(1);
  if (regel == null) return null;
  final rate = int.tryParse(RegExp(r'(\d+) Hz').firstMatch(regel)?.group(1) ?? '') ?? 0;
  var bits = int.tryParse(RegExp(r'\((\d+) bit\)').firstMatch(regel)?.group(1) ?? '') ?? 0;
  if (bits <= 0) {
    final vorm = RegExp(r', (u8|s16|s32|s64|flt|dbl)p?\b').firstMatch(regel)?.group(1);
    bits = switch (vorm) {
      'u8' => 8,
      's16' => 16,
      's32' || 'flt' => 32,
      's64' || 'dbl' => 64,
      _ => 0,
    };
  }
  if (rate <= 0 && bits <= 0) return null;
  return (rate: rate, bits: bits);
}

class Transcoder {
  Transcoder({String? ffmpegPath}) : _explicitPath = ffmpegPath;

  final String? _explicitPath;
  String? _resolved;
  bool _looked = false;

  /// Where ffmpeg is, or null when it isn't installed.
  String? get path {
    if (_looked) return _resolved;
    _looked = true;
    _resolved = _explicitPath ?? _find();
    return _resolved;
  }

  bool get available => path != null;

  bool? _soxr;

  /// Heeft deze ffmpeg soxr? Eén keer nagevraagd met een omzetting van 0,05 s stilte; zie
  /// [omzetArgumenten] voor waarom niet blind.
  bool get soxr {
    final bekend = _soxr;
    if (bekend != null) return bekend;
    final ffmpeg = path;
    if (ffmpeg == null) return _soxr = false;
    try {
      final r = Process.runSync(ffmpeg, const [
        '-hide_banner', '-loglevel', 'error',
        '-f', 'lavfi', '-i', 'anullsrc=r=96000', '-t', '0.05',
        '-af', 'aresample=44100:resampler=soxr',
        '-f', 'null', '-',
      ]);
      return _soxr = r.exitCode == 0;
    } catch (_) {
      return _soxr = false;
    }
  }

  static String? _find() {
    final candidates = Platform.isWindows
        ? const [
            r'ffmpeg.exe',
            r'C:\Program Files\ffmpeg\bin\ffmpeg.exe',
            r'C:\ffmpeg\bin\ffmpeg.exe',
          ]
        : const ['/opt/homebrew/bin/ffmpeg', '/usr/local/bin/ffmpeg', '/usr/bin/ffmpeg', 'ffmpeg'];
    for (final candidate in candidates) {
      try {
        final echt = uitvoerbaarPad(candidate);
        if (echt == null) continue;
        final result = Process.runSync(echt, ['-version']);
        if (result.exitCode == 0) return echt;
      } catch (_) {/* not there — try the next */}
    }
    return null;
  }

  /// Convert [file] to a FILE at [maxSampleRate], and hand back where it landed.
  ///
  /// A file, not a pipe, and that is the whole point. Measured against the Sonos Amp in the living
  /// room on 2026-08-08: piped through `resample` the speaker accepts the URL, reports PLAYING, and
  /// its reported track length keeps creeping up (0:21, 0:26, ...) while the position never leaves
  /// 0:00:00. It never renders a note. The same speaker plays an ordinary 44.1 kHz file from the
  /// same server perfectly, position advancing 0:04, 0:09, 0:14 — so it is not the network, the
  /// token, the address or the metadata.
  ///
  /// The difference is the shape of the response. A pipe has no Content-Length, so the server sends
  /// it chunked, and FLAC coming out of a pipe carries an unknown sample count in its header. Sonos
  /// reads that as an endless radio stream. Written to disk first, the file has a length, a real
  /// header, and Range support — and it plays.
  ///
  /// The cost is honest: the first play of a hi-res track waits for the conversion, which at
  /// compression level 0 is a second or two. The second play is instant, because the result is
  /// kept. Cheaper than a track that never plays.
  Future<File?> resampleToFile(File file,
      {required int maxSampleRate,
      required Directory cacheDir,
      int maxBits = 24,
      Omzetrecept recept = receptCast}) {
    final naam = '${_sleutel(file, maxSampleRate, maxBits, recept)}.flac';
    final uit = File('${cacheDir.path}${Platform.pathSeparator}$naam');
    // Al omgezet, en geen restant van een half afgebroken poging.
    if (uit.existsSync() && uit.lengthSync() > 1024) return Future.value(uit);
    // **Eén omzetting tegelijk per uitkomst.**
    //
    // Zodra er twee vragers voor hetzelfde bestand zijn — en die komen er: mpv doet een verkennend
    // verzoek vóór het echte, en de speler zet het volgende nummer vast klaar — startten hier twee
    // ffmpegs die naar dezelfde tijdelijke naam schrijven en allebei hernoemen. De uitkomst is
    // beschadigd geluid dat zich nooit laat herhalen. Wie als tweede komt, wacht op de eerste.
    final lopend = _bezig[uit.path];
    if (lopend != null) return lopend;
    // Een BLOKlichaam, en dat is geen stijlkwestie. Met een pijl — `() => _bezig.remove(uit.path)` —
    // geeft de opruimer terug wát `remove()` teruggeeft, en op een `Map<String, Future<…>>` is dat
    // de verwijderde Future zélf. `whenComplete` wacht op een Future die zijn opruimer teruggeeft,
    // en die Future is hier `werk`: werk wachtte op werk. Voor altijd, terwijl ffmpeg gewoon rc=0
    // gaf in ~55 ms en het omgezette bestand netjes in de cache stond — alleen de vrager hoorde
    // nooit iets. Dezelfde fout stond al opgeschreven in `discogs.dart` en `enrichment.dart`; de
    // pijl is nu eenmaal wat je vanzelf schrijft en hij leest als goed. Dit was de derde keer.
    final werk = _zetOm(file, uit, maxSampleRate, maxBits, recept, cacheDir).whenComplete(() {
      _bezig.remove(uit.path);
    });
    _bezig[uit.path] = werk;
    return werk;
  }

  /// Of [resampleToFile] met deze keuzes géén nieuw werk zou doen: al omgezet, of al bezig. Voor het
  /// quotum van buiten (`quota.dart`), dat alleen nieuw werk telt.
  bool alOmgezet(File file,
      {required int maxSampleRate,
      required Directory cacheDir,
      int maxBits = 24,
      Omzetrecept recept = receptCast}) {
    final uit = File('${cacheDir.path}${Platform.pathSeparator}${_sleutel(file, maxSampleRate, maxBits, recept)}.flac');
    if (_bezig.containsKey(uit.path)) return true;
    try {
      return uit.existsSync() && uit.lengthSync() > 1024;
    } catch (_) {
      return false;
    }
  }

  /// Wat er loopt, op uitvoerpad. Zie [resampleToFile].
  final Map<String, Future<File?>> _bezig = {};

  /// Oplopend, zodat twee omzettingen nooit dezelfde tijdelijke naam kiezen.
  static int _teller = 0;

  /// Hoeveel omzettingen er nu lopen, over ALLE Transcoders (de server en de castmanager hebben elk
  /// een eigen). De luidheidsveger wacht zolang dit niet nul is: de eerste byte voor de telefoon gaat
  /// voor een meting die ook over een minuut kan.
  static int _actief = 0;
  static bool get bezig => _actief > 0;

  Future<File?> _zetOm(File file, File uit, int maxSampleRate, int maxBits, Omzetrecept recept,
      Directory cacheDir) async {
    final ffmpeg = path;
    if (ffmpeg == null) return null;
    _actief++;
    try {
      return await _zetOmMet(ffmpeg, file, uit, maxSampleRate, maxBits, recept, cacheDir);
    } finally {
      _actief--;
    }
  }

  Future<File?> _zetOmMet(String ffmpeg, File file, File uit, int maxSampleRate, int maxBits,
      Omzetrecept recept, Directory cacheDir) async {
    try {
      if (!cacheDir.existsSync()) cacheDir.createSync(recursive: true);
      final tijdelijk = File('${uit.path}.${pid}_${_teller++}.tmp');
      final result = await Process.run(
          ffmpeg,
          omzetArgumenten(
            bronPad: file.path,
            doelPad: tijdelijk.path,
            maxSampleRate: maxSampleRate,
            maxBits: maxBits,
            recept: recept,
            soxr: soxr,
          ));
      if (result.exitCode != 0 || !tijdelijk.existsSync()) {
        debugPrint('ffmpeg kon niet omzetten: ${result.stderr}');
        if (tijdelijk.existsSync()) tijdelijk.deleteSync();
        return null;
      }
      // Hernoemen als laatste, zodat een half geschreven bestand nooit voor een af bestand doorgaat.
      tijdelijk.renameSync(uit.path);
      _snoei(cacheDir, recept.bewaar);
      return uit;
    } catch (e) {
      debugPrint('omzetten mislukt: $e');
      return null;
    }
  }

  /// Zelfde bron, zelfde plafond en zelfde recept geeft hetzelfde bestand — dus opzoeken in plaats
  /// van opnieuw maken.
  ///
  /// **Het recept hoort erin.** Er zijn nu twee sets vlaggen (zie [Omzetrecept]), en zonder de naam
  /// in de sleutel zou een omzetting die voor de speaker gemaakt is doorgaan voor eentje voor de
  /// telefoon. Ook een toekomstige wijziging aan de vlaggen valt er dan buiten: je blijft dan tot in
  /// lengte van dagen bestanden serveren die met de oude vlaggen gemaakt zijn.
  ///
  /// **En de wijzigingstijd, niet alleen de grootte.** FLAC houdt met opzet een PADDING-blok vrij
  /// zodat het hertaggen van een bestand de bytelengte gelijk kan laten. Op grootte alleen zou een
  /// hernoemd album dus de oude omzetting terugkrijgen, met de oude labels erin.
  String _sleutel(File file, int rate, int bits, Omzetrecept recept) {
    final st = file.statSync();
    // De herbemonsteraar hoort bij de vlaggen, dus bij de sleutel: zie [Omzetrecept.naam].
    return '${recept.naam}${soxr ? 'x' : ''}_${file.path.hashCode.toUnsigned(32).toRadixString(16)}'
        '_${st.size}_${st.modified.millisecondsSinceEpoch}_${rate}_$bits';
  }

  /// Wat er werkelijk in [bron] zit, volgens ffmpeg zelf — of null als ffmpeg er niet is of het
  /// niet zegt.
  ///
  /// **Waarom.** De catalogus weet het niet altijd. Op 06-10-2026 stonden er een APE (24/192) en een
  /// WavPack (32 bit, 176,4 kHz) in zonder frequentie, en twee AIFF's zonder diepte. Een telefoon
  /// op mobiele data vraagt dan om het plafond (zie `metStand`), en dan beslist de pc hier op wat er
  /// ÉCHT in het bestand zit in plaats van op een nul. Eén keer per bestand: het antwoord blijft
  /// bewaard zolang grootte en wijzigingstijd gelijk blijven.
  Future<({int rate, int bits})?> meet(File bron) async {
    final ffmpeg = path;
    if (ffmpeg == null) return null;
    try {
      final st = bron.statSync();
      final sleutel = '${bron.path}|${st.size}|${st.modified.millisecondsSinceEpoch}';
      if (_gemeten.containsKey(sleutel)) return _gemeten[sleutel];
      // Zonder uitvoerbestand stopt ffmpeg met rc=1 nadat hij de invoer beschreven heeft — precies
      // wat hier nodig is, en sneller dan het bestand ook maar te decoderen.
      final r = await Process.run(ffmpeg, ['-hide_banner', '-i', bron.path]);
      final maat = maatUitFfmpeg('${r.stderr}');
      _gemeten[sleutel] = maat;
      return maat;
    } catch (_) {
      return null;
    }
  }

  final Map<String, ({int rate, int bits})?> _gemeten = {};

  /// De nieuwste [bewaar] omzettingen houden en de rest weggooien.
  ///
  /// Een omgezet 24/48-nummer is tientallen megabytes en dit zijn kopieën; zonder grens vult een
  /// lange luisteravond stilletjes de schijf waar de muziek op staat. Hoeveel er blijven staan hangt
  /// af van waarvoor ze gemaakt zijn — zie [Omzetrecept.bewaar].
  static void _snoei(Directory dir, int bewaar) {
    try {
      final bestanden = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.flac')).toList();
      if (bestanden.length <= bewaar) return;
      bestanden.sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      for (final f in bestanden.skip(bewaar)) {
        try {
          f.deleteSync();
        } catch (_) {/* in gebruik; volgende keer weer */}
      }
    } catch (_) {/* opruimen mag nooit het afspelen breken */}
  }
}
