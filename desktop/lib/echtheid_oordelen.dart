/// Wat er van elk bestand gemeten is, synchroon op te vragen.
///
/// Nodig omdat [firstIsBetter] synchroon is en er geen ffmpeg mag starten terwijl er een download
/// geplaatst wordt. Dezelfde vorm als `vaste_keuze.dart`: één kaart op moduleniveau, inlezen bij het
/// opstarten, wegschrijven via een tijdelijk bestand, en paden hoofdletterongevoelig vergelijken op
/// Windows en macOS — want daar is `Foo.flac` hetzelfde bestand als `foo.flac`, en dat verschil kostte
/// vandaag bijna een vastgezette persing.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'echtheid.dart';
import 'flac_tags.dart' show readFlacRawFields;
import 'paths.dart';
import 'vinyl.dart' show youtubeDownloadUitTags;

String _sleutel(String pad) => (Platform.isWindows || Platform.isMacOS)
    ? pad.replaceAll('/', Platform.pathSeparator).replaceAll('\\', Platform.pathSeparator).toLowerCase()
    : pad;

final Map<String, Echtheidsoordeel> _oordelen = {};
bool _geladen = false;

File get _bestand => File('$appDir${Platform.pathSeparator}echtheid_oordelen.json');

/// Waar het inlezen of bewaren op stukliep. Nooit stil falen.
String? laatsteFout;

Future<void> laadEchtheid() async {
  _geladen = true;
  try {
    final f = _bestand;
    if (!await f.exists()) return;
    final raw = jsonDecode(await f.readAsString());
    if (raw is! Map) return;
    _oordelen.clear();
    for (final e in raw.entries) {
      final v = e.value;
      if (v is! Map) continue;
      final o = Echtheidsoordeel.fromJson(Map<String, dynamic>.from(v));
      if (o != null) _oordelen[_sleutel(e.key.toString())] = o;
    }
  } catch (e) {
    laatsteFout = 'echtheid_oordelen.json onleesbaar: $e';
  }
}

Future<void> _bewaar() async {
  try {
    final f = _bestand;
    await f.parent.create(recursive: true);
    final inhoud = jsonEncode({for (final e in _oordelen.entries) e.key: e.value.toJson()});
    final tmp = File('${f.path}.tmp');
    try {
      await tmp.writeAsString(inhoud);
      await tmp.rename(f.path);
    } catch (_) {
      // Tweede kans langs de weg die het aantoonbaar wél doet. Zie de guard in soulseek.dart: op deze
      // pc is tmp+rename niet altijd betrouwbaar, en een stil verloren meting is erger dan een bestand
      // dat ooit half geschreven wordt.
      await f.writeAsString(inhoud, flush: true);
    }
  } catch (e) {
    laatsteFout = 'echtheid_oordelen.json niet te bewaren: $e';
  }
}

/// Wat er van dit bestand gemeten is, of null als het nooit gemeten is.
Echtheidsoordeel? gemeten(String pad) => _oordelen[_sleutel(pad)];

/// De bitdiepte die je van dit bestand te zien krijgt ([toonBits]): die uit de kop, of de gemeten als de rest opvulling
/// is — "24/384" in plaats van "32/384". Alleen voor wat je leest; spelen en omzetten gaan op de kop.
int toonBitsVoor(String pad, int kopBits) => toonBits(gemeten(pad), kopBits);

/// Alleen wat BEWEZEN is. Een ongemeten of onbeoordeelbaar bestand is nadrukkelijk niet nep — anders
/// zou het draaien van een veegbeurt de halve bibliotheek herordenen.
bool bewezenNep(String pad) => _oordelen[_sleutel(pad)]?.isNep ?? false;

/// De sleutels van alles wat BEWEZEN nep is, om mee te geven aan een isolate.
///
/// Zelfde reden als bij `vasteKeuzeSleutels()`: een isolate begint met lege globale staat, dus daar
/// zou [bewezenNep] overal `false` zeggen en verdwijnt de regel "wat gemeten is als nep verliest"
/// zonder een kik. Alleen de bewezen gevallen, want een ongemeten bestand is nadrukkelijk niet nep.
Set<String> nepSleutels() => {
      for (final e in _oordelen.entries)
        if (e.value.isNep) e.key,
    };

/// Alle oordelen, om mee te geven aan een isolate — zie `Voorkennis` in organize.dart. Een kopie:
/// de isolate hoort niets terug te schrijven.
Map<String, Echtheidsoordeel> alleOordelen() => Map.of(_oordelen);

/// Dezelfde normalisatie als [bewezenNep] gebruikt, voor wie de verzameling zelf raadpleegt.
String echtheidSleutelVoor(String pad) => _sleutel(pad);

int get aantalGemeten => _oordelen.length;
bool get isGeladen => _geladen;

Future<void> onthoudOordeel(String pad, Echtheidsoordeel o) async {
  _oordelen[_sleutel(pad)] = metYoutubeBewijs(pad, o);
  await _bewaar();
}

/// Is de FLAC op [pad] van YouTube gedownload ([youtubeDownloadUitTags])? Een ander formaat, of een bestand dat er niet
/// (meer) is: nee.
bool isYoutubeDownload(String pad) {
  if (!pad.toLowerCase().endsWith('.flac')) return false;
  return youtubeDownloadUitTags(readFlacRawFields(File(pad)));
}

/// [o], maar afgekapt met het YouTube-bewijs ([youtubeBewijs]) als het bestand op [pad] van YouTube komt
/// ([isYoutubeDownload]). Wat al afgekapt is, blijft zoals het is.
///
/// Hier, in [onthoudOordeel], en niet bij elke meter apart: de veger, de binnenkomst en de keuring bewaren hun meting
/// allemaal langs deze weg. Een YouTube-download die vóór de keuring gemeten wordt, verliest zo van elke verliesvrije
/// kopie die er al ligt (Saber, 03-12-2026: *"bij binnenkomst geweigerd als er al een verliesvrije kopie is"*).
Echtheidsoordeel metYoutubeBewijs(String pad, Echtheidsoordeel o) {
  if (o.band == Bandbreedte.afgekapt || !isYoutubeDownload(pad)) return o;
  return o.bewezenDoor(youtubeBewijs);
}

/// Eén keer ([merk]: het bestand dat zegt dat het al gebeurde): wat al gemeten was vóór de YouTube-regel (03-12-2026)
/// krijgt het YouTube-bewijs ([metYoutubeBewijs]) zonder opnieuw te meten. Geeft de paden die het kregen.
///
/// Elke 25 bestanden even los, zodat de app blijft reageren — het zijn er een paar duizend. En alleen waar het oordeel
/// intussen niet veranderde: een meting die tijdens het vegen binnenkwam, ging zelf al langs [onthoudOordeel].
Future<List<String>> merkYoutubeDownloads(String merk) async {
  final m = File(merk);
  if (m.existsSync()) return const [];
  final gemerkt = <String>[];
  var gelezen = 0;
  for (final e in _oordelen.entries.toList()) {
    if (e.value.band == Bandbreedte.afgekapt || !e.key.toLowerCase().endsWith('.flac')) continue;
    if (++gelezen % 25 == 0) await Future<void>.delayed(Duration.zero);
    final nu = metYoutubeBewijs(e.key, e.value);
    if (identical(nu, e.value) || !identical(_oordelen[e.key], e.value)) continue;
    _oordelen[e.key] = nu;
    gemerkt.add(e.key);
  }
  if (gemerkt.isNotEmpty) await _bewaar();
  try {
    await m.writeAsString('${DateTime.now().toIso8601String()} ${gemerkt.length}');
  } catch (_) {/* dan de volgende start nog eens: het merken verandert niets aan wat al gemerkt is */}
  return gemerkt;
}

/// Een oordeel dat van de PC komt, alleen voor deze sessie.
///
/// Op een iPad of een gsm staan de bestanden niet; daar heet een nummer
/// `http://100.97.101.113:47820/stream/<id>.flac` in plaats van `D:\...\track.flac`. De meting is op
/// het pad gesleuteld, dus zonder dit vindt zo'n toestel nooit iets — en dan toont de Kwaliteit-lijst
/// daar "0 nummers" terwijl er achtentwintig staan. Erger dan leeg: het liegt.
///
/// Nadrukkelijk NIET bewaren. De pc is de eigenaar van deze getallen en meet opnieuw zodra er iets
/// verandert; een kopie op de schijf van een client zou stilletjes verouderen en dan zou een tablet
/// een nummer blijven beschuldigen dat de pc allang vervangen heeft.
void onthoudOordeelVanPc(String pad, Echtheidsoordeel o) => _oordelen[_sleutel(pad)] = o;

/// Het bestand is verplaatst; de meting hoort mee te verhuizen. Uit dezelfde `_move` als
/// [herNoemVasteKeuze], en om dezelfde reden: zonder dit geldt een meting precies één keer.
void herNoemOordeel(String van, String naar) {
  final o = _oordelen.remove(_sleutel(van));
  if (o == null) return;
  _oordelen[_sleutel(naar)] = o;
  unawaited(_bewaar());
}

void vergeetOordeel(String pad) {
  if (_oordelen.remove(_sleutel(pad)) != null) unawaited(_bewaar());
}

/// Wat vers gemeten moet worden, buiten de cache van de meter om ([moetVersGemeten]). Alleen in het geheugen: wat in deze
/// sessie niet gemeten werd, komt bij de volgende start niet terug — dan is de cache van de meter nog altijd de oude.
final Set<String> _vers = {};

/// Moet [pad] vers gemeten worden, zonder de cache van de meter? Zo na [herkeurOndiepeMuren]: die cache onthoudt de
/// uitslag per bestand, en gaf de oude terug — op 27-10-2026 kwamen de negen "opnieuw" gemeten bestanden zo in 3 s
/// terug met precies hun oude oordeel.
bool moetVersGemeten(String pad) => _vers.contains(_sleutel(pad));

/// [pad] is vers gemeten.
void versGemeten(String pad) => _vers.remove(_sleutel(pad));

/// Eén keer opnieuw laten meten wat onder [volBijnaMuurDb] (27-10-2026) een ander oordeel kan krijgen: doorlopend, met
/// een val van minstens 20 maar minder dan 25 dB onder [zekerAfkapTot]. Zonder oordeel meet de echtheidsveger ze opnieuw.
/// [merk]: het bestand dat zegt dat het al gebeurde. Geeft het aantal.
Future<int> herkeurOndiepeMuren(String merk) async {
  final m = File(merk);
  if (m.existsSync()) return 0;
  final weg = [
    for (final e in _oordelen.entries)
      if (e.value.band == Bandbreedte.doorlopend &&
          (e.value.afkapHz ?? 1e9) < zekerAfkapTot &&
          (e.value.wandDb ?? 0) >= volBijnaMuurDb &&
          (e.value.wandDb ?? 0) < volMuurDb)
        e.key,
  ];
  for (final k in weg) {
    _oordelen.remove(k);
    _vers.add(k);
  }
  if (weg.isNotEmpty) await _bewaar();
  try {
    await m.writeAsString('${DateTime.now().toIso8601String()} ${weg.length}');
  } catch (_) {/* dan de volgende start nog eens: het zijn er weinig */}
  return weg.length;
}

/// Tests delen dit proces.
void resetEchtheidVoorTest() {
  _oordelen.clear();
  _geladen = false;
  laatsteFout = null;
}
