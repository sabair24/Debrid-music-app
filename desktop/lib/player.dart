import 'dart:async';
import 'dart:collection' show UnmodifiableListView;
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'artwork.dart' show HoesVlek, kleurEnVlekkenBuitenDeTekendraad;
import 'dsp.dart' show VolumeStand, dspAnders, eqUitUrl, luidheidVoorStand, volumeVoorStand;
import 'groeistroom.dart' show Groeistroom, Groeiend;
import 'kapot_bestand.dart' show waaromNietTeOpenen;
import 'netsoort.dart' show heropenVoorStand;
import 'lan/stroomstand.dart' show grensUitUrl;
import 'luidheid.dart' show Bijstelbron, Bijstelling, Luidheidsmeting, abVersterking, adresSleutel;
import 'lijst_hervatten.dart';
import 'models.dart';
import 'naklok.dart';
import 'paths.dart';
import 'schudvolgorde.dart';
import 'tv.dart' show isTv;
import 'vaste_keuze.dart' show sleutelVoor;
import 'versies.dart' show VersieInfo;
import 'vooruithalen.dart';
import 'warm_log.dart';
import 'haperlog.dart';

enum RepeatMode { off, all, one }

/// One item in a Radio / Smart-Shuffle queue: a local library track (plays
/// instantly) or an online recommendation resolved to a stream URL on demand.
class RadioItem {
  final String artist;
  final String title;
  final Track? local; // non-null => in the library
  String? url; // resolved online stream URL (cached after first resolve)
  bool failed;
  Future<String?>? pending; // in-flight resolve, so prefetch + open share one call

  /// Dit nummer klonk al eerder in deze radio: de radio vond niets nieuws en herhaalt wat er was (zie
  /// `radioladder.dart`, [kiesHerhaling]). Op het scherm staat er dan "opnieuw" bij — anders ziet een
  /// herhaling eruit als een fout.
  bool herhaling;
  /// Een VOORSTEL van een manuele radio (Saber, 19-11-2026: *"zonder ze te downloaden maar dat ik ze wel zie, en dan
  /// beslis ik of ik ze wil of nie"*): een plaatshouder in de rij, met ⬇ Halen en ✕ Weg. Klinkt nooit — hij staat
  /// meteen op [failed], zodat de speler eroverheen stapt en er geen bron voor zoekt.
  final bool voorstel;

  /// De hoes van een nummer dat je niet hebt (een adres van Deezer), of null — voor een voorstel in de rij.
  final String? hoes;
  RadioItem(
      {required this.artist,
      required this.title,
      this.local,
      this.herhaling = false,
      this.voorstel = false,
      this.hoes})
      : failed = voorstel;
  bool get isLocal => local != null;
}

/// The little of the player that the lockscreen needs. Named here, next to the thing that
/// implements it, so the compiler checks the two agree — and so what publishes to Control Center
/// can be exercised without libmpv, which cannot load in a test at all.
abstract interface class NowPlayingSource implements Listenable {
  Track? get current;
  bool get playing;
  Duration get position;
  Duration get duration;
  Uint8List? get currentCover;
  void playPause();

  /// Play en pause los van elkaar, want een schakelaar kent de stand van een SPEAKER niet.
  void speelAf();
  void pauzeer();

  /// Wat er klinkt, waar dan ook. Zie de gelijknamige leden in PlayerStore.
  bool get speeltErgens;
  Duration get positieErgens;
  Duration get duurErgens;
  Future<void> next();
  Future<void> prev();
  void seek(Duration d);

  /// Shuffle en herhalen, als STAND en niet als schakelaar.
  ///
  /// De app zelf heeft genoeg aan `toggleShuffle`/`cycleRepeat` — daar is één knop die rondloopt.
  /// Een hoofdunit werkt andersom: Android Auto stuurt "zet shuffle op aan" of "zet herhalen op
  /// één", en met alleen een omschakelaar wordt dat een gok over wat de huidige stand is. Zit die
  /// gok ernaast, dan zet je in de auto shuffle aan en gaat hij uit.
  bool get shuffle;
  RepeatMode get repeat;
  void zetShuffle(bool aan);
  void zetHerhaal(RepeatMode m);

  /// Even zachter, zonder de ingestelde stand te vergeten.
  ///
  /// Voor het geval dat een navigatiestem er doorheen praat: pauzeren is dan te veel, want het duurt
  /// twee seconden. Zie `bijOnderbreking` in now_playing.dart.
  void zetDemping(bool aan);
}

/// Re-resolve a queue against the library, or null when nothing anyone can see has changed.
///
/// Pulled out of [PlayerStore.refreshTracks] as a plain function so it can be tested: constructing
/// a PlayerStore loads libmpv, which does not exist in a test run, and this is the half with the
/// invariants worth pinning down.
///
/// [original] and [order] hold the SAME instances in different orders — order is original with
/// shuffle applied. Replacing values position by position therefore preserves the permutation
/// exactly, which is what keeps the playing index pointing at the playing song. Rebuilding order
/// from the resolver instead would silently unshuffle the queue.
/// De wachtrij zonder de bestanden die weggaan, met de index die naar hetzelfde nummer blijft wijzen.
///
/// Apart en zuiver, want de speler zelf is in een toets niet te maken: libmpv laadt daar niet. Dit
/// is het rekenwerk waar het mis kan gaan — de index verschuift als er iets vóór het spelende nummer
/// wegvalt, en `original` en `order` dragen dezelfde instanties in een andere volgorde (shuffle),
/// dus ze moeten allebei dezelfde nummers verliezen.
///
/// Het spelende nummer is het anker. Valt dát zelf weg — de speler is er dan al vanaf gestapt — dan
/// blijft de index op zijn plek in de lijst staan, geknepen binnen wat er over is.
({List<Track> original, List<Track> order, int index}) rijZonderPaden(
  List<Track> original,
  List<Track> order,
  int index,
  bool Function(String pad) isWeg,
) {
  final anker = (index >= 0 && index < order.length) ? order[index] : null;
  final nieuwOriginal = [for (final t in original) if (!isWeg(t.path)) t];
  final nieuwOrder = [for (final t in order) if (!isWeg(t.path)) t];
  int nieuweIndex;
  if (nieuwOrder.isEmpty || index < 0) {
    nieuweIndex = -1;
  } else {
    final i = anker == null ? -1 : nieuwOrder.indexWhere((t) => identical(t, anker));
    // Valt het spelende nummer zelf weg, dan op het eerste dat erna overblijft: daar gaat ook een speaker heen.
    final ervoor = order.take(index).where((t) => !isWeg(t.path)).length;
    nieuweIndex = i >= 0 ? i : ervoor.clamp(0, nieuwOrder.length - 1);
  }
  return (original: nieuwOriginal, order: nieuwOrder, index: nieuweIndex);
}

/// Waar de speler heen gaat als het spelende nummer weggaat: de eerste plek ná [index] die [blijft], en bij [rondAf]
/// (herhaal alles) daarna vooraan verder. Null: er is niets meer om te spelen.
///
/// Niet gewoon "volgende": wis je het album dat speelt, dan is het volgende nummer meestal van datzelfde album, en dat
/// opende een bestand dat een tel later van schijf ging (controle 06-12-2026).
int? plekNaWeghalen(int lengte, int index, bool Function(int i) blijft, {bool rondAf = false}) {
  for (var i = index + 1; i < lengte; i++) {
    if (blijft(i)) return i;
  }
  if (rondAf) {
    for (var i = 0; i < index && i < lengte; i++) {
      if (blijft(i)) return i;
    }
  }
  return null;
}

({List<Track> original, List<Track> order})? remapQueue(
  List<Track> original,
  List<Track> order,
  Track? Function(String path) resolve,
) {
  final fresh = <String, Track>{};
  var changed = false;
  for (final t in original) {
    final n = resolve(t.path);
    // Null is not an answer: the album is mid-regroup, or this is a stream with no library entry.
    // Keeping what we have beats blanking the bar — the same rule refreshCover follows.
    if (n == null) continue;
    fresh[t.path] = n;
    if (!t.sameDisplayAs(n)) changed = true;
    // Of het bestand staat ergens anders: verhuisd naar een verzameling ([LibraryStore.trackByPath]). Alleen op de pc;
    // op een toestel is het pad een stroomadres met het id erin, en dat verandert niet.
    if (t.path != n.path && !t.path.startsWith('http')) changed = true;
  }
  if (!changed) return null;
  return (
    original: [for (final t in original) fresh[t.path] ?? t],
    order: [for (final t in order) fresh[t.path] ?? t],
  );
}

/// De speaker die de wachtrij op dit moment heeft, voor zover de SPELER het moet weten.
///
/// Klein met opzet: de speler hoeft niet te weten wat daar staat te spelen, alleen dat er een
/// speaker is en hoe je hem bedient. `SpeakerTarget` voldoet hier al aan.
///
/// Dit bestaat omdat de bediening van buiten de app -- de mediatoetsen op je afstandsbediening, het
/// vergrendelscherm, een bluetoothknop, Android Auto -- via `NowPlayingSource` rechtstreeks bij
/// [PlayerStore] uitkomt en dus niet langs de castcontrole van het scherm loopt. Gemeten op de
/// Shield op 16-08-2026: één druk op de mediatoets "volgende" liet libmpv hier beginnen, waarop de
/// Sonos Amp terugviel op zijn tv-ingang en de muziek stopte -- terwijl het scherm "Speelt op Sonos
/// Amp" bleef tonen met een balk die gewoon doorliep. De knoppen op het scherm gingen wél goed, en
/// dat is precies waarom het zo lang onopgemerkt bleef.
/// Wie de bediening moet krijgen: de speaker, of niemand (en dan doet de speler het zelf).
///
/// Los van [PlayerStore] om dezelfde reden als [ordenVoor] en [hoesOpScherm]: die klasse bouwt een
/// libmpv-speler in een veld en is in geen enkele test te maken. Zie media_keys_cast_test.dart.
///
/// Het onderscheid tussen "geen speaker" en "wel een speaker, maar hij heeft de muziek niet" is de
/// hele grap: op een pc of Mac staat er altijd een [Speakerbediening] klaar, en zolang je niet cast
/// hoort de bediening gewoon lokaal te blijven.
Speakerbediening? bedienVia(Speakerbediening? speaker) =>
    speaker != null && speaker.isCasting ? speaker : null;

abstract class Speakerbediening {
  bool get isCasting;
  bool get isPlaying;
  Duration? get position;
  Duration? get duration;
  Future<void> playPause();
  Future<void> next();
  Future<void> previous();
  Future<void> seekTo(Duration to);
}

/// Welke hoes er op het scherm hoort, gegeven wat de bibliotheek op dit moment weet.
///
/// Los van [PlayerStore] om dezelfde reden als [ordenVoor]: die bouwt een libmpv-speler in een veld
/// en is daardoor in geen enkele test te maken -- terwijl dit nu juist de regel is die bepaalt of je
/// het album ziet dat klinkt. Zie player_cover_test.dart.
///
/// [zelfdeNummer] is het hele verschil, en het stond er eerst niet in.
///
/// * Dezelfde plaat, opnieuw opgezocht omdat de bibliotheek iets gecorrigeerd heeft: een leeg
///   antwoord is geen antwoord. Het album wordt op dat moment hergroepeerd en de hoes die het krijgt
///   is nog niet bekend; de balk blanco maken is dan erger dan hem laten staan.
/// * De SPEAKER schuift door naar een ander nummer: precies andersom. Wat er staat hoort dan bij een
///   album dat niet meer speelt, en dat liegt harder dan een leeg vakje. Zonder dit onderscheid bleef
///   op de Mac de hoes hangen van het album waar het casten mee begon.
Uint8List? hoesOpScherm(Uint8List? staatEr, Uint8List? gevonden, {required bool zelfdeNummer}) =>
    gevonden ?? (zelfdeNummer ? staatEr : null);

/// De speelvolgorde, met [anker] als het nummer dat blijft klinken.
///
/// Los van [PlayerStore] omdat die een libmpv-speler in een veld bouwt en dus in geen enkele test te
/// maken is -- terwijl juist deze regel gelijk moet lopen met wat een SPEAKER in handen heeft. Twee
/// eigenschappen doen ertoe, en die staan in cast_control_test.dart:
///
/// * op de teruggegeven index staat het anker, dus wie deze lijst doorgeeft hoeft niets te heropenen;
/// * er valt niets weg en er komt niets bij, dus dezelfde nummers in een andere volgorde.
///
/// Zonder de eerste zou shuffle tijdens het casten het lopende nummer opnieuw laten beginnen; zonder de
/// tweede zouden de app en de speaker uit elkaar lopen en toont het scherm een ander album dan er klinkt.
///
/// **[reedsGespeeld] is de reparatie van "hij speelt telkens hetzelfde".** Wat al geklonken heeft
/// blijft vooraan staan en wordt niet opnieuw uitgedeeld; alleen de staart wordt geschud. Zonder dit
/// bouwde één tik op het shuffle-icoontje een compleet nieuwe volgorde van ALLES met de index terug
/// op nul — alles wat je net gehoord had stond weer voor je. Android Auto loopt langs diezelfde knop,
/// dus in de auto was dat één druk.
///
/// De prefix blijft ÍN de teruggegeven lijst staan. Dat moet: `cast_control_test.dart` eist dezelfde
/// lengte en dezelfde verzameling, en de speaker meldt zijn plek terug als index in deze lijst.
///
/// **[gewicht] is de weging.** Null betekent gelijk gewicht, en dat is wat een verse installatie en
/// elke toets krijgt. Zie `schudvolgorde.dart` voor wat er anders gebeurt. **[laag] is de ronde**: wat deze ronde nog
/// niet aan de beurt was, komt eerst ([gewogenVolgorde], Saber 11-12-2026).
({List<Track> order, int index}) ordenVoor(
  List<Track> alles,
  Track? anker, {
  required bool shuffle,
  List<Track> reedsGespeeld = const <Track>[],
  double Function(Track)? gewicht,
  int Function(Track)? laag,
  Random? toeval,
}) {
  if (shuffle && alles.isNotEmpty) {
    // Eerst de prefix eruit, dan pas het anker: staat het anker toevallig ook in de prefix, dan is
    // dat de vorige beurt van een nummer dat nu opnieuw klinkt, en niet hetzelfde exemplaar.
    final prefix = zonder(reedsGespeeld, [if (anker != null) anker]);
    final rest = zonder(alles, [...prefix, if (anker != null) anker]);
    final geschud = gewicht == null && laag == null
        ? (List.of(rest)..shuffle(toeval))
        : gewogenVolgorde(rest, gewicht: gewicht ?? (_) => 1, toeval: toeval ?? Random(), laag: laag);
    // De kop is wat vaststaat: het verleden, en daarachter wat er nu klinkt.
    final kop = [...prefix, if (anker != null) anker];
    // Spreiden over de HELE lijst maar alleen vanaf de staart, zodat het eerste nieuwe nummer ook
    // niet botst met wat er net klonk — en zodat er in de kop niets meer beweegt.
    final volledig = uitElkaar([...kop, ...geschud], vanaf: kop.length);
    return (
      order: volledig,
      // Het anker staat achteraan de kop; is er geen anker, dan begint het bij het eerste nieuwe.
      index: anker == null ? kop.length : kop.length - 1,
    );
  }
  final order = List.of(alles);
  return (
    order: order,
    index: anker == null ? 0 : order.indexWhere((t) => t.path == anker.path).clamp(0, order.length - 1),
  );
}

/// Wat er in [order] vóór [index] staat én deze sessie echt opende ([geopend]) — het verleden voor [ordenVoor].
///
/// Niet gewoon `order.sublist(0, index)`: in een album of een lijst staat vóór het spelende nummer ook wat je oversloeg
/// door verderop te tikken. Dat werd bij een druk op shuffle "al gespeeld" en kwam nooit meer (controle 06-12-2026).
List<Track> reedsGespeeldIn(List<Track> order, int index, bool Function(String pad) geopend) =>
    [for (final t in order.take(index)) if (geopend(t.path)) t];

/// "Shuffle alles" voor een rij ids van de pc — een speaker in een zone (server.dart `schudIds`): dezelfde trekking als
/// [PlayerStore.shuffleAll], met [gewicht] (`PlayerStore.schudGewicht`). Ids die [nummer] niet kent, gaan door elkaar
/// achteraan: weggooien zou de rij korter maken dan wat er gevraagd was.
List<String> schudIdsGewogen(List<String> ids,
    {required Track? Function(String id) nummer, double Function(Track)? gewicht, int Function(Track)? laag, Random? toeval}) {
  final idVan = Map<Track, String>.identity();
  final los = <String>[];
  for (final id in ids) {
    final t = nummer(id);
    if (t == null || idVan.containsKey(t)) {
      los.add(id);
    } else {
      idVan[t] = id;
    }
  }
  final volgorde = ordenVoor(idVan.keys.toList(), null, shuffle: true, gewicht: gewicht, laag: laag, toeval: toeval).order;
  return [for (final t in volgorde) idVan[t]!, ...(los..shuffle(toeval))];
}

/// Staat het wachtrijpaneel open?
///
/// Een eigen notifier omdat de knop en het paneel ver uit elkaar liggen: de knop zit in de
/// spelerbalk onderaan, het paneel hangt naast de inhoud daarboven. Ze delen geen ouder waar een
/// `setState` bij allebei aankomt, en de hele boom laten hertekenen voor één schakelaar zou elke
/// albumhoes op het scherm opnieuw laten bouwen.
class WachtrijPaneel extends ChangeNotifier {
  bool _open = false;
  bool get open => _open;

  void wissel() {
    _open = !_open;
    notifyListeners();
  }

  void sluit() {
    if (!_open) return;
    _open = false;
    notifyListeners();
  }
}

/// Staat het zonepaneel open, naast de pagina's (en in Nu speelt naast elkaar)?
///
/// Saber, 23-10-2026: "Groot scherm (pc 24", iPad liggend, Mac): een paneel aan de zijkant dat open kan
/// blijven. Op de gsm blijft het een blad van onderen." Eén paneel tegelijk aan die kant: gaan de zones
/// open, dan gaat de wachtrij ([WachtrijPaneel]) dicht, en omgekeerd.
class ZonePaneel extends ChangeNotifier {
  bool _open = false;
  bool get open => _open;

  void wissel() {
    _open = !_open;
    notifyListeners();
  }

  void sluit() {
    if (!_open) return;
    _open = false;
    notifyListeners();
  }
}

/// De hele wachtrij in één waarde: de aangeleverde volgorde, de speelvolgorde, en waar we zijn.
typedef Wachtrij = ({List<Track> origineel, List<Track> volgorde, int index});

/// [nieuw] erbij — achter het lopende nummer, of achteraan.
///
/// Los van [PlayerStore] om dezelfde reden als [ordenVoor]: die klasse bouwt een libmpv-speler in
/// een veld en is in geen enkele test te maken, terwijl juist dit rekenwerk moet kloppen.
///
/// Beide lijsten, altijd. [_rebuildOrder] bouwt de speelvolgorde opnieuw uit het origineel zodra
/// iemand shuffle aantikt — wat alleen in de speelvolgorde staat is dan weg, zonder foutmelding.
///
/// In het origineel achter hetzelfde NUMMER en niet achter dezelfde index: bij shuffle staan de twee
/// lijsten in een andere volgorde, en dan wijst een index in de verkeerde lijst.
Wachtrij voegInWachtrij(Wachtrij w, List<Track> nieuw, {required bool hierna}) {
  if (nieuw.isEmpty) return w;
  final volgorde = List.of(w.volgorde), origineel = List.of(w.origineel);
  if (hierna) {
    final huidig = w.index >= 0 && w.index < volgorde.length ? volgorde[w.index] : null;
    volgorde.insertAll((w.index + 1).clamp(0, volgorde.length), nieuw);
    final na = huidig == null ? -1 : origineel.indexWhere((t) => t.path == huidig.path);
    origineel.insertAll((na + 1).clamp(0, origineel.length), nieuw);
  } else {
    volgorde.addAll(nieuw);
    origineel.addAll(nieuw);
  }
  return (origineel: origineel, volgorde: volgorde, index: w.index);
}

/// [nieuw] erbij zoals [voegInWachtrij], maar wat er al KOMT (na het spelende nummer) verhuist in plaats van
/// er twee keer te staan (Saber, 21-10-2026: "Verplaatsen"). Wat al klonk ("Eerder gespeeld") blijft staan,
/// en het spelende nummer ook: dat is geschiedenis, geen dubbel.
/// Samen spelen: de wachtrij van de leider overnemen rond het nummer dat hier nu klinkt
/// ([PlayerStore.zetRijRondHuidig]). Null als op [index] niet [huidig] staat: dan klinkt hier iets anders en
/// moet de volger dat nummer openen. De rij komt in speelvolgorde binnen (geschud of niet), dus origineel en
/// volgorde zijn dezelfde lijst.
Wachtrij? rijRondHuidig(Track? huidig, List<Track> rij, int index) {
  if (huidig == null || index < 0 || index >= rij.length || rij[index].path != huidig.path) return null;
  return (origineel: List.of(rij), volgorde: List.of(rij), index: index);
}

Wachtrij voegInWachtrijVerplaatsend(Wachtrij w, List<Track> nieuw, {required bool hierna}) {
  if (nieuw.isEmpty) return w;
  final paden = {for (final t in nieuw) t.path};
  var v = w;
  for (var i = v.volgorde.length - 1; i > v.index; i--) {
    if (paden.contains(v.volgorde[i].path)) v = haalUitWachtrijLijst(v, i);
  }
  return voegInWachtrij(v, nieuw, hierna: hierna);
}

/// Het nummer op [plek] eruit. Raakt geen bestand aan.
///
/// Het lopende nummer kan er niet uit: dat is geen "deze hoef ik straks niet" maar "stop" of
/// "volgende", en die knoppen bestaan al. Het hier stilzwijgend als iets anders uitvoeren maakt van
/// één druk een onvoorspelbare handeling.
Wachtrij haalUitWachtrijLijst(Wachtrij w, int plek) {
  if (plek < 0 || plek >= w.volgorde.length || plek == w.index) return w;
  final volgorde = List.of(w.volgorde), origineel = List.of(w.origineel);
  final weg = volgorde.removeAt(plek);
  // Op instantie, met het pad als terugval: staat hetzelfde nummer twee keer in de wachtrij — en dat
  // mag — dan moet precies díé eruit en niet de eerste die erop lijkt.
  var oi = origineel.indexWhere((t) => identical(t, weg));
  if (oi < 0) oi = origineel.indexWhere((t) => t.path == weg.path);
  if (oi >= 0) origineel.removeAt(oi);
  return (
    origineel: origineel,
    volgorde: volgorde,
    index: plek < w.index ? w.index - 1 : w.index,
  );
}

/// Wat in [paden] staat en hier nog moet komen, achteraan zetten — in dezelfde onderlinge volgorde. Wat al klonk en het
/// spelende nummer blijven staan. Dezelfde lijst terug als er niets te verschuiven viel.
///
/// Voor de shuffles die met elkaar rekening houden (Saber, 31-10-2026): opent een nummer op een ander toestel, dan
/// schuift het hier naar achteren in plaats van straks nog eens te klinken. Alleen de speelvolgorde: het origineel is
/// bij shuffle de albumvolgorde, en daar hoort het niet anders te staan.
Wachtrij naarAchterenLijst(Wachtrij w, Set<String> paden) {
  if (paden.isEmpty || w.index + 1 >= w.volgorde.length) return w;
  final blijft = <Track>[], achteraan = <Track>[];
  for (var i = w.index + 1; i < w.volgorde.length; i++) {
    final t = w.volgorde[i];
    (paden.contains(t.path) ? achteraan : blijft).add(t);
  }
  if (achteraan.isEmpty || blijft.isEmpty) return w;
  final volgorde = [...w.volgorde.take(w.index + 1), ...blijft, ...achteraan];
  // Stond het al achteraan, dan is er niets veranderd — en dan ook niets te melden aan een speaker.
  var zelfde = true;
  for (var i = w.index + 1; i < volgorde.length && zelfde; i++) {
    zelfde = identical(volgorde[i], w.volgorde[i]);
  }
  if (zelfde) return w;
  return (origineel: w.origineel, volgorde: volgorde, index: w.index);
}

/// Moet het KLAARSTAANDE nummer van een shuffle (gepauzeerd, nog niet begonnen: [plek] onder een seconde) naar achteren?
/// Ja als het binnen [kSchudWeg] ergens opende ([geopendOp], ms) — na de laatste keer dat het hier opende ([hierOp]),
/// of na een herstart ([hierOp] null) gewoon binnen die drie dagen.
///
/// **Waarom (Saber, 03-11-2026: "Ook het klaarstaande nummer").** De Shield nam om 18:09 de shuffle van de gsm over en
/// sloeg daar Rehab over; om 19:23 ging de gsm na een herstart verder met... Rehab. [naarAchterenLijst] laat het spelende
/// nummer met opzet staan.
bool klaarstaandWeg({required int? geopendOp, required int? hierOp, required Duration plek, required int nuMs}) {
  if (geopendOp == null || plek >= const Duration(seconds: 1)) return false;
  if (nuMs - geopendOp > kSchudWeg.inMilliseconds) return false;
  return hierOp == null || geopendOp > hierOp + 2000;
}

/// Wat in een lopende shuffle nog moet komen ([Wachtrij.index] + 1 en verder) en binnen [kSchudWeg] ergens opende
/// ([geopendOp], ms): de paden voor [naarAchterenLijst].
///
/// **Waarom (Saber, 06-11-2026: "ja doe maar").** Live schuift een shuffle naar achteren wat een ander toestel opent (de
/// zonelijn), maar een app die dicht was, hoorde dat niet. Op 05-11 sloeg je tussen 17:45 en 17:51 op de pc Kalemba,
/// P!nk en Enrique Iglesias over; de gsm ging om 17:55 en de ochtend erna verder met zijn bewaarde volgorde, en ze kwamen
/// terug — 8 van de 15 herhalingen sinds 3.9.709 (schud.log). Na een herstart en bij elke `geopend` van de pc haalt
/// [PlayerStore.haalGeopendIn] dat in.
Set<String> recentGeopendInRij(Wachtrij w, int? Function(Track t) geopendOp, {required int nuMs}) {
  final uit = <String>{};
  for (var i = w.index + 1; i < w.volgorde.length; i++) {
    final t = w.volgorde[i];
    final op = geopendOp(t);
    if (op != null && op > 0 && nuMs - op < kSchudWeg.inMilliseconds) uit.add(t.path);
  }
  return uit;
}

/// Het klaarstaande nummer ([Wachtrij.index]) achteraan in de speelvolgorde; het volgende staat dan klaar. Dezelfde
/// lijst terug als er niets na komt.
Wachtrij klaarstaandNaarAchteren(Wachtrij w) {
  if (w.index < 0 || w.index + 1 >= w.volgorde.length) return w;
  return (
    origineel: w.origineel,
    volgorde: [...w.volgorde.take(w.index), ...w.volgorde.skip(w.index + 1), w.volgorde[w.index]],
    index: w.index,
  );
}

/// Van [van] naar [naar] slepen.
///
/// Bij shuffle UIT lopen beide lijsten gelijk en verhuist het in allebei. Bij shuffle AAN is het
/// origineel de albumvolgorde en de speelvolgorde die van jou — dan verhuist alleen die laatste, en
/// gaat het handwerk verloren zodra je shuffle uit en weer aan tikt. Dat is inherent aan een
/// geschudde lijst die uit het origineel wordt herbouwd; de schudvolgorde als nieuw origineel
/// opslaan zou de albumvolgorde voorgoed weggooien.
Wachtrij verplaatsInWachtrijLijst(Wachtrij w, int van, int naar, {required bool shuffle}) {
  if (van < 0 || van >= w.volgorde.length || w.volgorde.isEmpty) return w;
  final doel = naar.clamp(0, w.volgorde.length - 1);
  if (van == doel) return w;

  final volgorde = List.of(w.volgorde);
  final t = volgorde.removeAt(van);
  volgorde.insert(doel, t);

  var origineel = w.origineel;
  if (!shuffle) {
    origineel = List.of(w.origineel);
    var oi = origineel.indexWhere((x) => identical(x, t));
    if (oi < 0) oi = origineel.indexWhere((x) => x.path == t.path);
    if (oi >= 0) {
      origineel.removeAt(oi);
      origineel.insert(doel.clamp(0, origineel.length), t);
    }
  }

  // De index volgt het nummer dat klinkt, niet zijn oude plaatsnummer.
  var index = w.index;
  if (van == w.index) {
    index = doel;
  } else if (van < w.index && doel >= w.index) {
    index--;
  } else if (van > w.index && doel <= w.index) {
    index++;
  }
  return (origineel: origineel, volgorde: volgorde, index: index);
}

/// Wat je met een nummer in de wachtrij kunt op een tv, waar je niet sleept en geen kruisje raakt (Saber, 25-10-2026:
/// "OK = dat nummer spelen, lang OK = menu"). Dit zijn de keuzes bovenaan dat menu.
enum WachtrijKeuze { nuSpelen, omhoog, omlaag, eruit }

/// De keuzes voor het nummer op [plek], terwijl [huidig] speelt. Omhoog en omlaag alleen binnen "Hierna": niet voorbij
/// het nummer dat speelt (dan stond het bij "Eerder gespeeld") en niet voorbij het einde. Het spelende nummer zelf
/// heeft er geen: eruit halen zou "stop" of "volgende" zijn, en die knoppen bestaan al. Een radio is geen wachtrij:
/// daar alleen nu spelen.
List<WachtrijKeuze> wachtrijKeuzes({required int plek, required int huidig, required int lengte, required bool radio}) {
  if (plek < 0 || plek >= lengte || plek == huidig) return const [];
  if (radio) return const [WachtrijKeuze.nuSpelen];
  return [
    WachtrijKeuze.nuSpelen,
    if (plek > huidig + 1) WachtrijKeuze.omhoog,
    if (plek > huidig && plek < lengte - 1) WachtrijKeuze.omlaag,
    WachtrijKeuze.eruit,
  ];
}

/// Waar de selectie hoort na [keuze] op [plek] in een rij van [lengte]: bij het nummer (een plek op of neer, of nu
/// spelend), of na eruit halen bij de regel die op die plek kwam — de laatste als het de laatste was. Null: de rij is
/// leeg.
int? plekNaKeuze(WachtrijKeuze keuze, {required int plek, required int lengte}) => switch (keuze) {
      WachtrijKeuze.nuSpelen => plek,
      WachtrijKeuze.omhoog => plek - 1,
      WachtrijKeuze.omlaag => plek + 1,
      WachtrijKeuze.eruit => lengte <= 1 ? null : min(plek, lengte - 2),
    };

/// Eén regel van de radio, zoals een lijst hem toont.
///
/// [eigen] is het onderscheid waar alles om draait: staat dit nummer als BESTAND in je bibliotheek,
/// of is het (nog) niets meer dan een artiest en een titel? Alleen het eerste kan zonder wachten
/// klinken, en alleen het tweede mag straks weer weg.
typedef Radioregel = ({Track nummer, bool eigen, bool mislukt, bool herhaling, Voorstelstand? voorstel, RadioItem? item});

/// Waar een voorstel van een manuele radio staat, voor op het scherm (19-11-2026): nog te kiezen, wordt gehaald, of
/// niet gevonden.
enum Voorstelstand { kies, bezig, mislukt }

/// De radio als een lijst nummers, zodat een paneel er niets bijzonders voor hoeft te weten.
///
/// **Waarom dit bestond te maken.** [PlayerStore.radioQueue] had tot nu toe geen enkele lezer. Zet
/// je een radio aan, dan bleef het wachtrijpaneel de lijst tonen van vóór de radio — het toonde dus
/// iets wat niet ging klinken. Dat is geen ontbrekende voorziening maar een onwaarheid, en die
/// verdwijnt door de radio in dezelfde vorm aan te bieden als een gewone wachtrij.
///
/// Los van [PlayerStore] om dezelfde reden als [ordenVoor] en [voegInWachtrij]: die klasse bouwt een
/// libmpv-speler in een veld en is in geen enkele toets te maken.
///
/// Een nummer dat je niet hebt krijgt een [Track] met het adres als pad, of met een leeg pad als er
/// nog geen adres is. Leeg is goed: elke opzoeking op pad — de hoes, het echtheidsmerk — vindt dan
/// niets en toont niets, in plaats van per ongeluk de hoes van een ander nummer te pakken.
///
/// [voorstel]: waar een voorstel van een manuele radio staat (`RadioBesturing.voorstelStand`); zonder: nog te kiezen.
/// Een voorstel krijgt een eigen pad, zodat zijn regel in het paneel een vaste sleutel heeft.
List<Radioregel> radioAlsRij(List<RadioItem> radio, {Voorstelstand Function(RadioItem it)? voorstel}) => [
      for (final it in radio)
        (
          nummer: it.local ??
              Track(
                  path: it.voorstel ? 'voorstel:${it.artist} — ${it.title}' : it.url ?? '',
                  title: it.title,
                  artist: it.artist,
                  album: ''),
          eigen: it.isLocal,
          // Mislukt telt alleen als er ook geen bestand ligt: een nummer dat je zelf hebt is er,
          // wat een eerdere zoektocht online ook gedaan heeft. Een voorstel is niet mislukt: het wacht op jou.
          mislukt: !it.voorstel && !it.isLocal && it.failed && it.url == null,
          herhaling: it.herhaling,
          voorstel: it.voorstel ? (voorstel?.call(it) ?? Voorstelstand.kies) : null,
          item: it,
        ),
    ];

/// De rekensom van [PlayerStore.vervangInRadio], los van de speler (die bouwt libmpv in een veld en is in geen toets te
/// maken): past [rij] aan en geeft de nieuwe plek van de radio terug ([index] was de oude), of null als [oud] er niet in
/// stond.
///
/// Vóór of op de plek van de radio: ter plaatse. Al voorbij: weg daar, en meteen na wat nu speelt. Weghalen (null):
/// de radio blijft op hetzelfde nummer staan.
int? vervangInRij(List<RadioItem> rij, int index, RadioItem oud, RadioItem? nieuw) {
  final i = rij.indexOf(oud);
  if (i < 0) return null;
  if (nieuw == null) {
    rij.removeAt(i);
    var j = i < index ? index - 1 : index;
    if (j >= rij.length) j = rij.length - 1;
    return j;
  }
  if (i >= index) {
    rij[i] = nieuw;
    return index;
  }
  rij.removeAt(i);
  // Wat speelt staat nu een plek eerder (index - 1); het gekozen nummer komt erna.
  rij.insert(index, nieuw);
  return index - 1;
}

/// Wat een radio aan andere toestellen meldt als zijn rij (20-11-2026, Saber: *"ik zie wat er speelt op shield maar niet
/// de wachtrij"*): de nummers die klinken, met de plek van het spelende. Zonder de voorstellen van een manuele radio —
/// die zijn er op een ander toestel niet te halen. Tot nu toe meldde een radio alleen het spelende nummer, en zag je op
/// je gsm bij de radio van de tv niets komen terwijl er tien klaarstonden.
({List<Track> rij, int index}) radioMelding(List<RadioItem> radio, int index) {
  final rij = <Track>[];
  var plek = 0;
  for (var k = 0; k < radio.length; k++) {
    final it = radio[k];
    if (it.voorstel) continue;
    if (k <= index) plek = rij.length;
    rij.add(it.local ?? Track(path: it.url ?? '', title: it.title, artist: it.artist, album: ''));
  }
  return (rij: rij, index: rij.isEmpty ? 0 : plek.clamp(0, rij.length - 1));
}

/// Wat een speler meldt als zijn rij niet bewaard wordt ([PlayerStore._saveProgress]). In de radio is dat de radiorij
/// ([radioMelding]). Daarbuiten is het de rij zoals ze staat: na een radio die elders verder ging het nummer dat hier
/// klonk ([PlayerStore.verlaatRadio]), na een los adres ([PlayerStore.playUrl]) dat adres. Bij een lege rij het nummer
/// zelf.
///
/// **Waarom (12-12-2026, reeks W van de zoneproef).** Buiten de radio meldde zo'n speler niets. Wie de radio liet gaan
/// (naar de pc, naar een speaker), meldde ook zijn pauze niet. De Mac stond daarna in de zonelijst als "speelt, radio
/// Usher", en de pc vroeg hem vier keer om te stoppen terwijl hij al stilstond.
({List<Track> rij, int index}) meldingZonderBewaren(Track nummer,
    {required bool radio,
    List<RadioItem> radioRij = const [],
    int radioIndex = 0,
    List<Track> rij = const [],
    int index = 0}) {
  final m = radio ? radioMelding(radioRij, radioIndex) : (rij: rij, index: index);
  return m.rij.isEmpty ? (rij: [nummer], index: 0) : m;
}

/// Andersom: de plek in de radio van het [plek]-de gemelde nummer ([radioMelding]), of -1.
int radioPlekUitMelding(List<RadioItem> radio, int plek) {
  var n = 0;
  for (var k = 0; k < radio.length; k++) {
    if (radio[k].voorstel) continue;
    if (n == plek) return k;
    n++;
  }
  return -1;
}

/// Wat er gebeurt als het laatste radionummer afloopt of overgeslagen wordt.
enum NaRadioEinde { volgende, droog }

/// **De stilte na het laatste nummer.** Gemeten op 08-10-2026: een radio die uitspeelde startte nooit
/// meer. [PlayerStore._onCompleted] riep `next()` aan, en die doet in radiostand bij het laatste nummer
/// niets — de droogstand werd alleen gezet als een bron niet te vinden was. Wat er daarna landde werd
/// achteraan geplakt, het scherm zei "1 hierna", en er klonk niets tot je zelf tikte.
NaRadioEinde naRadioEinde({required int index, required int lengte}) =>
    index < lengte - 1 ? NaRadioEinde.volgende : NaRadioEinde.droog;

/// Waar de radio staat nadat het spelende nummer uit de rij gehaald is en er niets na kwam.
///
/// Op het LAATSTE nummer dat over is, en droog — niet op -1. Met -1 telde de kop "N hierna" voor de
/// hele rij, en `clamp` zette hem op het eerste nummer, waarna niets meer verder ging (beoordeling van
/// 08-10-2026). Lege rij: -1.
int radioIndexNaWeghalen({required int lengteNa}) => lengteNa - 1;

/// Hoe het nummer dat nu aan de beurt is ervoor staat, voor [Radiofoutpoort]. [pad] is het pad van het
/// nummer, [adres] wat mpv ervan kreeg (`mediaResolver`: op de telefoon een ander adres). [netwacht]:
/// er loopt een wachtklok op de pc voor DIT nummer. [droog]: de rij is op.
///
/// Bewust geen "speelt": media_kit zet `playing` bij `open(play: true)` meteen op waar, ook als het
/// openen mislukt (beoordeling van 08-10-2026, media_kit 1.2.6). Wat telt is of de teller loopt.
typedef Poortstand = ({bool radio, String? pad, String? adres, bool opNul, bool netwacht, bool droog});

/// Noemt deze mpv-melding een ánder bestand dan [namen] (het pad en het adres van wat nu aan de beurt
/// is)? Dan was het een late melding van het vorige nummer.
///
/// mpv meldt een ontbrekend bestand in twee vormen, ~1 ms na elkaar (`speler.log`, 17:46:17.079 en
/// .085): `Cannot open file '\\?\D:\…\08 - Tiritomba.flac': No such file or directory` en
/// `Failed to open \\?\D:\…\08 - Tiritomba.flac.` — de tweede zonder aanhalingstekens, en die is
/// het die om 18:23:22.785 op het volgende nummer ("Me And I") terechtkwam terwijl hij Super Trouper
/// noemde. Daarom op "bevat" over de HELE melding: het voorvoegsel `\\?\`, de punt aan het eind, een
/// reden achter een stroomadres of een apostrof in de naam (Guns N' Roses) maken het niet tot een ander
/// bestand. Een melding die geen bestand noemt ("Error decoding audio.", `tcp: … timed out`) geldt
/// voor het huidige nummer.
bool meldtAnderBestand(String melding, Iterable<String?> namen) {
  final m = melding.trim();
  if (!m.startsWith('Failed to open ') && !m.startsWith('Cannot open file ')) return false;
  final eigen = [
    for (final n in namen)
      if (n != null && n.isNotEmpty) n.startsWith(r'\\?\') ? n.substring(4) : n
  ];
  if (eigen.isEmpty) return false;
  return !eigen.any(m.contains);
}

/// Zo lang na het einde van een nummer hoort een decodeerfout nog bij de stroom die net afliep ([foutVanVorigeStroom]).
const kEindeVorigeBinnen = Duration(milliseconds: 1500);

/// Hoort [fout] bij de stroom die [msSindsEinde] ms geleden afliep, en niet bij het nummer dat nu opent?
///
/// **Waarom (27-11-2026).** Op de Shield stond bij een wissel geregeld "OPENEN MISLUKT — (het nieuwe nummer) — Error
/// decoding audio." (IDGAF, Sign Of The Times, Cheap Thrills, Red Alert, Sing Hallelujah). Telkens 2–5 ms na het einde
/// van het VORIGE nummer (`WACHT OP DE STROOM … buffer nog 0`), en 250–380 ms vóór het nieuwe nummer zelfs geopend
/// werd: het laatste stukje van de afgelopen stroom liet zich niet ontcijferen. De app schreef het het nieuwe nummer
/// aan, toonde "Kan dit nummer niet openen" en liet de pc dat (gave) bestand nakijken.
///
/// Alleen een decodeerfout: "Failed to open" en netwerkfouten gaan over een opening, en die zijn altijd van nu.
bool foutVanVorigeStroom({required String fout, required int? msSindsEinde}) =>
    msSindsEinde != null &&
    msSindsEinde >= 0 &&
    msSindsEinde <= kEindeVorigeBinnen.inMilliseconds &&
    fout.contains('Error decoding audio');

/// Is [fout] de tweede regel van een netwerkfout waarvoor de radio al op de pc wacht? Dan niets doen:
/// de wachtklok doet het werk.
///
/// mpv meldt een weggevallen pc in twee regels: eerst `tcp: … timed out`, dan `Failed to open
/// http://…`. De tweede gaf eerst een herkansing en daarna een overgeslagen nummer, om de 3,5 minuut
/// één (beoordeling van 08-10-2026). Maar ALLEEN zolang de klok loopt ([klokLoopt]): komt de pc terug
/// en antwoordt hij met een gewone fout (een 404 omdat het nummer intussen naar FLAC is opgewaardeerd,
/// een 503 terwijl de pc-app opstart), dan moet die gewoon zijn herkansing krijgen — anders bleef de
/// radio voorgoed op 0:00 staan (tweede beoordeling van 08-10-2026).
bool isTweedeRegelVanNetfout(
        {required bool radio, required String fout, required bool klokLoopt, required bool wachtVoorDit}) =>
    radio && !isNetwerkfout(fout) && klokLoopt && wachtVoorDit;

/// Het overslaan van een radionummer, met de foutpoort — los van mpv, zodat een toets het verloop met
/// een nep-foutstroom kan naspelen. [PlayerStore] hangt er zijn eigen stappen in.
///
/// **Waarom een poort.** mpv meldt per mislukte opening twee fouten, ~1 ms na elkaar (`speler.log`,
/// 18:23:22.784 en .785). De eerste slaat het nummer over; de tweede kwam vroeger binnen als het
/// volgende nummer al aan de beurt was, en trof dan dát nummer — op de telefoon een stroom die de pc
/// nog omzet, die zo een onnodige herkansing kreeg of zelf werd overgeslagen. Tijdens de opening van
/// het volgende nummer en [adem] daarna wordt elke melding daarom uitgesteld, en bij het sluiten
/// opnieuw beoordeeld:
///
/// 1. alleen als er een melding over DIT nummer binnenkwam — een traag startend bestand wordt niet op
///    verdenking overgeslagen (`waaromNietTeOpenen` hoort pas na een mislukte opening);
/// 2. staat het bestand van dat nummer er zelf niet, dan het overslaan (drie ontbrekende bestanden
///    achter elkaar: de radio valt niet stil);
/// 3. anders de melding afhandelen, een netwerkfout eerst: mpv meldt eerst `tcp: … timed out` en dan
///    `Failed to open http://…`, en alleen de eerste zegt dat wachten zin heeft;
/// 4. niets bij een droge rij (het laatste nummer ontbrak: niet elke halve seconde opnieuw overslaan),
///    een teller die al loopt, of een wachtklok op de pc voor dit nummer.
class Radiofoutpoort {
  Radiofoutpoort({
    required this.naarVolgende,
    required this.verwerk,
    required this.bestandsreden,
    required this.overslaan,
    required this.stand,
    this.adem = const Duration(milliseconds: 500),
  });

  /// Naar het volgende nummer, of droog. Klaar als de opening klaar is.
  final Future<void> Function() naarVolgende;

  /// Een melding gewoon afhandelen, zoals de luisteraar dat doet.
  final void Function(String melding) verwerk;

  /// Wat er met het bestand mis is, of null.
  final String? Function(String? pad) bestandsreden;

  /// Het nummer dat nu aan de beurt is overslaan om zijn bestand.
  final void Function(String reden) overslaan;

  final Poortstand Function() stand;
  final Duration adem;

  /// Een teller en geen vlag: een overslag binnen een overslag mag de buitenste poort niet te vroeg
  /// sluiten.
  int _open = 0;
  final List<String> _uitgesteld = [];

  bool get open => _open > 0;

  /// Een melding van mpv: tijdens een overslag onthouden, anders meteen afhandelen.
  void melding(String e) {
    if (_open > 0) {
      _uitgesteld.add(e);
      return;
    }
    verwerk(e);
  }

  /// Overslaan: de poort open, naar het volgende nummer, even ademen, en bij het sluiten opnieuw kijken.
  Future<void> slaOver() async {
    _open++;
    try {
      await naarVolgende();
      await Future<void>.delayed(adem);
    } finally {
      _open--;
    }
    if (_open == 0) _naPoort();
  }

  void _naPoort() {
    // Eerst wissen, dan afhandelen: een nieuwe overslag vanuit de afhandeling opent een verse poort,
    // en een oude melding schuift niet door naar de volgende.
    final meldingen = List.of(_uitgesteld);
    _uitgesteld.clear();
    final s = stand();
    if (!s.radio || !s.opNul || s.netwacht || s.droog) return;
    final hier = [for (final e in meldingen) if (!meldtAnderBestand(e, [s.pad, s.adres])) e];
    if (hier.isEmpty) return;
    final r = bestandsreden(s.pad);
    if (r != null) {
      overslaan(r);
      return;
    }
    verwerk(hier.firstWhere(isNetwerkfout, orElse: () => hier.last));
  }
}

/// Hoe lang een reden ([PlayerStore.verderOmdat]) bij de eerstvolgende wissel hoort: openen (ook een stroom over een
/// traag netwerk) zit ruim daarbinnen; een reden die blijft hangen, mag geen latere tik van jou een naam geven.
const kVerderGeldig = Duration(seconds: 15);

/// De reden ([PlayerStore.verderOmdat]) die bij een wissel op [nu] hoort: alleen als hij er hoogstens [kVerderGeldig] eerder
/// kwam.
String? redenBijWissel(({String reden, DateTime op})? w, DateTime nu) =>
    w != null && !nu.isBefore(w.op) && nu.difference(w.op) <= kVerderGeldig ? w.reden : null;

/// De ronde als laag voor de trekking ([gewogenVolgorde], [laagVoor]), of null zonder [alAanDeBeurt]. Los van
/// [PlayerStore], die een libmpv-speler bouwt en in een toets niet bestaat.
int Function(Track)? schudLaagVan(bool? Function(Track)? alAanDeBeurt) =>
    alAanDeBeurt == null ? null : (t) => laagVoor(alAanDeBeurt(t));

/// Was [lijst] deze ronde al helemaal aan de beurt ([alAanDeBeurt] overal waar)? Een onbekend nummer (null) was het
/// niet, en zonder [alAanDeBeurt] of zonder nummers is er geen ronde om te sluiten.
bool rondeOm(List<Track> lijst, bool? Function(Track)? alAanDeBeurt) {
  if (alAanDeBeurt == null || lijst.isEmpty) return false;
  for (final t in lijst) {
    if (alAanDeBeurt(t) != true) return false;
  }
  return true;
}

/// Telt het verlaten van een nummer als overslaan (Saber, 11-12-2026: "overslaan duwt verder weg")?
///
/// Alleen in een shuffle (geen radio, geen album: daar sla je over om bij een ander nummer van de plaat te komen), alleen
/// als het echt klonk ([geluisterd] boven nul: een wachtrij die na een herstart klaarstond en die je verliet voor iets
/// anders, sloeg je niet over), niet als het als beluisterd telde ([telMeeAlsGespeeld]), en alleen als jij het deed:
/// een tik in de app ([waarom] null — ook een nummer dat gewoon afliep, maar dat telde dan als beluisterd) of een knop
/// buiten de app ([kVerderMediaknop]). Een nummer dat ophield, of geen pc, is niets wat je koos.
///
/// Ook niet als je teruggaat ([terug], "vorige"): dan wou je het vorige nog eens horen. En niet bij een nummer dat je zelf
/// koos ([zelfGekozen]: aangetikt, "Nu spelen", "Hierna" of "Achteraan"): overslaan zegt iets over wat de shuffle je
/// aanbood, niet over een nummer dat je zelf even wou horen. Een tik op een ander nummer is evenmin overslaan
/// ([kVerderZelfGekozen]).
bool telAlsOvergeslagen(
        {required bool inSchud,
        required Duration geluisterd,
        Duration? duur,
        String? waarom,
        bool terug = false,
        bool zelfGekozen = false}) =>
    inSchud &&
    !terug &&
    !zelfGekozen &&
    geluisterd > Duration.zero &&
    !telMeeAlsGespeeld(geluisterd: geluisterd, duur: duur) &&
    (waarom == null || waarom == kVerderMediaknop);

/// De reden in schud.log als het volgende nummer van buiten de app kwam: de mediasessie van het toestel — een
/// koptelefoon, de auto, het vergrendelscherm of de knoppen in de melding (`now_playing.dart`, `skipToNext`).
const kVerderMediaknop = 'knop buiten de app (koptelefoon, auto, vergrendelscherm of melding)';

/// De reden in schud.log als de pc niet te bereiken was en de speler doorging naar wat al op het toestel staat.
const kVerderGeenPc = 'geen pc — door naar wat al op dit toestel staat';

/// Je koos zelf een ander nummer (een tik in een lijst of de wachtrij, "Nu spelen", een nieuwe lijst of "Shuffle alles")
/// terwijl dit speelde: je wees het niet af, je wou iets anders horen. Telt dus niet als overslaan
/// ([telAlsOvergeslagen]). Saber, 11-12-2026: "als ik gewoon op een liedje klik … wat gebeurt daarmee?" — in schud.log
/// stonden 174 zelfgekozen nummers in 24 dagen, de meeste na 20 à 40 s alweer vervangen door een volgende keuze.
const kVerderZelfGekozen = 'je koos zelf iets anders';

/// Overgenomen van een ander toestel, of de leider bij samen spelen ging verder ([PlayerStore.neemOver]): ook geen
/// overslaan hier — de leider meldt zijn eigen overslaan.
const kVerderOvergenomen = 'overgenomen (een ander toestel of de leider)';

String _mmss(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Wat er moet gebeuren als de speler zegt dat een nummer afgelopen is.
enum NaHetEinde {
  /// Gewoon door naar het volgende.
  volgende,

  /// Herhaalstand "dit nummer": nog een keer van voren af aan.
  ditNummerOpnieuw,

  /// Dit was geen einde maar een breuk. Opnieuw openen, op dezelfde plek.
  stroomHervatten,
}

/// Hoeveel er nog te spelen moet zijn voordat "afgelopen" een breuk heet.
///
/// Ruim genomen. Een nummer dat een halve seconde eerder ophoudt dan zijn looptijd zegt is gewoon
/// afgelopen — dat verschil zit in afrondingen en in de stilte aan het eind. Tien seconden is
/// onmiskenbaar: dat is geen afronding meer.
const _breukMarge = Duration(seconds: 10);

/// Hoe vaak we een afgebroken stroom opnieuw proberen voordat we doorgaan.
///
/// Niet oneindig: staat de pc echt uit, dan zou de app op één nummer blijven hangen zonder ooit iets
/// te zeggen. Na drie pogingen gaat hij verder, en het logboek vertelt waarom.
const _maxHervatpogingen = 3;

/// **Het geval waarvoor dit bestaat, gemeld op 13-08-2026 uit de auto:** "ik hoor de muziek wel,
/// maar hij skipt naar het volgende midden in een track."
///
/// De telefoon streamt van de pc. Valt die verbinding onderweg even weg, dan ziet mpv het einde van
/// het bestand en meldt netjes "afgelopen" — en de app deed precies wat haar gevraagd werd: door
/// naar het volgende nummer. Onderweg op mobiel internet gebeurt dat om de haverklap, en van buiten
/// lijkt het alsof de app zelf staat te springen.
///
/// Een einde ver voor de looptijd is geen einde. De positie en de looptijd staan er allebei; er
/// keek alleen niemand naar.
NaHetEinde watNaHetEinde({
  required Duration positie,
  required Duration duur,
  required RepeatMode herhaal,
  required int mislukt,
}) {
  // Zonder looptijd valt er niets te vergelijken. Dan maar het oude gedrag: doorgaan.
  final gebroken = duur > Duration.zero && duur - positie > _breukMarge;
  if (gebroken && mislukt < _maxHervatpogingen) return NaHetEinde.stroomHervatten;
  return herhaal == RepeatMode.one ? NaHetEinde.ditNummerOpnieuw : NaHetEinde.volgende;
}

/// Hoe lang een nummer dat niet openging op zijn tweede kans wacht.
///
/// **Vier tellen, en dit getal is een keer nagemeten toen iemand het korter wilde maken.**
///
/// De aanleiding klopte: over 23 dagen `speler.log` van de telefoon staan 116 losse openingen die
/// mislukten, zo'n vijf per actieve dag, en dat is hoorbare stilte. Het voorstel was om alleen te
/// wachten als de pc stond om te zetten — dan is hij tien tot twintig seconden bezig — en anders na
/// zevenhonderd milliseconden terug te komen, want een verse verbinding naar de pc kost thuis 5 tot
/// 17 ms.
///
/// **Het logboek zei het tegenovergestelde.** Van alle 69 herkansingen is nagegaan of er binnen
/// twee minuten opnieuw dezelfde titel omviel:
///
///     oorzaak                          hield stand   weer fout
///     `maxRate` (pc zet om)                 43           3     -> 93 % raak
///     adres zonder `maxRate`                 9           5     -> 64 %
///     helemaal geen adres (tcp-time-out)     0           9     ->  0 %
///
/// De twee groepen die versneld zouden worden zijn precies de groepen waar de herkansing het al het
/// slechtst deed, en de groep die zijn vier tellen zou houden is de enige waar hij bijna altijd
/// raak is. Korter maken helpt dus juist daar niet waar het pijn doet.
///
/// En het kost wél iets: er is **één** herkansing per nummer ([_tweedePogingVoor], alleen gewist in
/// `_openCurrent`). Vuurt die terwijl de pc nog wakker wordt, dan is de enige kans op en blijft het
/// nummer dood op 0:00 staan — precies waarvoor deze vier tellen ooit zijn ingevoerd. De
/// overheersende fout in die groep is `Connection timed out`, en opeenvolgende time-outs op
/// hetzelfde nummer lagen 6, 8, 9 en 12 seconden uit elkaar. Daar is 700 ms niets.
///
/// De meting van 5 tot 17 ms was bovendien niet van toepassing: die is thuis gedaan met een wakkere
/// pc, terwijl bij een time-out juist geen pc heeft geantwoord.
///
/// **Wat wél te onderzoeken valt** staat hieronder, niet hier: 93 van de 96 keer dat een definitief
/// focusverlies de muziek pauzeerde bleef die liggen tot iemand zelf drukte. Dat is vier stiltes per
/// dag, en dat is een groter gat dan dit getal ooit kan dichten. Zie `now_playing.dart`.
const kHerkansingNa = Duration(seconds: 4);

/// Hoe lang ffmpeg mag blijven proberen de draad weer op te pakken als de lijn wegvalt.
///
/// **Moet KLEINER blijven dan het zuinigste vooruitlezen** (`vooruitleesSeconden(mobiel)` = 90).
/// Geeft hij later op dan de buffer leeg is, dan staat de muziek stil zonder dat er iets gemeld
/// wordt en zonder dat de eigen herkansing van de app aan de beurt komt. Zestig past daar met
/// dertig seconden speling onder.
const kHerverbindenSeconden = 60;

/// Wat mpv aan de ffmpeg-kant meekrijgt om een weggevallen lijn zélf te herstellen.
///
/// **GEMETEN OP 15-09-2026, met een server die er halverwege een nummer uitklapt.** Twee keer
/// hetzelfde bestand, zestig seconden gevraagd, de lijn onderbroken op byte 3.912.986:
///
///     lijn 12 s weg    zonder deze opties   6,4 s muziek, daarna stuk
///                      met                  60,0 s — alles
///     lijn 45 s weg    zonder               6,4 s
///                      met                  60,0 s
///
/// `reconnect` staat bij ffmpeg standaard UIT, en daarom stond het ook in deze app uit. Wat je dan
/// krijgt staat woordelijk in de proef:
///
///     Stream ends prematurely at 3912986, should be 129650058
///     Error during demuxing: I/O error
///     invalid residual / decode_frame() failed
///
/// Die laatste regel is wat mpv naar buiten brengt als **"Error decoding audio"** — niet te
/// onderscheiden van een kapot bestand. Precies dat stond op 15-09 vier keer in `speler.log` van de
/// telefoon, tussen 16:50 en 17:15, terwijl Saber onderweg was en de stroom over Tailscale liep:
/// vier nummers die halverwege stierven (*Together Again* op 2:43 van 5:01, *Got Me Singing* op
/// 3:21 van 3:42, *Quit Playin' Games* op 3:26 van 3:54). Telkens vier mislukte verbindingen in
/// zesentwintig seconden en daarna een volle minuut waarin niets meer werd geprobeerd — terwijl de
/// lijn aantoonbaar terug was, want het vólgende nummer speelde gewoon.
///
/// Met deze opties vraagt ffmpeg het stuk vanaf dezelfde byte opnieuw op (`Range: bytes=3912986-`),
/// en `lan/server.dart` kan dat al — zie `lan/range.dart`.
///
/// **Waarom `reconnect_streamed` er NIET bij staat:** dat is voor bronnen zonder Range, en die
/// beginnen dan van voren af aan. Voor een nummer is halverwege terugspringen naar nul erger dan
/// stoppen. Onze eigen server kan Range, dus dit is niet nodig.
const kStroomHerstelOpties = 'reconnect=1,'
    'reconnect_on_network_error=1,'
    'reconnect_delay_max=$kHerverbindenSeconden';

/// Bewaakt of "speelt" ook betekent dat er iets speelt.
///
/// **Gemeten op 12-08-2026, en het is precies hoe een app kapot aanvoelt terwijl er niets kapot is.**
/// De pc stond uit. De telefoon haalt zijn muziek daarvandaan, dus mpv wachtte op een verbinding die
/// niet kwam — maar hij meldde geen fout. De mediasessie zei achttien seconden lang
/// `state=PLAYING(3), position=0`, de knop toonde een pauzestreep, en er was geen enkele audiostroom.
/// Geen melding, geen uitleg, niets om op te reageren.
///
/// Een fout van mpv opvangen is niet genoeg: die komt alleen als de bron actief geweigerd wordt. Een
/// bron die simpelweg nooit antwoordt, of een pc die midden in een nummer verdwijnt, geeft dit beeld
/// — en dat is nu juist het geval dat thuis het vaakst voorkomt.
///
/// Los van [PlayerStore] om dezelfde reden als [ordenVoor] en [voegInWachtrij]: die klasse bouwt een
/// libmpv-speler in een veld en is in geen enkele toets te maken, terwijl juist deze regel moet
/// kloppen. De klok komt van buiten, zodat een toets geen tien seconden hoeft te duren.
class Stilstandwacht {
  Stilstandwacht({this.geduld = const Duration(seconds: 10)});

  /// Hoe lang de teller stil mag staan voordat er iets te melden valt.
  ///
  /// Ruim genomen: bij het openen van een nummer over het netwerk staat de teller even stil terwijl
  /// er gebufferd wordt, en een melding die daar al op afgaat is erger dan geen melding.
  final Duration geduld;

  Duration? _positie;
  DateTime? _sinds;

  /// Voer de laatst bekende toestand in. Geeft true zodra het te lang stilstaat.
  bool voeden({required bool speelt, required Duration positie, required DateTime nu}) {
    // Pauze is geen stilstand. Wie zelf op pauze drukt hoort geen klacht te krijgen.
    if (!speelt) {
      reset();
      return false;
    }
    if (_positie != positie || _sinds == null) {
      _positie = positie;
      _sinds = nu;
      return false;
    }
    return nu.difference(_sinds!) >= geduld;
  }

  /// Vergeten wat er stilstond. Bij een nieuw nummer, of zodra er weer iets beweegt.
  void reset() {
    _positie = null;
    _sinds = null;
  }
}

/// Native (libmpv) player with a queue, shuffle, repeat and a Radio mode.
/// Waar het nummer dat nu speelt vandaan komt (Saber, 02-11-2026: *"ik zou het ergens ook duidelijk moeten zien met een
/// icontje of ik online of offline stream"*): van je pc thuis, van je pc via internet, of van dit toestel zelf.
enum Herkomst { thuis, internet, toestel }

/// Komt [adres] (wat mpv zou openen) van de pc? Een nummer dat op mobiele data hierheen komt en al klinkt, speelt van
/// dit toestel zelf (`lan/stroom_hierheen.dart`): dat is wel een http-adres, maar geen stroom van de pc.
bool stroomtVanDePc(String adres) => adres.startsWith('http') && !Groeistroom.isAdres(adres);

/// Het eerste nummer vanaf plek [van] in [rij] dat op dit toestel staat ([staatHier]), of null. Zie [PlayerStore.alleenHier].
int? eersteHierVanaf(List<Track> rij, int van, bool Function(Track t) staatHier) {
  for (var i = van < 0 ? 0 : van; i < rij.length; i++) {
    if (staatHier(rij[i])) return i;
  }
  return null;
}

/// Wat de speler zegt als hij op mobiele data niets meer heeft dat op dit toestel staat ([PlayerStore.alleenHier]).
const kAlleenHierZin = 'Op mobiele data speelt alleen wat op dit toestel staat, en de rest van de rij staat er niet op';

/// Een wissel van versie die onderweg ophield: een ander nummer, of een nieuwe wissel ([PlayerStore.wisselVersie]).
class _WisselGestopt implements Exception {
  const _WisselGestopt();
}

/// Hoe lang het wachtrijbestand hoogstens wacht na een wijziging (zie [PlayerStore.bewaarRijNu]).
const Duration kRijBewaarRust = Duration(seconds: 2);

class PlayerStore extends ChangeNotifier
    implements NowPlayingSource, Speelbron, Rijbediening, VolgSpeler, Radiospeler {
  /// De speler van dit proces, voor het afsluiten ([bewaarRijNu]).
  static PlayerStore? laatst;

  /// Wat de luisteraars samen kosten, in haper.log als het traag is (28-10-2026: een nummerwissel hield de
  /// tekendraad tot 1,3 s vast). Zie haperlog.dart.
  @override
  void notifyListeners() {
    if (!_positieTik) _staatVersie++;
    traagMeten('speler meldt', super.notifyListeners);
  }

  /// Telt elke melding behalve de positietik (19-11-2026, Saber: *"alles moet vlot gaan"*). Wie alleen de rij of
  /// de stand toont — het wachtrijpaneel — luistert hierop met `context.select` en hertekent niet vier keer per
  /// seconde mee met de tijdbalk. Bij Shuffle alles kostte elke hertekening een kopie van 2000 nummers, 2000
  /// sleutels en een verzameling ervan.
  int get staatVersie => _staatVersie;
  int _staatVersie = 0;
  bool _positieTik = false;

  /// De melding van de tijdbalk (vier per seconde, zie de positiestroom): telt niet als nieuwe stand.
  void _meldPositie() {
    _positieTik = true;
    try {
      notifyListeners();
    } finally {
      _positieTik = false;
    }
  }

  /// **Ruim vooruit lezen, want de muziek komt over het netwerk.**
  ///
  /// Gemeld op 15-08-2026 na een rit: draadloos Android Auto verloor geregeld de verbinding, "zeker
  /// bij hi-res", en met de bluetooth-oordopjes haperde het op dezelfde bestanden. Aan de kabel was
  /// alles vlekkeloos — en dat is precies de aanwijzing: het ligt niet aan het decoderen maar aan de
  /// aanvoer.
  ///
  /// Wat er gebeurt: de telefoon haalt een FLAC van de pc (een 24/192 is al gauw 5 à 6 Mbit/s) over
  /// dezelfde wifi die tegelijk de draadloze Android Auto-verbinding draagt. Elke keer dat die twee
  /// om de lucht vechten valt de aanvoer even stil.
  ///
  /// media_kit zet uit zichzelf alleen `demuxer-max-bytes` — hoe GROOT de buffer mag worden. Hoe VER
  /// mpv vooruit leest staat daarmee nog op zijn standaard van een paar seconden, en dan is elke
  /// hapering van meer dan dat meteen een gat in de muziek. De grens hieronder is met opzet ruim: bij
  /// audio kost vooruitlezen bijna niets, en een heel nummer vooruit hebben maakt een wifi-dip
  /// onhoorbaar.
  ///
  /// De uitgang van het toestel is gemeten op 48 kHz / 16 bit — een hi-res bestand wordt dus hoe dan
  /// ook omgerekend, ook aan de kabel. Dat is niet waar het misging.
  final Player _player = Player(
    configuration: const PlayerConfiguration(bufferSize: 64 * 1024 * 1024),
  );

  /// De vooruitleesinstellingen die media_kit niet zelf zet.
  ///
  /// Achteraf en niet via [PlayerConfiguration], want die kent ze niet. Alles in een `try`: mislukt
  /// dit, dan speelt de app precies zoals daarvoor — een instelling die het afspelen kan breken is
  /// erger dan geen instelling.
  /// Hoeveel seconden er nu vooruit gelezen wordt. Zie [zetVooruitlezen].
  int _vooruit = 300;

  /// Het vooruitlezen bijstellen omdat het toestel op een ander net zit.
  ///
  /// **Op wifi moet dit 300 blijven** — dat is de reparatie hierboven, en daar wordt niet aan
  /// getornd. Op mobiele data is vooruitlezen niet gratis meer: 300 seconden op de cd-stand is
  /// ruwweg vierendertig megabyte per nummer, en skip je na twintig seconden door, dan gooi je
  /// tweeëndertig megabyte weg waar je voor betaald hebt. Zie `netsoort.dart`.
  ///
  /// `cache` en `stream-buffer-size` blijven altijd staan: dat is de anti-hik-knop en die kost
  /// niets.
  Future<void> zetVooruitlezen({required int secs}) async {
    if (secs == _vooruit) return;
    _vooruit = secs;
    await _zetVooruitlezen(secs: secs);
  }

  Future<void> _zetVooruitlezen({int secs = 300}) async {
    final p = _player.platform;
    if (p is! NativePlayer) return;
    try {
      // Aanzetten in plaats van 'auto': auto laat het van de bron afhangen, en een LAN-stream ziet
      // er voor mpv uit als een lokaal bestand dat geen cache nodig heeft.
      await p.setProperty('cache', 'yes');
      // Vijf minuten vooruit. Bij audio is dat een handvol megabytes.
      await p.setProperty('cache-secs', '$secs');
      await p.setProperty('demuxer-readahead-secs', '$secs');
      // En de leesbuffer van de stroom zelf omhoog (standaard 128 kB): op een schokkerige
      // verbinding scheelt dat het aantal keren dat er helemaal niets binnenkomt.
      await p.setProperty('stream-buffer-size', '4MiB');
      // Een tv heeft weinig geheugen en leest van de pc in hetzelfde huis: de helft vooruit, en kort terug. De rest van
      // de toestellen houdt de 64 MB van [_player], vooruit én terug (18-12-2026, de Shield: 40 MB na tien nummers).
      if (isTv) {
        await p.setProperty('demuxer-max-bytes', '${32 << 20}');
        await p.setProperty('demuxer-max-back-bytes', '${8 << 20}');
      }
      // De draad weer oppakken als de lijn wegvalt. Zie [kStroomHerstelOpties] voor de meting.
      // Dit gaat naar de STROOM-laag (`stream-lavf-o`); media_kit zet zelf alleen `demuxer-lavf-o`,
      // dus er wordt hier niets van hem overschreven.
      await p.setProperty('stream-lavf-o', kStroomHerstelOpties);
    } catch (e) {
      _log?.line('vooruitlezen niet ingesteld: $e');
    }
  }
  List<Track> _original = [];
  List<Track> _order = [];
  int _index = -1;

  // Radio / Smart Shuffle
  List<RadioItem> _radio = [];
  int _radioIndex = -1;
  int _radioGen = 0; // bumped on every (re)open so a stale async open aborts
  @override
  bool radioMode = false;
  String radioStatus = '';
  Future<String?> Function(String artist, String title)? resolver;
  @override
  Future<List<RadioItem>> Function()? radioExtend; // fetch more items to keep radio endless
  bool _extending = false;
  int _radioSession = 0; // bumped per playRadio() so a stale extend can't pollute a new radio
  @override
  List<RadioItem> get radioQueue => _radio;

  /// Het eerstvolgende radionummer dat al klaarstaat (gehaald of van jou), of null — voor "Hierna" op de zonekaart. De
  /// melding van een radio noemt alleen het spelende nummer ([_saveProgress]); dit gaat er apart bij (zones, 24-10-2026).
  Track? get radioVolgend {
    if (!radioMode) return null;
    for (var i = _radioIndex + 1; i < _radio.length; i++) {
      final r = _radio[i];
      if (!r.failed && r.local != null) return r.local;
    }
    return null;
  }
  @override
  int get radioIndex => _radioIndex;

  /// De radio is voorbij. Precies één keer, hoe je hem ook verlaat.
  ///
  /// **Waarom een haak en geen `if` op de vijf plekken.** Een radio wordt niet afgesloten, hij houdt
  /// gewoon op: een nummer aantikken, naar een speaker sturen, "Shuffle alles", een adres afspelen,
  /// of de app opnieuw starten — vijf plekken die alle vijf `radioMode` op false zetten. Wie daar iets
  /// aan wil hangen (opruimen, een overzicht tonen) moet dat vijf keer doen, en dan denkt er vroeg of
  /// laat eentje niet aan. Vandaar [_verlaatRadio], die alle vijf aanroepen.
  @override
  void Function(List<RadioItem> gespeeld)? bijRadioEinde;

  /// De hoes van wat er NU speelt.
  ///
  /// Een setter en geen kaal veld, en dat is de hele reden dat dit hier staat: elke plek die de hoes
  /// wisselt — een nummer openen, een wachtrij aannemen, een speaker de muziek overnemen — hoort
  /// meteen ook de KLEUR van die hoes te laten uitrekenen. Als veld moest elk van die acht plekken
  /// daar zelf aan denken, en dan denkt er vroeg of laat eentje niet aan.
  @override
  Uint8List? get currentCover => _hoesNu;
  Uint8List? _hoesNu;

  set currentCover(Uint8List? bytes) {
    if (identical(bytes, _hoesNu)) return;
    _hoesNu = bytes;
    // De kleur van de vorige plaat hoort niet bij deze. Liever even geen was dan de verkeerde.
    wasKleur = null;
    hoesVlekken = const [];
    if (bytes != null) unawaited(_wasUitHoes(bytes));
  }

  /// De hoofdkleur van de hoes die nu speelt, als ARGB — of null.
  ///
  /// **Waarom hier en niet per scherm.** Het speelscherm, de spelerbalk onderaan en de smalle balk op
  /// een telefoon willen alle drie dezelfde kleur, en het uitrekenen ervan decodeert een plaatje van
  /// soms vijf megabyte. Drie schermen die dat elk apart doen is drie keer datzelfde werk én drie
  /// antwoorden die kunnen verschillen — precies wat er in ronde 2 dreigde te ontstaan.
  ///
  /// Null bij een zwart-witte hoes; zie `dominantColour`. Geen was is beter dan een grijze.
  @override
  int? wasKleur;

  /// De kleurvlekken van de hoes die nu speelt, voor het glas van de balk (zie `hoesVlekken` in
  /// artwork.dart). Leeg zolang ze er niet zijn, of als de hoes geen kleur heeft.
  @override
  List<HoesVlek> hoesVlekken = const [];

  Future<void> _wasUitHoes(Uint8List bytes) async {
    ({int? kleur, List<HoesVlek> vlekken}) uit;
    try {
      uit = await kleurEnVlekkenBuitenDeTekendraad(bytes);
    } catch (_) {
      return; // een hoes die niet te lezen is laat de schermen gewoon zoals ze waren
    }
    // Er speelt intussen iets anders: dit antwoord is van de vorige plaat.
    if (!identical(bytes, _hoesNu)) return;
    if (uit.kleur == wasKleur && uit.vlekken.isEmpty && hoesVlekken.isEmpty) return;
    wasKleur = uit.kleur;
    hoesVlekken = uit.vlekken;
    notifyListeners();
  }

  @override
  bool shuffle = false;
  @override
  RepeatMode repeat = RepeatMode.off;

  @override
  bool playing = false;
  @override
  Duration position = Duration.zero;

  /// Wanneer [position] het laatst gemeld werd (microseconden, klok van dit toestel).
  int _positieOp = 0;

  /// De snelheid waarmee er nu gespeeld wordt (1.0 = gewoon). Zie [zetSnelheid].
  double snelheid = 1.0;

  /// De plek in het nummer op dit moment, tot op de milliseconde: de laatste melding van mpv plus de
  /// tijd sindsdien (bij de huidige [snelheid]). mpv meldt zijn plek in stapjes; voor samen spelen
  /// (groeperen, stap 3.2) is dat te grof.
  @override
  Duration get positieNauwkeurig {
    if (!playing || _positieOp == 0) return position;
    final sinds = DateTime.now().microsecondsSinceEpoch - _positieOp;
    if (sinds <= 0 || sinds > 2000000) return position;
    return position + Duration(microseconds: (sinds * snelheid).round());
  }

  /// Iets sneller of trager spelen, om bij te sturen als toestellen samen spelen (stap 3.2). mpv houdt
  /// de toonhoogte gelijk.
  @override
  Future<void> zetSnelheid(double v) async {
    if ((v - snelheid).abs() < 0.0005) return;
    // Eerst vastleggen waar we nu zijn, anders rekent [positieNauwkeurig] met de nieuwe snelheid terug.
    position = positieNauwkeurig;
    _positieOp = DateTime.now().microsecondsSinceEpoch;
    snelheid = v;
    await _player.setRate(v);
  }
  @override
  Duration duration = Duration.zero;

  /// De speaker die de muziek heeft, gezet door main. Zie [Speakerbediening].
  ///
  /// Null op een toestel dat nooit cast; niet-null maar `isCasting == false` zodra er een speaker
  /// gekozen KAN worden. Alleen dat tweede geval leidt bediening om.
  Speakerbediening? speaker;

  /// De speaker als hij de muziek op dit moment ook echt heeft.
  Speakerbediening? get _bijSpeaker => bedienVia(speaker);

  /// Resolves an album cover for a track (set by main to LibraryStore.coverForTrack)
  /// so the flat Tracks queue shows the right cover per song.
  Uint8List? Function(Track)? coverResolver;

  /// Looks a queued track up again by path (set by main to LibraryStore.trackByPath), so a
  /// correction reaches what is playing. See [refreshTracks].
  Track? Function(String path)? trackResolver;

  /// The library's "something a track is CALLED has changed" counter. See [refreshTracks] for why
  /// this is a counter and not a comparison.
  int Function()? metaRevOf;
  int _seenMetaRev = -1;

  /// How many times [refreshTracks] actually walked the queue. The point of the counter above is
  /// that this stays near zero while covers stream in; a test that cannot see it cannot prove that.
  @visibleForTesting
  int remapCount = 0;

  /// Last step before a path is handed to libmpv. Identity on the machine that owns the music; on
  /// a Mac or an iPad it turns a library path into a stream URL carrying the pairing token.
  ///
  /// It happens HERE, and not in the stored path, because the path is the identity key for
  /// favourites, playlists and resume: baking a token into it would break all three the moment you
  /// paired again, and would write the key for your library into a plain file on disk.
  String Function(String path) mediaResolver = (p) => p;

  /// Where we are, for the other devices. Set by main to the LAN sharing store, so pausing here
  /// and carrying on from the iPad works in both directions. Called on the same throttle as the
  /// local resume file — every few seconds, and always on pause or a track change.
  void Function(Track track, Duration position, bool playing, List<Track> queue, int index)?
      onProgress;

  /// A track was actually LISTENED TO — feeds the shared play counts and "recently played".
  ///
  /// **Niet meer bij het openen.** Tot 28-08-2026 vuurde dit in [_openCurrent], dus doorskippen op
  /// zoek naar iets telde vol mee — en die telling is precies wat de shuffle gebruikt om te bepalen
  /// wat je vaak gehoord hebt. Zie [_telMee] en [telMeeAlsGespeeld].
  void Function(Track track)? onPlayed;

  /// Hoe vaak en hoe lang geleden een nummer geklonken heeft. Ingehangen vanuit main.dart; null op
  /// een toestel zonder gedeelde staat, en dan is de shuffle gewoon gelijk gewogen.
  Speelstand? Function(Track track)? speelstandVan;

  /// Wat je duim er nog bij optelt: groen zwaarder, rood lichter.
  ///
  /// Een FACTOR en geen oordeel, en dat is bewust: zo hoeft de speler niets van duimen te weten en
  /// blijft `oordeelBonus` op één plek staan. main.dart hangt hem erin.
  double Function(Track track)? oordeelWeging;

  /// Wanneer een nummer het laatst op een van je toestellen opende (ms sinds 1970), gehoord of overgeslagen — of null.
  /// Binnen `kSchudWeg` komt het in elke shuffle achteraan ([recentFactor], Saber 31-10-2026). Ingehangen vanuit
  /// main.dart (`Speelstanden.geopendOp`).
  int? Function(Track track)? geopendOp;

  /// Een nummer opent hier (ook als het straks overgeslagen wordt): main.dart meldt het aan de pc
  /// (`Speelstanden.geopend`), zodat de shuffles op de andere toestellen het naar achteren schuiven.
  void Function(Track track)? bijGeopend;

  /// Je koos zelf iets, hier of via de speaker van dit toestel: de rij, en de plek die je aantikte (-1: een shuffle van de hele
  /// rij). main.dart meldt het voor je smaak (`Speelstanden.zelfGekozen`). Overnemen van een ander toestel telt niet.
  void Function(List<Track> rij, int plek)? bijZelfGekozen;

  /// Was dit nummer deze ronde al aan de beurt, op een van je toestellen (`Speelstanden.alAanDeBeurt`)? Null: onbekend
  /// (een pc die nog geen ronde kent). Wat nog niet aan de beurt was, komt in elke shuffle eerst ([schudLaag]; Saber,
  /// 11-12-2026: "eerst alles één keer").
  bool? Function(Track track)? alAanDeBeurt;

  /// Hoe zwaar overslaan nog weegt, als factor op de weging (`Speelstanden.overslaanFactor`, [overslaanFactor]).
  double Function(Track track)? overslaanVan;

  /// Een nummer in een shuffle werd overgeslagen ([telAlsOvergeslagen]): main.dart meldt het aan de pc
  /// (`Speelstanden.overgeslagen`), zodat het een tijd verder weg schuift — op elk toestel.
  void Function(Track track)? bijOvergeslagen;

  /// Een lijst die geschud wordt, was deze ronde al helemaal aan de beurt ([alAanDeBeurt]): main.dart begint een nieuwe
  /// ronde als het om alles gaat (de hele bibliotheek, of alles wat op dit toestel staat), niet bij een album.
  void Function(List<Track> lijst)? bijRondeOm;

  /// De ronde als laag voor de trekking ([gewogenVolgorde]), of null zonder [alAanDeBeurt].
  int Function(Track)? get schudLaag => schudLaagVan(alAanDeBeurt);

  /// [bijRondeOm] als in [lijst] niets meer staat dat deze ronde nog niet aan de beurt was ([rondeOm]).
  void _rondeOmIn(List<Track> lijst) {
    if (bijRondeOm != null && rondeOm(lijst, alAanDeBeurt)) bijRondeOm?.call(lijst);
  }

  /// Wat er deze sessie geopend werd, ongeacht of het als beluisterd telde. Zie [_gewichtVanNummer].
  final Set<String> _geopendDezeSessie = {};

  /// Opgetelde luistertijd van het lopende nummer — niet de stand van de teller.
  ///
  /// **Dat verschil is de hele reparatie.** Naar de stand kijken telt een nummer mee dat je op 80%
  /// opendraaide en meteen wegklikte, en telt een nummer níét mee dat je twee keer half hoorde.
  Duration _geluisterd = Duration.zero;
  Duration? _vorigePositie;
  bool _geteld = false;

  /// Een sprong groter dan dit is geen luisteren maar slepen.
  ///
  /// Ruim genomen, want de twee voedingen tikken heel verschillend: libmpv stuurt tien tot dertig
  /// keer per seconde, een speaker om de twee seconden. Vijf seconden vangt allebei en laat een
  /// echte sprong door de balk er niet doorheen.
  static const _maxStap = Duration(seconds: 5);

  /// Een tik luistertijd erbij, en melden zodra het genoeg is.
  void _telMee(Duration nu) {
    final vorig = _vorigePositie;
    _vorigePositie = nu;
    if (vorig == null) return;
    final stap = nu - vorig;
    // Terug gesleept, of een gat: geen van beide is geluisterde tijd.
    if (stap <= Duration.zero || stap > _maxStap) return;
    // Ook na het meetellen door: het schudlogboek ([bijNummerVoorbij]) wil weten hoe lang je echt luisterde, niet tot
    // waar het meetelde. Melden ([onPlayed]) gebeurt nog steeds één keer.
    _geluisterd += stap;
    final duur = duurErgens;
    if (duur > Duration.zero) _telDuur = duur;
    if (_geteld || !telMeeAlsGespeeld(geluisterd: _geluisterd, duur: duurErgens)) return;
    _geteld = true;
    final t = current;
    if (t != null) onPlayed?.call(t);
  }

  /// De teller op nul, bij elk nummer dat werkelijk nieuw is. Eerst nog melden hoe lang het vorige klonk
  /// ([bijNummerVoorbij]), met waar het stond toen het begon.
  void _nieuwVoorDeTelling(Track? t) {
    final vorig = _telNummer;
    final w = _waaromVerder;
    _waaromVerder = null;
    final waarom = redenBijWissel(w, DateTime.now());
    if (vorig != null) {
      bijNummerVoorbij?.call(vorig,
          plek: _telPlek,
          lengte: _telLengte,
          shuffle: _telInSchud,
          generatie: _telGeneratie,
          geluisterd: _geluisterd,
          duur: _telDuur,
          waarom: waarom,
          zelf: _telZelf);
      // Terug in dezelfde rij ("vorige"): je wou het vorige nog eens, je sloeg dit niet over.
      final terug = _telLengte == _order.length && _index >= 0 && _index < _telPlek;
      if (telAlsOvergeslagen(
          inSchud: _telInSchud,
          geluisterd: _geluisterd,
          duur: _telDuur,
          waarom: waarom,
          terug: terug,
          zelfGekozen: _telZelf)) {
        bijOvergeslagen?.call(vorig);
      }
    }
    _telNummer = t;
    _telZelf = t != null && _zelfGekozen.remove(t.path);
    _telPlek = _index;
    _telLengte = _order.length;
    _telInSchud = shuffle && !radioMode;
    _telGeneratie = _schudGeneratie;
    _telDuur = null;
    _geluisterd = Duration.zero;
    _vorigePositie = null;
    _geteld = false;
    if (t != null) {
      // Wat hier opent, klinkt hier: de overname ([markeerOvergenomen]) is voorbij.
      _overgenomenPad = null;
      _geopendDezeSessie.add(t.path);
      _geopendHierOp[t.path] = DateTime.now().millisecondsSinceEpoch;
      bijGeopend?.call(t);
      // Het laatste nummer van de ronde opende: dan begint de volgende nu, niet pas bij de volgende "Shuffle alles" — wat
      // tot dan klonk, hoort al bij de nieuwe ronde.
      if (shuffle && !radioMode) _rondeOmIn(_order);
    }
  }

  /// Wanneer elk nummer HIER het laatst opende (ms), voor [klaarstaandWeg].
  final Map<String, int> _geopendHierOp = {};

  /// Het klaarstaande nummer naar achteren als het intussen elders opende ([klaarstaandWeg]). Waar of het verschoof.
  bool _klaarstaandElders() {
    final t = current;
    if (t == null || !shuffle || radioMode) return false;
    if (!klaarstaandWeg(
        geopendOp: geopendOp?.call(t),
        hierOp: _geopendHierOp[t.path],
        plek: position,
        nuMs: DateTime.now().millisecondsSinceEpoch)) {
      return false;
    }
    final uit = klaarstaandNaarAchteren(_nu);
    if (identical(uit, _nu) || uit.volgorde.length != _order.length) return false;
    _log?.line('KLAARSTAAND NAAR ACHTEREN — ${t.title}: opende intussen elders');
    _pas(uit);
    return true;
  }

  /// Het nummer dat hier klaarstond toen een ander toestel deze muziek overnam ([markeerOvergenomen]).
  String? _overgenomenPad;

  /// Een ander toestel nam de muziek van hier over ("Hier verder" daar, of de pc verplaatste haar; verder_luisteren.dart)
  /// terwijl [pad] hier klaarstond — of het klaarstaande nummer als [pad] null is. Wie hier daarna weer op afspelen
  /// drukt, hoort het volgende: dit klonk daar al ([_overgenomenWeg]).
  ///
  /// **Waarom (Saber, 06-11-2026).** Op 04-11 nam de Shield om 17:13 de shuffle van de gsm over midden in TLC — No
  /// Scrubs en speelde het uit; om 18:56 ging de gsm verder met... No Scrubs. [klaarstaandWeg] keek alleen naar een
  /// nummer dat nog niet begonnen was.
  void markeerOvergenomen([String? pad]) {
    final t = current;
    if (t == null || radioMode || (pad != null && pad != t.path)) return;
    _overgenomenPad = t.path;
    unawaited(_saveProgress(force: true));
  }

  /// Hier staat nu de stand van het toestel dat overnam (verder_luisteren.dart, volgen): de markering van
  /// [markeerOvergenomen] geldt niet meer — afspelen gaat verder waar dat toestel was, niet een nummer verder.
  void vergeetOvergenomen() {
    if (_overgenomenPad == null) return;
    _overgenomenPad = null;
    unawaited(_saveProgress(force: true));
  }

  bool _overgenomenWeg() {
    final t = current;
    if (t == null || t.path != _overgenomenPad || !shuffle || radioMode) return false;
    _overgenomenPad = null;
    final uit = klaarstaandNaarAchteren(_nu);
    if (identical(uit, _nu) || uit.volgorde.length != _order.length) return false;
    _log?.line('OVERGENOMEN NAAR ACHTEREN — ${t.title}: speelde verder op een ander toestel');
    _pas(uit);
    return true;
  }

  /// Wat in de lopende shuffle nog moet komen en de laatste [kSchudWeg] ergens opende, naar achteren
  /// ([recentGeopendInRij]): na een herstart ([restore]) en als de pc zijn `geopend` geeft (main.dart, `haalFavorieten`
  /// — bij het opstarten, bij het openen van de app en als de pc er weer is). Hoeveel er achteraan staan.
  int haalGeopendIn({String waarom = 'van de pc'}) {
    final op = geopendOp;
    if (op == null || !shuffle || radioMode || _order.isEmpty) return 0;
    final paden = recentGeopendInRij(_nu, op, nuMs: DateTime.now().millisecondsSinceEpoch);
    final uit = naarAchterenLijst(_nu, paden);
    if (identical(uit.volgorde, _order)) return 0;
    _log?.line('NAAR ACHTEREN $waarom — ${paden.length} nummers die de laatste 3 dagen ergens openden');
    _pas(uit);
    return paden.length;
  }

  /// Het schudlogboek (schudlog.dart; Saber, 25-10-2026: "hou vanaf nu ook een log bij van alle shuffels die ik doe van
  /// de hele bibliotheek"): een nieuwe geschudde volgorde. [vanaf]: zoveel stonden al vast (wat al klonk, bij het
  /// shuffle-icoontje). [generatie] hoort bij [bijNummerVoorbij].
  void Function(List<Track> volgorde, {required String hoe, int vanaf, required int generatie})? bijSchudden;

  /// Een geschudde wachtrij die hier verder speelt zonder dat hier geschud werd: terug na een herstart ([restore]), of
  /// overgenomen van een ander toestel ([neemOver]). Zonder dit volgde het schudlogboek alleen wat in dit proces geschud
  /// werd (Saber, 26-10-2026: "Oe zit het met men shuffle? Log ?" — na de update en "Hier verder" op de Shield stond er
  /// niets meer in schud.log). Een eigen trekking, want wat hiervoor in dit proces speelde hoort er niet bij.
  void Function(List<Track> volgorde, {required String hoe, int vanaf, required int generatie})? bijHervatten;

  /// Waarom het huidige nummer verlaten wordt, als dat niet je eigen tik in de app is ([verderOmdat]): voor het
  /// schudlogboek ([bijNummerVoorbij]). Saber, 30-11-2026: *"Daarnet skipte men song le Lien zomaar"* — op de pc stond
  /// alleen "overgeslagen na 0:58", de reden alleen in speler.log op de telefoon, en die was onderweg niet te lezen.
  /// Met de tijd erbij: een reden die niet binnen [kVerderGeldig] bij een wissel hoort, hoort er niet bij.
  ({String reden, DateTime op})? _waaromVerder;

  /// Het volgende nummer komt er niet door een tik in de app maar om [reden] ([kVerderMediaknop] …).
  void verderOmdat(String reden) => _waaromVerder = (reden: reden, op: DateTime.now());

  /// Een nummer is voorbij (het volgende begint): hoe lang je luisterde, en waar het stond toen het begon.
  void Function(Track t,
      {required int plek,
      required int lengte,
      required bool shuffle,
      required int generatie,
      required Duration geluisterd,
      Duration? duur,
      String? waarom,
      bool zelf})? bijNummerVoorbij;

  /// Nummers die je zelf in de rij zette of aantikte ([speelNuMetRest], [speelHierna], [zetAchteraan], [springNaar], de
  /// aangetikte van [playQueue]) en die nog moeten openen; [_telZelf]: het nummer dat nu klinkt, was er zo een. Zie
  /// [telAlsOvergeslagen].
  final Set<String> _zelfGekozen = {};
  bool _telZelf = false;

  /// Welke trekking het is: elke shuffle één verder. Een nummer draagt de trekking van toen het begon.
  int _schudGeneratie = 0;
  Track? _telNummer;
  int _telPlek = 0, _telLengte = 0, _telGeneratie = 0;
  bool _telInSchud = false;
  Duration? _telDuur;

  /// Het hapert. Ingehangen vanuit main.dart, precies zoals [mediaResolver] en [onProgress].
  ///
  /// De speler leert hiermee niets over instellingen — hij meldt alleen dát het misging, en wat
  /// daar dan mee gebeurt (één sport lager voor deze sessie) staat in `netsoort.dart`. Twee
  /// aanroepers: de stilstandwacht, en een stroom die afbreekt voordat het nummer op is.
  void Function()? onHapering;

  /// Wie kan navragen wat er mis is met een nummer dat op de PC staat, of null op de pc zelf.
  ///
  /// [_redenUitBestand] kan alleen kijken naar een bestand op deze machine. Op de telefoon is het
  /// pad een stroomadres, en daar bleef het dus bij mpv's eigen woord — terwijl de pc de bytes voor
  /// zich had liggen. Dit is die vraag, in één draad: url erin, een zin eruit of null.
  Future<String?> Function(String url)? vraagDeBron;

  /// Eén regel in `speler.log`, voor wie buiten deze klasse iets weet wat bij de speler hoort.
  ///
  /// Het vooruithalen gebeurt in main.dart — die kent de winkel en de netsoort — maar het HOORT op
  /// dezelfde tijdlijn als de onderbrekingen en de mislukte openingen. Zonder dat is een sportsessie
  /// achteraf weer een zwarte doos: je ziet dan wel dat een nummer niet openging, maar niet of het
  /// volgende al binnen was.
  void logRegel(String regel) => _log?.line(regel);

  /// Het volgende nummer alvast laten klaarzetten op de pc. Ingehangen vanuit main.dart, dat er een
  /// `HEAD` op doet: de server zet dan de hele omzetting klaar en stuurt alleen de kop terug.
  ///
  /// **Dit is de maatregel die het wachten tussen nummers wegneemt.** Staat er een plafond op de
  /// URL, dan moet de pc het bestand eerst helemaal omzetten voordat er één byte vertrekt — een paar
  /// seconden per nummer. Door dat bij het openen van nummer N alvast voor N+1 te vragen wacht je
  /// één keer, bij het aanzetten, en daarna nooit meer.
  void Function(String url)? onKlaarzetten;

  /// Het volgende nummer alvast op de telefoon laten halen. Ingehangen vanuit main.dart, dat weet
  /// of dit toestel op mobiele data zit en waar de tijdelijke kopieën staan — zie `vooruithalen.dart`.
  ///
  /// Anders dan [onKlaarzetten], dat de pc alleen laat omzetten: dit haalt de bytes zelf, zodat een
  /// gat in de verbinding op de wissel naar het volgende nummer geen stilte meer wordt.
  void Function(Track? huidig, Track? volgende)? onVooruithalen;

  /// Staat er een plafond op de lijn, dan zet de pc eerst om en staat de teller even op 0:00.
  bool _omzetten = false;

  /// Wat er WERKELIJK over de lijn komt, of null als het bestand onveranderd verstuurd wordt.
  ///
  /// Voor het scherm. Zonder dit staat er op "Nu speelt" onveranderd wat het bestand is — "FLAC ·
  /// 24/96" — terwijl je pc onderweg 16/44.1 stuurt, en dan is er geen enkele manier om te zien dat
  /// de zuinige stand werkt. Zie `grensUitUrl`.
  ({int rate, int bits})? stroomGrens;

  /// Naar welke kwaliteit een kopie OP HET TOESTEL omgezet werd, of null. Ingehangen vanuit main.dart.
  ///
  /// Het vooruit gehaalde volgende nummer is al omgezet toen het binnenkwam, maar speelt als pad op
  /// het toestel — daar staat geen `maxRate=` in. Zonder deze vraag stond er dan weer "FLAC · 24/96"
  /// boven een kopie van 16/44.1. Zie `OfflineTrack.grens`.
  ({int rate, int bits})? Function(String path)? kopieGrens;

  /// Waar het geopende nummer vandaan komt ([Herkomst]); null op de pc zelf, of zolang niemand het zegt.
  Herkomst? herkomst;

  /// Wie dat bepaalt uit het adres dat mpv krijgt (main.dart): een pad op het toestel, of een stroom van de pc.
  Herkomst? Function(String adres)? herkomstVan;

  /// Speelt dit toestel nu alleen wat erop staat? Op mobiele data wel (Saber, 02-11-2026: "Buiten alleen gsm" — geen
  /// mobiele data voor muziek); dan slaat het openen een stroom van de pc over ([_openCurrent]). Ingehangen vanuit main.dart.
  bool Function()? alleenHier;

  /// Het eerste nummer vanaf plek [van] in de rij dat op dit toestel staat ([mediaResolver] geeft dan een pad), of null.
  int? _eerstHierVanaf(int van) =>
      eersteHierVanaf(_order, van, (t) => !stroomtVanDePc(mediaResolver(_speelPad(t.path))));

  /// Gelijk volume: de versterking voor een nummer. Ingehangen vanuit main.dart, waar de bibliotheek
  /// en de instellingen zitten (zie luidheid_winkel.dart `bijstellingVoorNummer`). Null = uit.
  Bijstelling Function(Track t, {required List<Track> rij, required int plek, required bool opVolgorde})?
      luidheidVoor;

  /// Wat er berekend is voor het nummer dat nu opent — voor het blad.
  Bijstelling? luidheidNu;

  /// Wat de on_load-haak WERKELIJK aan mpv gaf. Dit toont het merk op Nu speelt, en niet [luidheidNu]:
  /// een merk dat "−3,4 dB" zegt boven een nummer dat op 0 dB speelt is het slechtste wat kan.
  @override
  Bijstelling? luidheidToegepast;

  /// Kent deze mpv `replaygain-fallback` niet? Dan zegt de instelling dat.
  bool luidheidWerktNiet = false;

  /// Adres → versterking, zodat de haak per bestand de juiste waarde vindt, ook bij snel doorklikken
  /// (de haak van nummer A kan pas lopen nadat B al vastgelegd is). Hooguit de laatste ~8. Een
  /// oudere waarde voor hetzelfde bestand uit een andere context (album of nummer) is veilig: beide
  /// zijn met de eigen piek van dat nummer berekend — dus niet "corrigeren" naar per nummer.
  final Map<String, ({double db, String titel, Bijstelling b})> _luidheidPerAdres = {};
  String? _adresNu;
  double _luidheidGezet = 0;

  Stilstandwacht _wacht = Stilstandwacht();

  /// De bron zoals libmpv hem krijgt, plus het geduld dat daarbij hoort.
  ///
  /// **Waarom het geduld hieraan hangt.** Een 24/192 van vijf minuten is zo'n 180 MB, en die moet
  /// helemaal omgezet zijn voor er één byte vertrekt. Op een kerngezonde pc duurt dat tien tot
  /// twintig seconden — en dat is precies het beeld waar de wacht na tien seconden "Er komt geen
  /// geluid" over zou roepen. Vandaar vijfentwintig zodra er een plafond in de URL staat.
  String _bron(String path) {
    final speelPad = _speelPad(path);
    final url = mediaResolver(speelPad);
    final opDeLijn = grensUitUrl(url);
    // Het geduld hoort alleen bij de lijn: een kopie op het toestel hoeft niemand meer om te zetten.
    // Een stroom met EQ-profiel (Speaker & Room DSP) zet de pc ook eerst om.
    _omzetten = opDeLijn != null || eqUitUrl(url) != null;
    // De kopie van wat er SPEELT (een versie, kopie_versie.dart), niet van het nummer: een LP-kopie in cd-kwaliteit
    // heet anders "24/96".
    stroomGrens = opDeLijn ?? (url.startsWith('http') ? null : kopieGrens?.call(speelPad));
    herkomst = herkomstVan?.call(url);
    _wacht = Stilstandwacht(
        geduld: Duration(seconds: _omzetten ? 25 : 10));
    return url;
  }

  /// Gelijk volume: reken de versterking voor [t] uit en leg hem vast onder het adres dat mpv zo
  /// krijgt. Toegepast wordt hij pas in [_luidheidHaak], vóór het laden van dat bestand — nooit op het
  /// uitgaande nummer. Met het VERSE Track uit de bibliotheek: de wachtrij kan een oud object houden
  /// (remapQueue vervangt alleen bij een andere weergave), en een betere versie die op hetzelfde
  /// bestand landde heeft een andere grootte en dus een andere meting.
  void _zetLuidheid(Track t,
      {required String adres, required List<Track> rij, required int plek, required bool opVolgorde}) {
    // De versie die speelt (versies.dart) heeft haar eigen meting: een vinylrip staat zelden even luid als de cd.
    final speel = _speelPad(t.path);
    final vers = trackResolver?.call(speel) ?? (speel == t.path ? null : trackResolver?.call(t.path)) ?? t;
    final f = luidheidVoor;
    final b = f == null ? Bijstelling.nul : f(vers, rij: rij, plek: plek, opVolgorde: opVolgorde);
    luidheidNu = b;
    _onthoudLuidheid(adres, b, vers.title);
  }

  void _onthoudLuidheid(String adres, Bijstelling b, String titel) {
    final k = adresSleutel(adres, kleineLetters: padenZijnHoofdletterOngevoelig);
    _luidheidPerAdres.remove(k);
    _luidheidPerAdres[k] = (db: b.db, titel: titel, b: b);
    while (_luidheidPerAdres.length > 8) {
      _luidheidPerAdres.remove(_luidheidPerAdres.keys.first);
    }
  }

  /// mpv's on_load-haak: draait nadat het vorige nummer gestopt is en vóór het nieuwe bestand opent
  /// (media_kit wacht de haken af vóór `mpv_hook_continue`). Zoekt de versterking op onder mpv's eigen
  /// `path` — op Windows `\\?\D:\…`, vandaar [adresSleutel] aan beide kanten — en schrijft hem als
  /// `replaygain-fallback` (met `replaygain=no`: één vermenigvuldiging op de uitgangsversterking, los
  /// van het volume en de demping). Onbekend adres → 0 dB: het enige getal dat voor elk bestand veilig
  /// is. Kort: geen andere await dan get/setProperty, want elk laden wacht hierop.
  Future<void> _luidheidHaak() async {
    final p = _player.platform;
    if (p is! NativePlayer) return;
    try {
      final pad = await p.getProperty('path');
      final k = adresSleutel(pad, kleineLetters: padenZijnHoofdletterOngevoelig);
      final w = _luidheidPerAdres[k];
      if (w == null) _log?.line('LUIDHEID onbekend adres $k');
      // Bit-perfect: niets aan het signaal, ook geen gelijk volume.
      final db = luidheidVoorStand(_stand, w?.db ?? 0.0);
      if (db != _luidheidGezet) await p.setProperty('replaygain-fallback', db.toStringAsFixed(2));
      final terug = await p.getProperty('replaygain-fallback');
      final gelezen = double.tryParse(terug);
      // Onleesbaar teruggelezen = onbekend wat mpv heeft; NaN zorgt dat de volgende haak altijd schrijft.
      _luidheidGezet = gelezen ?? double.nan;
      _adresNu = k;
      luidheidToegepast = gelezen == null
          ? const Bijstelling(0, Bijstelbron.mpvWeigert)
          : (w == null ? const Bijstelling(0, Bijstelbron.onbekendAdres) : (db == w.db ? w.b : Bijstelling.nul));
      _log?.line('LUIDHEID ${db.toStringAsFixed(2)} dB ${w?.b.bron.name ?? 'onbekend'}'
          '${(w?.b.alsAlbum ?? false) ? ' album' : ''} — ${w?.titel ?? ''} — mpv=$terug');
      notifyListeners();
    } catch (e) {
      _log?.line('LUIDHEID haak faalde: $e');
      // Niet de versterking van het vorige nummer laten staan — bij twijfel onaangeroerd.
      if (_luidheidGezet != 0) {
        try {
          await p.setProperty('replaygain-fallback', '0.00');
          _luidheidGezet = 0;
        } catch (_) {}
      }
      luidheidToegepast = const Bijstelling(0, Bijstelbron.mpvWeigert);
    }
  }

  /// Eén keer bij het maken van de speler: tags in de bestanden NIET gebruiken (die hebben geen ware
  /// piek, een ander referentieniveau, en een verzamel-albumgain klopt niet meer na herindelen), en de
  /// haak inhangen. Niet `replaygain-fallback=0` zetten: dat zou een vroege eerste waarde overschrijven.
  Future<void> _zetLuidheidBasis() async {
    final p = _player.platform;
    if (p is! NativePlayer) return;
    try {
      await p.setProperty('replaygain', 'no');
      final rg = await p.getProperty('replaygain');
      final fb = await p.getProperty('replaygain-fallback');
      if (rg.isEmpty || fb.isEmpty) {
        luidheidWerktNiet = true;
        _log?.line('LUIDHEID mpv kent replaygain niet (replaygain="$rg", fallback="$fb")');
      }
      p.onLoadHooks.add(_luidheidHaak);
    } catch (e) {
      luidheidWerktNiet = true;
      _log?.line('LUIDHEID basis niet ingesteld: $e');
    }
  }

  /// De instelling (of de albumschakelaar) veranderde: meteen toepassen op wat nu speelt — dat is de
  /// A/B-knop. mpv neemt het over vanaf de volgende uitgangsperiode (UPDATE_VOL), van de ene geldige
  /// waarde naar de andere zonder tussenwaarden. Nieuwe metingen of een nieuwe catalogus veranderen
  /// nooit midden in een nummer; alleen deze bewuste keuze.
  Future<void> herzieLuidheid() async {
    final t = current;
    final adres = _adresNu;
    final p = _player.platform;
    if (t == null || adres == null || p is! NativePlayer) return;
    final vers = trackResolver?.call(t.path) ?? t;
    final f = luidheidVoor;
    final b = f == null
        ? Bijstelling.nul
        : f(vers,
            rij: radioMode ? [vers] : _order,
            plek: radioMode ? 0 : _index,
            opVolgorde: !shuffle && !radioMode);
    luidheidNu = b;
    _luidheidPerAdres[adres] = (db: b.db, titel: vers.title, b: b);
    try {
      final db = luidheidVoorStand(_stand, b.db);
      await p.setProperty('replaygain-fallback', db.toStringAsFixed(2));
      final terug = await p.getProperty('replaygain-fallback');
      final gelezen = double.tryParse(terug);
      _luidheidGezet = gelezen ?? double.nan;
      luidheidToegepast = gelezen == null ? const Bijstelling(0, Bijstelbron.mpvWeigert) : (db == b.db ? b : Bijstelling.nul);
      _log?.line('LUIDHEID ${b.db.toStringAsFixed(2)} dB ${b.bron.name} (omgezet) — ${vers.title} — mpv=$terug');
    } catch (e) {
      _log?.line('LUIDHEID omzetten faalde: $e');
    }
    notifyListeners();
  }

  /// The queue as it will actually play, shuffle applied.
  ///
  /// Een venster op de rij, geen kopie (19-11-2026): `List.unmodifiable` kopieerde bij elke aanroep alle 2000
  /// nummers van een Shuffle alles, en het wachtrijpaneel vroeg hem bij elke hertekening. De rij zelf wordt bij
  /// een wijziging vervangen (`_pas`), dus een nieuw venster volgt vanzelf; alleen een betere versie van een
  /// nummer wordt ter plaatse ingezet.
  @override
  List<Track> get queueTracks {
    final o = _order;
    if (!identical(o, _rijVan)) {
      _rijVan = o;
      _rijZicht = UnmodifiableListView(o);
    }
    return _rijZicht;
  }

  List<Track>? _rijVan;
  List<Track> _rijZicht = const [];

  /// Waar we in [queueTracks] staan, of -1. Nodig zodra iemand die lijst tóónt: `current` zegt wél
  /// wat er klinkt maar niet wélke van twee gelijke regels het is.
  @override
  int get currentIndex => radioMode ? _radioIndex : _index;

  // Resume: persist the library queue + position so the app reopens where you left off.
  bool _resumable = false;
  bool _restoring = false; // block saves while restore() opens+seeks (position blips to 0)
  DateTime _lastPosSave = DateTime.fromMillisecondsSinceEpoch(0);
  bool resumedPaused = false; // true right after a startup restore (awaiting the user's play)

  String get _appDir => appDir;

  File get _queueFile => File('$_appDir${Platform.pathSeparator}resume_queue.json');
  File get _posFile => File('$_appDir${Platform.pathSeparator}resume_pos.json');

  /// De AI-lijst die hier als radio speelt, voor na een herstart (lijst_hervatten.dart).
  late final LijstBewaarder _lijsten =
      LijstBewaarder(() => File('$_appDir${Platform.pathSeparator}resume_lijst.json'));

  /// Welke AI-lijst speelt hier nu als radio, en wat klonk er al van ([al]: wat hier vóór het spelende nummer in de rij
  /// staat)? Gezet door main. Null: geen lijst.
  ({String lijst, String naam, List<String> gehoord})? Function(List<Track> al)? lijstStand;

  /// Verder met een lijst die na een herstart klaarstaat. Gezet door main. Zie [LijstHervatter.start].
  Future<LijstStart> Function(BewaardeLijst l, {required bool volgende, required bool Function() nogGewenst})? hervatLijst;

  late final LijstHervatter _hervatter = LijstHervatter(
      start: (l, {required volgende, required nogGewenst}) async =>
          await hervatLijst?.call(l, volgende: volgende, nogGewenst: () => nogGewenst() && klaarLijst != null) ??
          LijstStart.weg,
      speelNummer: () {
        if (_hervatter.lijst == null) unawaited(_lijsten.wis());
        if (!playing && !radioMode) unawaited(_player.play());
      },
      log: (s) => _log?.line(s));

  /// De rij van één nummer waarmee een lijst klaarstaat ([_zetLijstKlaar]).
  List<Track>? _lijstRij;

  /// De lijst die na een herstart klaarstaat. Null zodra er een andere rij geladen is, of iemand er nummers bij zette.
  BewaardeLijst? get klaarLijst =>
      radioMode || !identical(_original, _lijstRij) || _order.length != 1 ? null : _hervatter.lijst;

  /// Staat er een lijst klaar, dan start die nu. False: er staat er geen.
  bool _hervatDeLijst({bool volgende = false}) =>
      klaarLijst != null && _hervatter.hervat(volgende: volgende, plek: position);

  Future<void> _bewaarLijst(Track t, ({List<Track> rij, int index}) m) async {
    if (!radioMode) {
      // Het klaarstaande nummer speelt alvast alleen, omdat de pc er niet was: de lijst blijft bewaard, op deze plek.
      final klaar = klaarLijst;
      if (klaar != null && position > Duration.zero) await _lijsten.bewaar(klaar.op(position));
      return;
    }
    final l = lijstStand?.call(m.rij.sublist(0, m.index));
    if (l == null) return _lijsten.wis();
    await _lijsten.bewaar(BewaardeLijst(
        lijst: l.lijst,
        naam: l.naam,
        pad: t.path,
        titel: t.title,
        artiest: t.artist,
        album: t.album,
        plek: position,
        gehoord: l.gehoord));
  }

  /// Speelde hier een lijst toen de app dichtging: het nummer dat speelde staat klaar, gepauzeerd, en de lijst start als je
  /// op afspelen drukt ([_hervatDeLijst]). False: er was geen lijst.
  Future<bool> _zetLijstKlaar(Track? Function(String path) resolveTrack) async {
    final l = await _lijsten.lees();
    if (_ietsOpgezet) return true;
    if (l == null) return false;
    final bekend = resolveTrack(l.pad);
    final t = bekend ?? Track(path: l.pad, title: l.titel, artist: l.artiest, album: l.album);
    _log?.line('LIJST KLAAR na een herstart — "${l.naam}" bij ${t.title}, ${l.gehoord.length} al gehoord');
    _original = _lijstRij = [t];
    _order = [t];
    _index = 0;
    _resumable = false;
    _hervatter.zet(l);
    currentCover = coverResolver?.call(t);
    if (bekend != null) {
      await _openGepauzeerd(t, l.plek.inMilliseconds);
    } else {
      // Dit nummer kent de bibliotheek hier (nog) niet: niets te openen, de lijst zoekt het zelf op.
      position = l.plek;
      resumedPaused = true;
      notifyListeners();
    }
    return true;
  }

  @override
  Track? get current {
    if (radioMode) {
      if (_radioIndex >= 0 && _radioIndex < _radio.length) {
        final it = _radio[_radioIndex];
        return it.local ?? Track(path: it.url ?? '', title: it.title, artist: it.artist, album: '');
      }
      return null;
    }
    return (_index >= 0 && _index < _order.length) ? _order[_index] : null;
  }

  /// Het nummer na het huidige, als het er is — dezelfde keuze als [_meldVooruit] maakt voor het
  /// vooruithalen van de audio. In de radio alleen een EIGEN nummer: een online bron heeft nog geen
  /// album om scans van te tonen. Voor `AlbumArt.volgende`: de hoes en cd van het volgende nummer
  /// liggen dan al klaar als het begint.
  @override
  Track? get volgendNummer {
    if (radioMode) {
      final i = _radioIndex + 1;
      return i >= 0 && i < _radio.length ? _radio[i].local : null;
    }
    final i = _index + 1;
    return i >= 0 && i < _order.length ? _order[i] : null;
  }

  @override
  bool get hasNext => radioMode
      ? _radioIndex < _radio.length - 1
      : (klaarLijst != null || _index < _order.length - 1 || (repeat == RepeatMode.all && _order.isNotEmpty));
  @override
  bool get hasPrev => radioMode ? _radioIndex > 0 : _index > 0;


  /// Wat er mis is met wat er nu zou moeten spelen, of null als er niets mis is.
  ///
  /// Voor de spelerbalk. Zie [Stilstandwacht] voor het geval dat dit veld bestaat.
  @override
  String? speelFout;

  Timer? _stilstandTikker;

  /// Welk kwart seconde er het laatst gemeld is. Zie de positiestroom hieronder.
  int _laatsteMeldvak = -1;

  void _meldStilstand(String? wat) {
    if (speelFout == wat) return;
    speelFout = wat;
    notifyListeners();
  }

  PlayerStore() {
    laatst = this;
    unawaited(_zetVooruitlezen());
    unawaited(_zetLuidheidBasis());
    // **Wanneer mpv op de stroom wacht (paused-for-cache), en hoe lang.** Stap 6 van "verbinden zoals
    // Roon ARC": het criterium aan de kabel is nul keer wachten bij een netwerkwissel. Zonder deze regel
    // is "het haperde even" niet te scheiden van "het nummer opende traag".
    _player.stream.buffering.listen((wacht) => unawaited(_meldBufferen(wacht)));
    _player.stream.playing.listen((p) {
      playing = p;
      if (p) resumedPaused = false;
      if (!p) _saveProgress(force: true); // capture the spot on pause
      notifyListeners();
    });
    _player.stream.position.listen((p) {
      position = p;
      _positieOp = DateTime.now().microsecondsSinceEpoch;
      if (_pcWachtVoor != null && p > Duration.zero) _pcIsTerug();
      // Het volgende nummer vooruit halen, maar pas als dit nummer echt loopt, en daarna elke
      // [kVooruitHerhaal] nog eens — een poging die halverwege afbrak gaat dan verder.
      if (p > kVooruitNa &&
          (_vooruitLaatst == null ||
              DateTime.now().difference(_vooruitLaatst!) > kVooruitHerhaal)) {
        _vooruitLaatst = DateTime.now();
        _meldVooruit();
      }
      _saveProgress(); // throttled
      // Vóór de rem hieronder: die slaat drie van de vier tikken over, en dan zou een nummer pas na
      // het dubbele van de luistertijd meetellen.
      _telMee(p);
      // **De melding wél afgeremd, de waarde niet.**
      //
      // media_kit stuurt elke `time-pos`-wijziging van mpv door, ongethrottled — tien tot dertig
      // keer per seconde. Elke melding liet ÉLKE `context.watch<PlayerStore>()` hertekenen, en dat
      // zijn er veel: de spelerbalk, het wachtrijpaneel, het hele nu-speelt-scherm, en het
      // nummerscherm — dat bij elke hertekening ook nog eens zijn hele lijst van 770 nummers
      // opnieuw filtert. Zolang er muziek speelde gebeurde dat dus meerdere keren per seconde, voor
      // niets: op het scherm staat een seconde-teller en een balk.
      //
      // Vier keer per seconde is ruim genoeg om vloeiend te ogen. [position] zelf wordt nog steeds
      // bij elke tik bijgewerkt, zodat alles wat hem uitleest (het bewaren van je plek, de
      // stilstandwacht, het einde-of-breuk-oordeel) de exacte waarde ziet.
      final vak = p.inMilliseconds ~/ 250;
      if (vak == _laatsteMeldvak) return;
      _laatsteMeldvak = vak;
      _meldPositie();
    });
    // De foutstroom van media_kit. Die bestond al en werd door niemand beluisterd — dezelfde soort
    // stilte als `RemoteException.isUnauthorized`, dat een comment had die het probleem exact
    // beschreef en nergens werd aangeroepen.
    _player.stream.error.listen((e) {
      if (e.trim().isEmpty) return;
      // Het staartje van de stroom die net afliep, niet het nummer dat nu opent ([foutVanVorigeStroom]).
      if (_staartVanVorige(e)) return;
      if (_breukInGroeistroom(e)) return;
      // Tijdens het overslaan van een radionummer: onthouden, niet weggooien en niet meteen
      // afhandelen. Zie [_radioOverslaan]: mpv meldt twee keer per mislukte opening, en de tweede
      // melding zou anders het VOLGENDE nummer treffen.
      if (radioMode) {
        _poort.melding(e);
        return;
      }
      _verwerkFout(e);
    });
    _stilstandTikker = Timer.periodic(const Duration(seconds: 2), (_) {
      final vast = _wacht.voeden(speelt: playing, positie: position, nu: DateTime.now());
      if (vast && _speeltGroei) {
        // Een nummer dat nog binnenkomt (groeistroom.dart): de uploader hapert, niet de pc of het net.
        _meldStilstand('Wacht op de download — de uploader hapert…');
      } else if (vast) {
        _meldStilstand('Er komt geen geluid — staat de pc aan?');
        onHapering?.call();
      } else if (playing && position > Duration.zero) {
        _meldStilstand(null);
      } else if (playing && _omzetten) {
        // Teller op 0:00 met een plafond op de lijn: de pc is aan het omzetten. Zeggen wat er
        // gebeurt is beter dan een lege balk waar iemand op gaat zitten drukken.
        _meldStilstand('Omzetten op de pc…');
      }
    });
    _player.stream.duration.listen((d) {
      duration = d;
      // Een duur betekent: het bestand is open. Zie [_nietGeopend].
      if (d > Duration.zero) _nietGeopend = null;
      notifyListeners();
    });
    _player.stream.completed.listen((done) {
      if (done) _onCompleted();
    });
  }

  /// Eén foutmelding van mpv afhandelen. Zie de luisteraar in de constructor.
  void _verwerkFout(String e) {
    {
      // MET de reden erbij. Hier stond alleen de kale zin, en dat is precies het antwoord waar
      // niemand iets mee kan: mpv zégt waarom het niet lukte — een verbinding die geweigerd werd,
      // een adres dat niet te bereiken is, een antwoord dat te lang uitbleef — en die zin werd
      // weggegooid. Dezelfde fout als bij het taalmodel dat alleen "400" mocht zeggen.
      _log?.line('OPENEN MISLUKT — ${current?.title ?? "?"} — ${e.trim()}');
      // Nog nooit open geweest (geen duur): onthouden, zodat [pcWeerBereikbaar] het opnieuw kan
      // proberen. De positie zegt dat niet — [restore] zet hem ook als het openen mislukte.
      if (duration <= Duration.zero) _nietGeopend = current?.path;
      // Eerst naar het BESTAND kijken, en pas daarna mpv citeren.
      //
      // "Failed to recognize file format" is waar en zegt niets. Staat er nul bytes, dan is dát het
      // antwoord — en de gebruiker weet meteen dat er niets te repareren valt aan de app maar iets
      // weg te gooien op zijn schijf. Zie `kapot_bestand.dart`.
      final eigen = _redenUitBestand(current?.path);
      _meldStilstand('Kan dit nummer niet openen — ${eigen ?? _kortereReden(e)}');
      // Kon HIER niets gezien worden, dan is het een stroomadres en staat het bestand op de pc.
      // Die kan er wél naar kijken. Zie `vraagDeBron`.
      if (eigen == null) _vraagHetDeBron(current?.path, current?.title);
      // Een radionummer waarvan het BESTAND niet deugt (weg, leeg, kapot): overslaan. Vroeger bleef
      // de radio hier staan met "Kan dit nummer niet openen" — en dan stond hij niet droog en speelde
      // hij niet, dus vulde er ook niets bij. Op 08-10-2026 genoemde oorzaken: een radio-mp3 die
      // intussen naar FLAC is opgewaardeerd, een bestand dat je zelf wiste, een verplaatste
      // keuringsmap. Alleen op 0:00: een fout midden in een nummer slaat niets over.
      if (eigen != null && radioMode && position == Duration.zero) {
        unawaited(_radioOverslaan(eigen, bestand: true));
        return;
      }
      // Opnieuw proberen heeft alleen zin bij iets dat over kan gaan — een haperende verbinding, een
      // pc die net wakker wordt. Een leeg bestand is over vier seconden nog steeds leeg, en dan is
      // een tweede poging alleen een tweede foutmelding.
      if (eigen == null) _naOpenfout(e);
    }
  }

  /// De foutpoort van de radio — zie [Radiofoutpoort].
  late final Radiofoutpoort _poort = Radiofoutpoort(
    naarVolgende: _naarVolgendeNaOverslaan,
    verwerk: _verwerkFout,
    bestandsreden: _redenUitBestand,
    overslaan: (r) => unawaited(_radioOverslaan(r, bestand: true)),
    stand: () => (
      radio: radioMode,
      pad: current?.path,
      adres: current == null ? null : mediaResolver(_speelPad(current!.path)),
      opNul: position == Duration.zero,
      netwacht: _pcKlok != null && _pcWachtVoor != null && _pcWachtVoor == current?.path,
      droog: _radioDroog,
    ),
  );

  /// Een radionummer overslaan: naar het volgende, of droog als dit het laatste was. Met de foutpoort —
  /// zie [Radiofoutpoort].
  Future<void> _radioOverslaan(String reden, {required bool bestand}) async {
    if (!radioMode || _radioIndex < 0 || _radioIndex >= _radio.length) return;
    final it = _radio[_radioIndex];
    // Al overgeslagen en droog: dan staat de radio op dit nummer omdat het het laatste was, en elke
    // nieuwe melding zou het opnieuw overslaan — twee keer per seconde, tot er iets landt. Niet bij
    // elk eerder mislukt nummer: tik je er zelf op, dan moet het gewoon weer overgeslagen worden.
    if (it.failed && _radioDroog) return;
    it.failed = true;
    _stopPcWacht();
    _log?.line('RADIO OVERGESLAGEN — $reden — ${it.title}');
    bijRadioOverslaan?.call(it, bestand: bestand);
    await _poort.slaOver();
  }

  Future<void> _naarVolgendeNaOverslaan() async {
    if (naRadioEinde(index: _radioIndex, lengte: _radio.length) == NaRadioEinde.volgende) {
      _radioIndex++;
      await _openRadioCurrent();
    } else {
      // Eerst droog, dan stoppen: landt er iets terwijl mpv stopt, dan speelt dat meteen (zie
      // [voegToeAanRadio]) in plaats van dat het daarna alsnog "droog" heet.
      _radioDroog = true;
      radioStatus = '';
      // De melding van het nummer dat net overgeslagen werd hoort er niet meer: anders stond "Kan dit
      // nummer niet openen" in de plaats van "Zoekt het volgende nummer…".
      speelFout = null;
      notifyListeners();
      await _player.stop();
    }
  }

  /// Voor de radio: dit nummer is overgeslagen. [bestand]: het bestand deugde niet (weg, leeg, kapot),
  /// anders bleef het onbereikbaar na een herkansing. Ingehangen door `RadioBesturing`.
  @override
  void Function(RadioItem item, {required bool bestand})? bijRadioOverslaan;

  /// Je drukte op "volgende" bij het laatste radionummer: het eerstvolgende nummer dat landt, speelt
  /// meteen — in plaats van dat de knop stil niets doet (beoordeling van 08-10-2026).
  bool _wilVerder = false;
  @override
  bool get wilVerder => _wilVerder;

  /// De radio staat droog: de rij is op en er speelt niets. Zie [_radioDroog].
  @override
  bool get radioDroog => _radioDroog;

  /// Is wat nu speelt een herhaling van eerder in deze radio? Voor het label "opnieuw".
  @override
  bool get speeltHerhaling =>
      radioMode && _radioIndex >= 0 && _radioIndex < _radio.length && _radio[_radioIndex].herhaling;

  /// Telt elke pauze en elk verlaten van de radio. Een radionummer dat opende terwijl deze teller verschoof, begint niet
  /// alsnog te spelen ([_openRadioCurrent]).
  int _pauzeGen = 0;

  /// Hoe vaak deze stroom al afgebroken is. Nul bij elk nieuw nummer.
  int _hervatpogingen = 0;

  /// Voor welk nummer er al een tweede poging gedaan is. Hoogstens een per nummer.
  ///
  /// Zie ook [herkansingNa] voor hoe lang die poging op zich laat wachten.
  ///
  /// Op het PAD en niet op een vlag, en dat is geen smaak. De tweede poging van een radionummer
  /// loopt via [_openRadioCurrent] — dezelfde weg die ook een nieuw nummer opent — dus een vlag die
  /// daar teruggezet wordt, wordt door de poging zelf teruggezet. Dan probeert hij elke vier
  /// seconden opnieuw, voor altijd.
  String? _tweedePogingVoor;

  /// Voor welk nummer die tweede poging ook werkelijk is uitgevoerd. Een fout daarna betekent: ook dat
  /// lukte niet. Een fout ervóór is de tweede melding van dezelfde opening.
  String? _herkansingGedaanVoor;

  /// Nog één keer proberen te openen, na een tel of vier.
  ///
  /// **Waarom juist hier, en waarom precies één keer.** Een stroom die HALVERWEGE afbreekt werd al
  /// hervat (zie [_onCompleted]); een stroom die nooit OPENGING kreeg niets — die bleef als dood
  /// nummer op 0:00 staan tot je zelf iets aanraakte. En dat is het geval dat onderweg het vaakst
  /// voorkomt: je pc zet een hi-res bestand eerst helemaal om, stuurt in die tien tot twintig
  /// seconden nog geen byte, en een verbinding die dan afhaakt levert precies deze fout op.
  ///
  /// De tweede poging is bijna altijd raak, want de omgezette kopie staat dan in de cache van de pc
  /// en komt meteen. Vandaar één poging en geen lus: helpt hij niet, dan is er iets anders aan de
  /// hand en hoort de melding te blijven staan in plaats van eindeloos te knipperen.
  void _probeerNogEens() {
    if (position > Duration.zero) return;
    final t = current;
    if (t == null || t.path.isEmpty) return;
    if (_tweedePogingVoor == t.path) {
      // De tweede poging is gedaan en mislukte ook: in een radio verder, in plaats van op een dood
      // nummer te blijven staan. Was hij nog niet gedaan (de tweede melding van dezelfde opening),
      // dan gewoon wachten.
      if (radioMode && _herkansingGedaanVoor == t.path && !(_pcKlok != null && _pcWachtVoor == t.path)) {
        unawaited(_radioOverslaan('ook de tweede poging mislukte', bestand: false));
      }
      return;
    }
    _tweedePogingVoor = t.path;
    // Wél opschrijven of de pc stond om te zetten: dat scheelde bij het nameten het verschil tussen
    // een herkansing die 93 % raak was en eentje die het nooit haalde, en zonder die aantekening is
    // dat achteraf niet uit het logboek te halen.
    _log?.line('nog één poging over vier tellen'
        '${_omzetten ? " (pc was aan het omzetten)" : ""} — ${t.title}');
    Timer(kHerkansingNa, () {
      // Intussen doorgeklikt, gestopt of gepauzeerd? Dan hoort deze poging nergens meer bij.
      if (current?.path != t.path || position > Duration.zero || !playing) return;
      _herkansingGedaanVoor = t.path;
      _meldStilstand('Nog een poging…');
      unawaited(radioMode ? _openRadioCurrent() : _hervatOpDezelfdePlek());
    });
  }

  /// Een nummer dat niet openging: wachten, doorgaan, of één herkansing.
  ///
  /// Bij een NETWERKfout geldt [naOpenfout]: staat het volgende nummer al op de telefoon, dan
  /// daarheen; anders elke [kNetTussenpoos] opnieuw, tot [kNetGeduld]. Al het andere houdt zijn ene
  /// herkansing van [_probeerNogEens] — een bestand dat de pc niet kent wordt van wachten niet beter.
  ///
  /// Alleen bij een nummer dat nog niet begon. Een stroom die HALVERWEGE wegvalt loopt via
  /// [_onCompleted] en [_hervatOpDezelfdePlek], en die komen na drie pogingen ook hier uit: bij het
  /// volgende nummer, dat dan al op de telefoon staat.
  void _naOpenfout(String fout) {
    if (position > Duration.zero) return;
    if (!playing) return _stilNaOpenfout(fout);
    // In een radio die op de pc wacht is "Failed to open http://…" de tweede regel van dezelfde
    // netwerkfout (eerst `tcp: … timed out`, dan deze). Die gaf eerst een herkansing en daarna een
    // overgeslagen nummer, om de 3,5 minuut één, terwijl de pc gewoon even weg was (beoordeling van
    // 08-10-2026). De wachtklok doet het werk.
    if (isTweedeRegelVanNetfout(
        radio: radioMode,
        fout: fout,
        klokLoopt: _pcKlok != null,
        wachtVoorDit: _pcWachtVoor != null && _pcWachtVoor == current?.path)) {
      return;
    }
    if (!isNetwerkfout(fout)) {
      _probeerNogEens();
      return;
    }
    final t = current;
    if (t == null || t.path.isEmpty) return;
    if (_pcWachtVoor != t.path) {
      _pcKlok?.cancel();
      _pcKlok = null;
      _pcWachtVoor = t.path;
      _pcWachtSinds = DateTime.now();
      _log?.line('WACHT OP DE PC — ${t.title}');
    }
    // mpv meldt per poging van ffmpeg een fout; één klok tegelijk is genoeg.
    if (_pcKlok != null) return;
    switch (naOpenfout(
      sinds: DateTime.now().difference(_pcWachtSinds!),
      volgendeStaatHier: _volgendeStaatHier(),
    )) {
      case NaOpenfout.naarVolgende:
        _log?.line('NAAR HET VOLGENDE — dat staat al op de telefoon — ${t.title} sla ik over');
        verderOmdat(kVerderGeenPc);
        _stopPcWacht();
        unawaited(next());
      case NaOpenfout.opgeven when radioMode:
        // In een radio niet opgeven: alles wat erna komt is ook een stroom van de pc, en zou zo één
        // voor één als "niet te vinden" opgeschreven worden terwijl de bestanden gewoon bestaan
        // (beoordeling van 08-10-2026). Elke minuut opnieuw, tot de pc terug is.
        _meldStilstand('Wacht op de pc…');
        _pcKlok = Timer(const Duration(seconds: 60), () {
          _pcKlok = null;
          if (current?.path != t.path || position > Duration.zero || !playing) return;
          if (_volgendeStaatHier()) {
            _log?.line('NAAR HET VOLGENDE — dat staat al op de telefoon — ${t.title} sla ik over');
            verderOmdat(kVerderGeenPc);
            _stopPcWacht();
            unawaited(next());
            return;
          }
          unawaited(_hervatOpDezelfdePlek());
        });
      case NaOpenfout.opgeven:
        _log?.line('OPGEGEVEN — ${kNetGeduld.inMinutes} min geen pc — ${t.title}');
        _stopPcWacht();
        _meldStilstand('Je pc is niet te bereiken');
      case NaOpenfout.opnieuw:
        _meldStilstand('Geen verbinding met je pc — ik blijf het proberen');
        _pcKlok = Timer(kNetTussenpoos, () {
          _pcKlok = null;
          // Intussen doorgeklikt of gepauzeerd, of speelt hij al? Dan hoort deze poging nergens meer bij.
          if (current?.path != t.path || position > Duration.zero || !playing) return;
          // Kwam het volgende nummer intussen binnen, dan daarheen in plaats van weer te kloppen.
          if (_volgendeStaatHier()) {
            _log?.line('NAAR HET VOLGENDE — dat staat al op de telefoon — ${t.title} sla ik over');
            verderOmdat(kVerderGeenPc);
            _stopPcWacht();
            unawaited(next());
            return;
          }
          unawaited(_hervatOpDezelfdePlek());
        });
    }
  }

  /// Een fout bij een nummer dat hier alleen KLAARSTAAT, gepauzeerd: dat blijft stil. Alles wat [_naOpenfout] verder
  /// doet (doorschuiven, opnieuw openen), begint te spelen.
  ///
  /// **Waarom (Saber, 25-12-2026).** *"Hij zegt niets op tv maar er is wel degelijk iets op tv."* De tv speelde The
  /// Weeknd — Sacrifice; de gsm volgde de tv en had dat nummer gepauzeerd klaarstaan (`VerderLuisteren.volgt`), met de
  /// app dicht. Na een halve minuut viel zijn lijn even weg, en omdat het volgende nummer al op de gsm stond, speelde
  /// hij dat. Een spelende melding van wie volgt is een overname, dus stopte de pc de tv (zones.log 13:04:52).
  /// Nagespeeld met de echte speler: [playing] is dan onwaar. Bij een nummer dat hoort te spelen blijft het waar, ook
  /// als het niet opengaat.
  void _stilNaOpenfout(String fout) {
    final t = current;
    if (t == null || t.path.isEmpty) return;
    _stopPcWacht();
    // De lijn viel weg: ffmpeg vraagt de rest zelf opnieuw op ([kStroomHerstelOpties]), en is de pc terug, dan doet
    // [pcWeerBereikbaar] het. Er hoort niets te klinken, dus er is ook niets te melden.
    if (duration > Duration.zero || isNetwerkfout(fout)) {
      _log?.line('STIL KLAAR, de lijn viel weg — blijft stil — ${t.title}');
      _meldStilstand(null);
      return;
    }
    if (_tweedePogingVoor == t.path) return;
    _tweedePogingVoor = t.path;
    _log?.line('STIL KLAAR, ging niet open — over vier tellen nog eens, gepauzeerd — ${t.title}');
    Timer(kHerkansingNa, () {
      if (current?.path != t.path || position > Duration.zero || playing || duration > Duration.zero) return;
      unawaited(_heropenGepauzeerd());
    });
  }

  /// Op afspelen gedrukt bij een nummer dat hier nog nooit openging ([_nietGeopend])? Dan opnieuw openen, op dezelfde
  /// plek.
  ///
  /// Alleen "speel" zeggen doet dan niets: libmpv heeft geen bestand meer. Gemeten op 25-12-2026: hij meldt "speelt" en
  /// blijft op 0:00 staan, ook met de pc allang terug.
  bool _heropenBijAfspelen() {
    if (_radioStil && radioMode) {
      _radioStil = false;
      if (_radioIndex + 1 < _radio.length) {
        _radioIndex++;
        unawaited(_openRadioCurrent());
      } else {
        _radioDroog = true; // wat er landt, begint meteen
        notifyListeners();
        _maybeExtend();
      }
      return true;
    }
    final t = current;
    if (t == null || _nietGeopend != t.path || duration > Duration.zero) return false;
    _tweedePogingVoor = null;
    _log?.line('AFSPELEN — ging hier nog niet open, dus opnieuw — ${t.title}');
    unawaited(radioMode ? _openRadioCurrent() : _hervatOpDezelfdePlek());
    return true;
  }

  /// Wanneer het volgende nummer voor het laatst gevraagd is. Zie [kVooruitNa] en [kVooruitHerhaal].
  DateTime? _vooruitLaatst;

  void _meldVooruit() {
    if (radioMode) {
      // Ook de radio, want die staat onderweg net zo vaak aan. Alleen een EIGEN nummer ligt daar
      // vast genoeg om vooruit te halen: een online bron (Soulseek, YouTube) heeft geen
      // bibliotheekpad en wordt pas bij het openen opgezocht — zie [_prefetchNext], dat alleen het
      // ADRES alvast zoekt.
      Track? uit(int i) => i >= 0 && i < _radio.length ? _radio[i].local : null;
      onVooruithalen?.call(uit(_radioIndex), uit(_radioIndex + 1));
      return;
    }
    final i = _index + 1;
    onVooruithalen?.call(current, i >= 0 && i < _order.length ? _order[i] : null);
  }

  /// Voor welk nummer we op de pc wachten, sinds wanneer, en de klok van de volgende poging.
  String? _pcWachtVoor;
  DateTime? _pcWachtSinds;
  Timer? _pcKlok;

  void _stopPcWacht() {
    _pcKlok?.cancel();
    _pcKlok = null;
    _pcWachtVoor = null;
    _pcWachtSinds = null;
  }

  /// De verbinding met de pc is er weer (`session.ready`). Wacht de radio op de pc voor dit nummer,
  /// dan nu opnieuw openen in plaats van tot een minuut later — zie de wachtstand in [_naOpenfout].
  void pcWeerBereikbaar() {
    final t = current;
    if (t == null) return;
    // De stroomstand hangt ook aan de weg naar de pc, en die is pas nu bekend — zie `heropenVoorStand`.
    if (kijkNaarStand()) return;
    // Er was op afspelen gedrukt bij een klaarstaande lijst, en de pc was er toen niet ([LijstHervatter.pcTerug]).
    final klinkt = playing && _nietGeopend != t.path && _pcWachtVoor != t.path && duration > Duration.zero;
    if (klaarLijst != null && _hervatter.pcTerug(klinkt: klinkt, plek: position)) return;
    if (heropenNaVerbinding(radio: radioMode, nietGeopend: _nietGeopend == t.path, speelt: playing)) {
      unawaited(_heropenGepauzeerd());
      return;
    }
    if (!radioMode || _pcWachtVoor != t.path || position > Duration.zero) return;
    _pcKlok?.cancel();
    _pcKlok = null;
    _log?.line('VERBINDING MET DE PC TERUG — opnieuw — ${t.title}');
    unawaited(_hervatOpDezelfdePlek());
  }

  /// Geldt er nu een andere stroomstand dan toen het nummer openging (een andere weg naar de pc, een andere netsoort)?
  /// Dan opnieuw open op dezelfde plek — zie `heropenVoorStand`: omlaag ook midden in een nummer (Saber, 02-11-2026:
  /// "Rest in cd-kwaliteit"). Geeft terug of hij opnieuw opent. Eén tegelijk: de sessie en de netsoort melden een
  /// wissel vaak vlak na elkaar, en mpv kent het nieuwe adres pas als het open is.
  bool kijkNaarStand() {
    final t = current;
    if (t == null || _standHeropen) return false;
    if (!heropenVoorStand(geopend: mpvAdres, nu: mediaResolver(_speelPad(t.path)), speelt: playing, plek: position)) {
      return false;
    }
    _log?.line('STROOMSTAND ANDERS — opnieuw open op $position — ${t.title}');
    _standHeropen = true;
    unawaited((playing ? _hervatOpDezelfdePlek() : _heropenGepauzeerd()).whenComplete(() {
      _standHeropen = false;
    }));
    return true;
  }

  bool _standHeropen = false;

  /// Het pad van het nummer dat hier nog nooit openging (geen duur), of null.
  ///
  /// **Waarom (Shield, 19-10-2026).** Na het slapen startte de app opnieuw, en [restore] opende het
  /// laatste nummer gepauzeerd op 0:35 terwijl de wifi er nog niet was: twintig minuten lang "geen
  /// winnaar" in verbinding.log. Daarna bleef "Kan dit nummer niet openen" staan, ook toen de pc
  /// allang weer antwoordde. [_naOpenfout] doet bewust niets met een nummer dat al een positie heeft
  /// (een stroom die halverwege wegvalt loopt via [_hervatOpDezelfdePlek]), en [restore] zet die
  /// positie ook als het openen mislukte. Op Play drukken opende hem wel, maar van voren af aan.
  String? _nietGeopend;

  /// Hetzelfde nummer opnieuw openen, GEPAUZEERD en op dezelfde plek: zoals [restore] het bedoelde. Niet
  /// [_hervatOpDezelfdePlek], want die speelt meteen — en een tv die na het wakker worden uit zichzelf
  /// muziek begint te spelen is erger dan een foutmelding.
  Future<void> _heropenGepauzeerd() async {
    final t = current;
    if (t == null) return;
    final plek = position;
    _log?.line('VERBINDING MET DE PC TERUG — opnieuw geopend, gepauzeerd op $plek — ${t.title}');
    try {
      final bron = _bron(t.path);
      final lopend = luidheidToegepast ?? Bijstelling(_luidheidGezet.isNaN ? 0 : _luidheidGezet, Bijstelbron.nummer);
      _onthoudLuidheid(bron, lopend, t.title);
      await _player.open(Media(bron), play: false);
      for (var i = 0; i < 40 && duration <= Duration.zero; i++) {
        await Future.delayed(const Duration(milliseconds: 75));
        if (current?.path != t.path) return;
      }
      if (duration <= Duration.zero) return; // nog steeds niet: de volgende `session.ready` probeert het weer
      _meldStilstand(null);
      if (plek > Duration.zero) {
        await _player.seek(plek);
        position = plek;
      }
      notifyListeners();
    } catch (e) {
      _log?.line('OPNIEUW OPENEN MISLUKT: $e');
    }
  }

  void _pcIsTerug() {
    final sinds = _pcWachtSinds;
    _log?.line('PC WEER BEREIKBAAR'
        '${sinds == null ? "" : " na ${DateTime.now().difference(sinds).inSeconds}s"}'
        ' — ${current?.title ?? "?"}');
    _stopPcWacht();
    _meldStilstand(null);
  }

  /// Staat het volgende nummer in de rij al op dit toestel? Offline bewaard of vooruitgehaald: in
  /// beide gevallen geeft [mediaResolver] een pad op de telefoon in plaats van een adres op de pc.
  bool _volgendeStaatHier() {
    if (radioMode) {
      // Ook in een radio. Het volgende radionummer is via [_meldVooruit] vaak al naar de telefoon
      // gehaald — en dan wachtte de radio op een weggevallen pc in plaats van dat nummer te spelen.
      final i = _radioIndex + 1;
      if (i < 0 || i >= _radio.length) return false;
      final l = _radio[i].local;
      return l != null && !mediaResolver(l.path).startsWith('http');
    }
    final i = _index + 1;
    if (i < 0 || i >= _order.length) return false;
    return !mediaResolver(_speelPad(_order[i].path)).startsWith('http');
  }

  /// De pc vragen wat er mis is, en de melding bijstellen als hij iets weet.
  ///
  /// **Waarom dit apart staat en niet in de foutafhandeling zelf.** Het antwoord komt over het
  /// netwerk en dus later — en in de tussentijd is de speler vaak al door. In `speler.log` van de
  /// telefoon staan drie pogingen op Sommeil BINNEN dezelfde seconde, gevolgd door "OPGEGEVEN na 3
  /// pogingen — door naar het volgende". De melding bijstellen van een nummer dat niet meer aan de
  /// beurt is, zou de gebruiker een uitleg geven over het verkeerde nummer. Vandaar de controle
  /// dat er nog steeds hetzelfde speelt.
  void _vraagHetDeBron(String? pad, String? titel) {
    final vraag = vraagDeBron;
    if (vraag == null || pad == null || !pad.startsWith('http')) return;
    unawaited(() async {
      final reden = await vraag(pad);
      if (reden == null) return;
      _log?.line('DE PC ZEGT — ${titel ?? "?"} — $reden');
      if (current?.path != pad) return;
      _meldStilstand('Kan dit nummer niet openen — $reden');
    }());
  }

  /// Wat er aan het bestand zelf te zien is, of null als het niets bijzonders laat zien.
  ///
  /// Alleen voor een bestand op deze machine. Op een gekoppelde telefoon is [pad] een stroomadres —
  /// daar valt niets te openen, en dan is mpv's eigen woord het beste dat er is.
  static String? _redenUitBestand(String? pad) {
    if (pad == null || pad.isEmpty) return null;
    if (pad.startsWith('http://') || pad.startsWith('https://')) return null;
    RandomAccessFile? raf;
    try {
      final f = File(pad);
      if (!f.existsSync()) return 'het bestand staat er niet meer';
      final grootte = f.lengthSync();
      var kop = const <int>[];
      // Alleen openen als er iets te lezen valt. Vierenzestig bytes: twaalf zouden genoeg zijn voor
      // elk herkenningsteken, maar de STREAMINFO van een FLAC loopt tot byte 42, en dáár staat wat
      // het bestand zelf belooft te bevatten. Zie `flacOnverpakteBytes`.
      if (grootte > 0) {
        raf = f.openSync();
        kop = raf.readSync(64);
      }
      return waaromNietTeOpenen(naam: pad, bytes: grootte, kop: kop);
    } catch (_) {
      // Niet kunnen kijken is geen uitspraak. Dan blijft mpv's zin staan.
      return null;
    } finally {
      try {
        raf?.closeSync();
      } catch (_) {}
    }
  }

  /// De reden van mpv, kort genoeg voor één regel op het scherm.
  ///
  /// mpv schrijft er soms een pad of een hele URL bij, en die hoort niet op het speelscherm: hij
  /// draagt het toegangskoekje van je pc en hij duwt de eigenlijke reden van het scherm af.
  static String _kortereReden(String rauw) {
    var s = rauw.trim().replaceAll(RegExp(r'https?://\S+'), 'je pc');
    s = s.replaceAll(RegExp(r'\s+'), ' ');
    return s.length <= 70 ? s : '${s.substring(0, 69)}…';
  }

  /// Wat de speler onderweg besluit, in `speler.log` naast de andere staat.
  ///
  /// Een release-build slikt [debugPrint], dus zonder dit is de speler in een rijdende auto een
  /// zwarte doos: je hoort alleen dát hij springt, nooit waarom. Zie ook `warm.log`, dat om precies
  /// dezelfde reden bestaat.
  late final WarmLog? _log = () {
    try {
      return WarmLog('$logDir${Platform.pathSeparator}speler.log');
    } catch (_) {
      return null;
    }
  }();

  DateTime? _buffertSinds;

  Future<void> _meldBufferen(bool wacht) async {
    final pad = current?.path ?? '';
    // Alleen wat van het net komt; een bestand op dit toestel dat even laadt is geen haper.
    if (!mediaResolver(_speelPad(pad)).startsWith('http')) return;
    if (wacht) {
      if (position <= Duration.zero || !playing) return; // het openen zelf, of op pauze
      _buffertSinds = DateTime.now();
      var cache = '?';
      final p = _player.platform;
      if (p is NativePlayer) {
        try {
          cache = await p.getProperty('demuxer-cache-duration');
        } catch (_) {}
      }
      _log?.line('WACHT OP DE STROOM (paused-for-cache) bij ${position.inSeconds} s, buffer nog $cache s');
    } else {
      final sinds = _buffertSinds;
      _buffertSinds = null;
      if (sinds != null) {
        _log?.line('stroom weer verder na ${DateTime.now().difference(sinds).inMilliseconds} ms');
      }
    }
  }

  /// Hoort [e] bij de stroom die net afliep ([foutVanVorigeStroom])? Dan opschrijven, en verder niets.
  bool _staartVanVorige(String e) {
    final einde = _eindeVorige;
    if (einde == null ||
        !foutVanVorigeStroom(fout: e, msSindsEinde: DateTime.now().difference(einde.op).inMilliseconds)) {
      return false;
    }
    _log?.line('EINDE VAN DE VORIGE STROOM — ${einde.titel} — ${e.trim()} (niet van ${current?.title ?? "?"})');
    return true;
  }

  /// Wanneer het laatste nummer afliep, en welk ([foutVanVorigeStroom]).
  ({DateTime op, String titel})? _eindeVorige;

  void _onCompleted() {
    _eindeVorige = (op: DateTime.now(), titel: current?.title ?? '?');
    // Een nummer dat nog binnenkomt en vóór zijn einde ophoudt — de uploader haakte af: niet het algemene
    // hervatten (dat opent meteen opnieuw en springt; hier is er misschien nog geen volgende uploader),
    // maar wachten tot de volgende ver genoeg is. Zie [_hervatGroei]. Ook in de laatste tien seconden
    // (de marge van [watNaHetEinde]): in de proef van 20-10-2026 miste anders het slot van een nummer.
    // Met een rem: drie keer niet verder dan dezelfde plek, dan door naar het volgende.
    if (_groeiVan(current?.path ?? '') != null &&
        duration - position > const Duration(seconds: 1)) {
      final vorig = _groeiVorigePlek;
      _groeiZelfdePlek =
          vorig != null && (position - vorig).abs() < const Duration(seconds: 2) ? _groeiZelfdePlek + 1 : 0;
      _groeiVorigePlek = position;
      if (_groeiZelfdePlek < 3) {
        unawaited(_hervatGroei(current!, position));
        return;
      }
      _opgegeven(groei: true);
    }
    switch (watNaHetEinde(
      positie: position,
      duur: duration,
      herhaal: repeat,
      mislukt: _hervatpogingen,
    )) {
      case NaHetEinde.stroomHervatten:
        _hervatpogingen++;
        _log?.line('AFGEBROKEN op $position van $duration — poging $_hervatpogingen'
            ' — ${current?.title ?? "?"}');
        // Een stroom die halverwege afbreekt is de duidelijkste hapering die er is.
        onHapering?.call();
        unawaited(_hervatOpDezelfdePlek());
      case NaHetEinde.ditNummerOpnieuw:
        _hervatpogingen = 0;
        radioMode ? _openRadioCurrent() : _openCurrent();
      case NaHetEinde.volgende:
        // Alleen melden als we het écht opgeven. Een nummer dat na één hik gewoon uitspeelt komt
        // hier ook langs, en dat is geen nieuws.
        if (_hervatpogingen >= _maxHervatpogingen) _opgegeven();
        _hervatpogingen = 0;
        // Het laatste radionummer liep af: droog, zodat wat er straks landt meteen speelt. Zie
        // [naRadioEinde]. `next()` deed hier niets, en daarmee bleef de radio voorgoed stil.
        if (radioMode && naRadioEinde(index: _radioIndex, lengte: _radio.length) == NaRadioEinde.droog) {
          _radioDroog = true;
          notifyListeners();
          return;
        }
        // Een gewone wissel: in een groep wacht het volgende nummer misschien op de leider ([wisselWacht]).
        if (!radioMode) _natuurlijkeWissel = true;
        next();
    }
  }

  /// Opgeven en doorgaan, en zeggen waarom: in speler.log, en via [verderOmdat] in schud.log op de pc — een download die
  /// niet verder kwam ([groei]), of een nummer dat na de pogingen nog altijd ophield.
  void _opgegeven({bool groei = false}) {
    if (groei) {
      _log?.line('GROEISTROOM komt niet verder dan ${position.inSeconds} s — door naar het volgende');
      verderOmdat('de download kwam niet verder dan ${_mmss(position)}');
    } else {
      _log?.line('OPGEGEVEN na $_hervatpogingen pogingen — door naar het volgende');
      verderOmdat('het nummer hield op bij ${_mmss(position)} van ${_mmss(duration)} — na $_hervatpogingen pogingen opgegeven');
    }
  }

  /// In een groep (samen.dart, `SamenVolger.wisselWacht`): hoe lang het volgende nummer na een gewone wissel gepauzeerd
  /// wacht op de leider. Een KEF begint het volgende nummer een paar tienden later dan dit toestel (Saber,
  /// 28-11-2026: de Shield sprong bij elke wissel terug, "ja dat stoort"). Null of 0: meteen.
  Duration Function()? wisselWacht;

  /// Het nummer opent door een gewone wissel (het vorige liep af), niet door een tik of "volgende" ([_openCurrent]).
  bool _natuurlijkeWissel = false;
  int _wisselGen = 0;

  /// Een melding van een groeistroom (groeistroom.dart) die midden in het nummer afbrak? Die eindigt in een
  /// half frame: mpv meldt "Error decoding audio" en speelt door tot het einde van wat er is. Dat einde
  /// handelt [_hervatGroei] af. Zonder deze uitzondering liep de gewone foutafhandeling (opnieuw openen,
  /// vanaf nul) er dwars doorheen. Gezien in de proef van 20-10-2026, bij elke breuk.
  bool _breukInGroeistroom(String e) {
    if (position <= Duration.zero || !_speeltGroei) return false;
    _log?.line('groeistroom: $e');
    return true;
  }

  /// Een groeistroom (groeistroom.dart) brak af: de uploader haakte af, of het bestand werd opgeborgen
  /// zonder in het geheugen te passen. Wachten tot de volgende uploader zo ver is dat het vanaf [plek]
  /// zonder haperen door kan spelen — of tot het nummer binnen is — en dan op [plek] verder.
  ///
  /// **Met een startpositie en niet open-en-springen.** Het algemene [_hervatOpDezelfdePlek] springt
  /// zodra er een duur is, en die staat er bij hetzelfde nummer al; met een server die nog op de
  /// volgende uploader wacht, verdween die sprong in het niets en begon het nummer van voren af aan.
  /// mpv's `start` geldt vóór de eerste byte audio: geen tel van het begin, en geen sprong die mislukt.
  Duration? _groeiVorigePlek;
  int _groeiZelfdePlek = 0;

  /// Nummers die op de pc nog binnenkomen en hier al klinken (`GroeiOpPc`), op hun pad in de rij.
  final _groeiElders = <String, Groeiend>{};

  /// [pad] (een `http://pc.invalid/groei/…`) klinkt hier terwijl het op de pc nog binnenkomt: breekt de
  /// stroom, dan gaat het verder zoals bij een eigen groeistroom ([_hervatGroei]). Hoogstens een paar.
  void groeitElders(String pad, Groeiend g) {
    _groeiElders.remove(pad);
    _groeiElders[pad] = g;
    while (_groeiElders.length > 4) {
      _groeiElders.remove(_groeiElders.keys.first);
    }
  }

  Groeiend? _groeiVan(String pad) => Groeistroom.gedeeld.van(pad) ?? _groeiElders[pad];

  /// Speelt mpv nu een groeistroom — van deze machine, of via de pc (`/groei/`, op een toestel)?
  bool get _speeltGroei {
    final a = mpvAdres ?? '';
    if (Groeistroom.isAdres(a)) return true;
    return _groeiElders.isNotEmpty && (Uri.tryParse(a)?.path.contains('/groei/') ?? false);
  }

  Future<void> _hervatGroei(Track t, Duration plek) async {
    final g = _groeiVan(t.path);
    if (g == null) return;
    _log?.line('GROEISTROOM AFGEBROKEN op ${plek.inSeconds} s — wacht op de volgende uploader — ${t.title}');
    _meldStilstand('Andere bron — even geduld…');
    final klok = Stopwatch()..start();
    final kan = await g.speelbaarVanaf(plek);
    // Intussen geland: dan is de regel in de rij nu je eigen bestand ([wordtLokaal],
    // [wordtLokaalInRadio]) — en dan dáár verder, op dezelfde plek. Intussen iets anders gekozen: niets.
    final nu = current;
    final geborgen = g.geborgen;
    final verder = nu?.path == t.path ? t.path : (geborgen != null && nu?.path == geborgen ? geborgen : null);
    if (verder == null) return;
    if (!kan) {
      _log?.line('GROEISTROOM OPGEGEVEN — geen andere uploader — ${t.title}');
      // In de radio: door naar het volgende, zoals bij elk nummer dat niet te openen is.
      if (radioMode) {
        unawaited(_radioOverslaan('geen andere uploader', bestand: false));
        return;
      }
      // Staat er nog een rij achter (een tik die "nu" speelt, met de rest erachter), dan gaat die verder.
      if (_index < _order.length - 1) {
        verderOmdat('geen andere bron voor een nummer dat nog binnenkwam');
        _meldStilstand(null);
        unawaited(next());
        return;
      }
      _meldStilstand('Geen andere bron gevonden voor dit nummer');
      return;
    }
    _log?.line('GROEISTROOM VERDER op ${plek.inSeconds} s na ${klok.elapsedMilliseconds} ms — ${t.title}');
    _meldStilstand(null);
    try {
      if (Groeistroom.isAdres(verder) || _groeiElders.containsKey(verder)) {
        // **Niet springen, maar een stroom die op de plek begint** (`?vanaf=`, zie groeistroom.dart).
        // Springen in een FLAC laat ffmpeg eerst het einde van het bestand zoeken, en dat is er bij een
        // download nog niet: gemeten op 20-10-2026 9 en 52 s stilte, ook in een bestand mét zoektabel.
        // De frames dragen hun eigen tijd; `rebase-start-time=no` laat mpv die tijd tonen in plaats van
        // de stroom op 0:00 te laten beginnen. Voor een gewoon nummer verandert dat niets: dat begint op 0.
        await _zetZonderHerbasering();
        await _player.open(Media(_bron('$verder?vanaf=${plek.inMilliseconds}')), play: true);
      } else {
        await _player.open(Media(_bron(verder), start: plek), play: true);
      }
    } catch (e) {
      _log?.line('GROEISTROOM VERDER MISLUKT: $e');
    }
  }

  bool _zonderHerbasering = false;

  Future<void> _zetZonderHerbasering() async {
    if (_zonderHerbasering) return;
    final p = _player.platform;
    if (p is! NativePlayer) return;
    try {
      await p.setProperty('rebase-start-time', 'no');
      _zonderHerbasering = true;
    } catch (e) {
      _log?.line('rebase-start-time niet gezet: $e');
    }
  }

  /// Speaker & Room DSP veranderde (main.dart, als het schuiven even stilstaat). De volumestand en gelijk volume meteen;
  /// en is de profielcode van het spelende nummer anders (een ander profiel, Bypass, bit-perfect, of op de pc: van het
  /// bestand naar de eigen stroom), dan opnieuw open op dezelfde plek (Saber, 07-12-2026). Geeft terug of hij opnieuw opent.
  bool pasDspToe() {
    unawaited(_player.setVolume(_volumeUit));
    unawaited(herzieLuidheid());
    final t = current;
    final geopend = mpvAdres;
    if (t == null || geopend == null || _standHeropen) return false;
    final nu = mediaResolver(_speelPad(t.path));
    if (!dspAnders(geopend: geopend, nu: nu)) return false;
    _log?.line('DSP ANDERS — opnieuw open op $position — ${t.title}');
    _standHeropen = true;
    unawaited((playing ? _hervatOpDezelfdePlek() : _heropenGepauzeerd()).whenComplete(() {
      _standHeropen = false;
    }));
    return true;
  }

  bool _exclusief = false;

  /// De geluidsuitgangen die mpv op dit toestel ziet (een profiel per uitgang).
  List<AudioDevice> get uitgangen => _player.state.audioDevices;
  Stream<List<AudioDevice>> get uitgangenStroom => _player.stream.audioDevices;

  /// De uitgang die mpv nu gebruikt (`auto` = de systeemuitgang).
  String get uitgangNu => _player.state.audioDevice.name;

  /// Kies de uitgang ([naam] zoals mpv hem kent) en of mpv hem exclusief mag openen (bit-perfect: WASAPI op Windows,
  /// hog mode op de Mac). Een uitgang die mpv niet (meer) ziet, wordt niet gekozen: mpv zou dan zwijgen. Alleen wat
  /// verandert, want mpv opent de uitgang daarvoor opnieuw.
  Future<void> kiesUitgang(String naam, {required bool exclusief}) async {
    final p = _player.platform;
    try {
      final doel = naam == 'auto' ? AudioDevice.auto() : uitgangen.where((d) => d.name == naam).firstOrNull;
      if (doel == null) {
        _log?.line('UITGANG $naam niet gezien door mpv — de systeemuitgang blijft');
      } else if (_player.state.audioDevice.name != doel.name) {
        await _player.setAudioDevice(doel);
      }
      if (p is NativePlayer && exclusief != _exclusief) {
        await p.setProperty('audio-exclusive', exclusief ? 'yes' : 'no');
        _exclusief = exclusief;
        await p.command(['ao-reload']);
        _log?.line('UITGANG exclusief: ${exclusief ? 'ja' : 'nee'}');
      }
    } catch (e) {
      _log?.line('UITGANG $naam niet gekozen: $e');
    }
  }

  /// De voorproef en het wisselen van versie spelen op dezelfde uitgang als het gewone spelen.
  Player _tweedeSpeler() {
    final p = Player();
    final d = _player.state.audioDevice;
    if (d.name != 'auto') unawaited(p.setAudioDevice(d).catchError((Object _) {}));
    return p;
  }

  /// Wat mpv NU speelt. Na [wordtLokaal] is dat nog het adres van de groeistroom, terwijl het nummer in
  /// de rij al het bestand in je bibliotheek is.
  String? get mpvAdres {
    final pl = _player.state.playlist;
    return pl.index >= 0 && pl.index < pl.medias.length ? pl.medias[pl.index].uri : null;
  }

  /// Het nummer dat via [adres] (een groeistroom) klinkt, staat nu in je bibliotheek als [t]: in de rij
  /// het echte nummer, zonder dat er iets opnieuw opent — mpv speelt gewoon door uit het geheugen van de
  /// groeistroom. Breekt de stroom daarna toch nog, dan opent het gewone hervatten dít bestand.
  void wordtLokaal(String adres, Track t) {
    var raak = false;
    for (var i = 0; i < _original.length; i++) {
      if (_original[i].path == adres) {
        _original[i] = t;
        raak = true;
      }
    }
    for (var i = 0; i < _order.length; i++) {
      if (_order[i].path == adres) {
        _order[i] = t;
        raak = true;
      }
    }
    // Of als stroomregel in de lopende radio ([speelStroomNuMetRest]).
    for (final it in List.of(_radio)) {
      if (!it.isLocal && it.url == adres) wordtLokaalInRadio(it, t);
    }
    if (raak) {
      _log?.line('GROEISTROOM in je bibliotheek: ${t.path}');
      // Op een gsm is wat je hoort nu de kopie hier: ook het icoontje en de kwaliteit zeggen dat.
      final url = mediaResolver(_speelPad(t.path));
      if (current?.path == t.path && !url.startsWith('http')) {
        herkomst = herkomstVan?.call(url);
        stroomGrens = kopieGrens?.call(_speelPad(t.path));
      }
      // De bewaarde rij droeg het adres van de stroom, en dat bestaat na een herstart niet meer.
      unawaited(_saveQueue());
      notifyListeners();
    }
  }

  /// Zoals [wordtLokaal], voor een radioregel: de regel [oud] (een groeistroom) wordt het nummer [t] uit
  /// je bibliotheek. Geeft de nieuwe regel terug, of null als [oud] niet meer in de rij staat.
  @override
  RadioItem? wordtLokaalInRadio(RadioItem oud, Track t) {
    final i = _radio.indexOf(oud);
    if (i < 0) return null;
    final nieuw = RadioItem(artist: oud.artist, title: oud.title, local: t, herhaling: oud.herhaling);
    _radio[i] = nieuw;
    _log?.line('GROEISTROOM in je bibliotheek (radio): ${t.path}');
    notifyListeners();
    return nieuw;
  }

  /// Manuele radio (19-11-2026): de plaatshouder [oud] van een voorstel wordt [nieuw] — het nummer dat je koos en dat
  /// nu binnen is — of verdwijnt (null: ✕ Weg). True als [oud] in de rij stond.
  ///
  /// Staat de plaatshouder nog vóór je, dan klinkt het nummer op die plek. Was de radio er al voorbij, dan komt het
  /// meteen na wat nu speelt: je koos het, dan hoor je het ook. Stond de radio stil (droog, of doorgeklikt tot het
  /// einde), dan begint het meteen — zoals bij [voegToeAanRadio].
  @override
  bool vervangInRadio(RadioItem oud, RadioItem? nieuw) {
    if (!radioMode) return false;
    final plek = vervangInRij(_radio, _radioIndex, oud, nieuw);
    if (plek == null) return false;
    _radioIndex = plek;
    if (nieuw != null && (_radioDroog || _wilVerder)) {
      _radioDroog = false;
      _wilVerder = false;
      _radioIndex = _radio.indexOf(nieuw);
      unawaited(_openRadioCurrent());
      return true; // die roept zelf notifyListeners aan
    }
    notifyListeners();
    return true;
  }

  /// Hetzelfde nummer opnieuw openen en terugspringen naar waar het afbrak.
  ///
  /// Niet [_openCurrent], want die zet de teller terug naar nul en meldt het nummer opnieuw als
  /// "nu gestart" — dan zou een hik onderweg je plek in het nummer kosten én de geschiedenis
  /// vervuilen met een tweede keer hetzelfde liedje.
  Future<void> _hervatOpDezelfdePlek() async {
    // **De luisterteller wordt hier met opzet NIET teruggezet.** Dit is dezelfde opname die
    // doorloopt na een afgebroken stroom, geen nieuw nummer: opnieuw beginnen zou de tijd die je al
    // geluisterd hebt weggooien, en had het al genoeg geteld dan zou het dubbel meetellen. Het
    // terugspringen naar [plek] komt binnen als één sprong die groter is dan [_maxStap] en wordt
    // daar genegeerd in plaats van bijgeteld. "Doet niets" is hier de correctheid.
    final t = current;
    if (t == null) return;
    final plek = position;
    try {
      final bron = _bron(t.path);
      // Gelijk volume: NIET herrekenen (zelfde nummer), maar de lopende waarde overnemen onder het
      // adres dat nu opent. Na een hapering kiest de stroomstand een ander adres (`maxRate=`), of is
      // intussen een vooruit-kopie binnen; zonder dit vond de haak dat adres niet en sprong een luid
      // nummer halverwege 6–9 dB omhoog. Veilig: dezelfde opname, dus met zijn eigen piek berekend.
      final lopend = luidheidToegepast ?? Bijstelling(_luidheidGezet.isNaN ? 0 : _luidheidGezet, Bijstelbron.nummer);
      _onthoudLuidheid(bron, lopend, t.title);
      await _player.open(Media(bron), play: true);
      if (plek <= Duration.zero) return;

      // **Een seek vlak na open() wordt stil genegeerd** zolang libmpv het bestand nog niet geladen
      // heeft. Dat stond al uitgeschreven boven de lus in [restore] — en ik liep er recht in: de
      // eerste versie hiervan sprong terug naar nul, en in het logboek zag je alleen dat het nummer
      // niet oversloeg, niet dát je je plek kwijt was.
      //
      // Daar kan op `duration` gewacht worden omdat die bij een koude start nog nul is. Hier niet:
      // het is hetzelfde nummer, dus die waarde staat er al. Vandaar proberen tot de teller er
      // werkelijk staat, en het opschrijven als dat niet lukt. Een reparatie die zichzelf niet kan
      // controleren is de vorige fout nog een keer.
      // EERST wachten tot het bestand echt loopt, dan pas springen.
      //
      // De vorige versie begon meteen te seeken en probeerde het twintig keer. Het logboek van een
      // echte rit liet zien dat dat niet genoeg is:
      //
      //   HERVAT maar NIET teruggesprongen naar 0:03:47 — staat op 0:00:00
      //
      // Het nummer begon dus gewoon opnieuw. Zolang libmpv het bestand nog aan het openen is wordt
      // een seek stil weggegooid, en twee seconden proberen was te kort voor een stroom die net
      // afgebroken was en opnieuw moest verbinden. Een teller die loopt is het bewijs dat hij er
      // klaar voor is.
      for (var i = 0; i < 100 && position <= Duration.zero && duration <= Duration.zero; i++) {
        await Future.delayed(const Duration(milliseconds: 100));
        // Intussen overgeslagen of doorgeklikt: dan hoort deze sprong bij een ander nummer.
        if (current?.path != t.path) return;
      }
      for (var poging = 0; poging < 60; poging++) {
        if (current?.path != t.path) return;
        await _player.seek(plek);
        await Future.delayed(const Duration(milliseconds: 150));
        if ((position - plek).abs() < const Duration(seconds: 3)) return;
      }
      _log?.line('HERVAT maar NIET teruggesprongen naar $plek — staat op $position');
    } catch (e) {
      _log?.line('HERVATTEN MISLUKT: $e');
    }
  }

  /// Where a new queue goes when a speaker has the music. Set by main to the cast target; null on a
  /// device that is not casting, and then nothing here changes.
  ///
  /// Returning true means the speaker took it and this device stays silent. Without this, tapping a
  /// track while casting started it HERE: the phone began playing out loud while the KEF carried on
  /// with the queue it had been given. Every entry point goes through [playQueue], so this is the
  /// one seam that covers a track row, an album's play button and the shuffle-everything button
  /// alike.
  /// Geeft terug WELKE nummers de speaker gekregen heeft, in die volgorde -- of null als hij niets nam.
  ///
  /// Niet zomaar true/false, en dat is de reparatie. De overdracht filtert de lijst op wat de pc kan
  /// serveren, en elk nummer dat wegvalt schoof alles erachter op terwijl de index in de OUDE lijst
  /// bleef wijzen. Bij shuffle-all over een hele bibliotheek is dat gegarandeerd mis: de app toonde een
  /// ander album dan er klonk. Door de aangenomen lijst terug te geven lopen beide kanten per definitie
  /// gelijk, in plaats van dat er twee keer hetzelfde gerekend moet worden.
  Future<List<Track>?> Function(List<Track> tracks, int index)? castQueue;

  /// Hoe vaak er bewust iets is gaan spelen (een rij, een adres, een radio) — niet het vanzelf
  /// doorgaan naar het volgende nummer. Zo weet wie iets op de achtergrond haalt ([NieuwSpeler] in
  /// main.dart) of je intussen zelf iets anders koos.
  int keuzes = 0;

  @override
  Future<void> playQueue(List<Track> tracks, int index, {Uint8List? cover}) {
    bijZelfGekozen?.call(tracks, index);
    return _speelRij(tracks, index, cover: cover);
  }

  Future<void> _speelRij(List<Track> tracks, int index, {Uint8List? cover}) async {
    keuzes++;
    if (await _handedToSpeaker(tracks, index, cover)) return;
    verderOmdat(kVerderZelfGekozen);
    _zelfGekozen
      ..clear()
      ..addAll([if (index >= 0 && index < tracks.length) tracks[index].path]);
    _verlaatRadio();
    _resumable = true;
    resumedPaused = false;
    currentCover = cover;
    _original = List.of(tracks);
    _rebuildOrder(start: (index >= 0 && index < _original.length) ? _original[index] : null);
    await _openCurrent();
    _saveQueue();
  }

  /// Verder luisteren waar een ander toestel was (Saber, 17-10-2026): dezelfde wachtrij in dezelfde
  /// volgorde, op dezelfde plek in het nummer, met dezelfde shuffle en herhalen. Zie
  /// verder_luisteren.dart.
  ///
  /// De volgorde komt al geschud binnen (het andere toestel meldt zijn speelvolgorde), dus hier wordt
  /// niet opnieuw geschud: shuffle gaat alleen als STAND mee. Staat er een speaker klaar, dan gaat het
  /// daarheen, zoals bij elke andere wachtrij.
  @override
  Future<void> neemOver(List<Track> rij, int index, Duration positie,
      {bool spelen = true, bool shuffle = false, RepeatMode herhaal = RepeatMode.off}) async {
    if (rij.isEmpty) return;
    final plek = index.clamp(0, rij.length - 1);
    if (_bijSpeaker != null) {
      await _speelRij(rij, plek);
      if (positie > const Duration(seconds: 1)) seek(positie);
      return;
    }
    verderOmdat(kVerderOvergenomen);
    _zelfGekozen.clear();
    _verlaatRadio();
    _resumable = true;
    resumedPaused = false;
    currentCover = null;
    this.shuffle = shuffle;
    repeat = herhaal;
    _original = List.of(rij);
    _order = List.of(rij);
    _index = plek;
    // Klaarzetten (`spelen: false`) opent gepauzeerd: tot 3.9.778 opende het spelend en pauzeerde het pas na het spoelen.
    // Dat klonk even (Saber, 03-12-2026: "komt op mac"), en de melding "speelt" telde als overname — zie
    // `VerderLuisteren._laadtGevolgd`.
    if (shuffle) bijHervatten?.call(_order, hoe: 'overgenomen', vanaf: plek, generatie: ++_schudGeneratie);
    // Opent er intussen iets anders, dan is dit voorbij: niet meer spoelen, en vooral niet pauzeren. 12-12-2026: de tv
    // volgde de pc en zette diens volgende nummer gepauzeerd klaar; 78 ms later kwam de overname (spelen), en het einde
    // van het klaarzetten pauzeerde wat de tv net overnam. Niemand speelde nog.
    // Meteen op de plek openen (12-12-2026): tot 3.9.798 opende hij spelend op 0:00 en spoelde hij pas als de duur er
    // was. Gemeten: de eerste melding na een overname zei "speelt op 0,02 s", een halve seconde later pas de plek.
    final open = _openCurrent(spelen: spelen, vanaf: positie > const Duration(seconds: 1) ? positie : Duration.zero);
    final mijn = _openTeller;
    await open;
    if (_openTeller != mijn) return;
    if (positie > const Duration(seconds: 1)) {
      // Pas als libmpv het bestand kent (de duur is er), anders valt het zoeken stil weg — zie
      // [restore].
      for (var i = 0; i < 40 && duration <= Duration.zero; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 75));
      }
      if (_openTeller != mijn) return;
      // Normaal staat hij er al; alleen als het openen op de plek niet lukte (een groeistroom), nog spoelen.
      final ernaast = (position - positie).abs() > const Duration(seconds: 2);
      if (ernaast && (duration <= Duration.zero || positie < duration)) await _player.seek(positie);
    }
    if (_openTeller != mijn) return;
    if (!spelen && playing) await _player.pause();
    _saveQueue();
    notifyListeners();
  }

  /// Hand a queue to the speaker, and keep it here WITHOUT opening it.
  ///
  /// The queue and the cover still live locally, because every screen reads the title, the artist
  /// and the sleeve from here — the difference is only that libmpv is never asked to play it.
  Future<bool> _handedToSpeaker(List<Track> tracks, int index, Uint8List? cover) async {
    final hand = castQueue;
    if (hand == null || tracks.isEmpty) return false;
    final aangenomen = await hand(tracks, index);
    if (aangenomen == null || aangenomen.isEmpty) return false;
    // Whatever was coming out of this device stops: the point is that it plays THERE.
    if (playing) await _player.pause();
    _verlaatRadio();
    _resumable = true;
    resumedPaused = false;
    currentCover = cover;
    // De lijst die de SPEAKER heeft, niet de lijst die gevraagd was. Zo betekent "nummer 5" aan beide
    // kanten hetzelfde, en hoeft niemand een index om te rekenen.
    _original = List.of(aangenomen);
    // De volgorde staat al vast: hij is hier geschud en zo doorgegeven. Opnieuw ordenen zou hem
    // herschudden en daarmee weer laten afwijken van wat er speelt.
    _order = List.of(aangenomen);
    _index = _order.isEmpty ? -1 : 0;
    playing = false;
    position = Duration.zero;
    notifyListeners();
    _saveQueue();
    return true;
  }

  /// Geef de wachtrij die hier staat door aan de speaker die zojuist gekozen is.
  ///
  /// Eén weg naar buiten, en dat is het punt: de speakerkiezer bouwde zijn eigen overdracht en nam
  /// daardoor de aangenomen lijst niet over. Alles wat [_handedToSpeaker] regelt -- filteren, de lijst
  /// van de SPEAKER aannemen, hier stil worden -- gold daar niet.
  ///
  /// False als er niets te sturen viel of de speaker het weigerde; de aanroeper zet de keuze dan terug.
  Future<bool> handOverToSpeaker() =>
      _handedToSpeaker(_order, _index < 0 ? 0 : _index, currentCover);

  /// De speaker zegt bij welk nummer hij is; volg dat.
  ///
  /// Zonder dit staat de app stil op het nummer dat bij de overdracht is doorgegeven terwijl de speaker
  /// verder loopt -- de balk, de hoes en het album op het scherm horen dan bij iets wat niet klinkt.
  /// Alleen de index verschuift: er wordt hier niets geopend of gespeeld, want het geluid komt daar
  /// vandaan.
  /// De speaker heeft iets nieuws gemeld -- desnoods alleen dat hij nog steeds speelt.
  ///
  /// Zonder dit ververst de mediasessie alleen als libmpv iets doet, en die staat tijdens het casten
  /// stil. De melding en het vergrendelscherm bleven dan hangen op de stand van de overdracht: pauze
  /// je op de Sonos, dan bleef de knop een pauzeknop.
  ///
  /// **Ook de enige voeding van de luisterteller tijdens het casten**, want
  /// libmpv staat dan stil en [position] blijft op nul. Tot 28-08-2026 telde een nummer dat je naar
  /// de Sonos stuurde daardoor helemaal niet mee.
  void speakerMeldde() {
    final p = _bijSpeaker?.position;
    if (p != null) _telMee(p);
    notifyListeners();
  }

  void followSpeaker(int index) {
    if (index < 0 || index >= _order.length || index == _index) return;
    _index = index;
    position = Duration.zero;
    _nieuwVoorDeTelling(current);
    // Een ANDER nummer, dus niet via refreshCover: die houdt bij een leeg antwoord vast wat er
    // staat, en dat is hier de hoes van het album waarmee de overdracht begon. Op de Mac naar de
    // Sonos stond zo Whitney Houston boven een nummer van Michael Jackson, hele wachtrij lang.
    _zetHoes(zelfdeNummer: false);
    notifyListeners();
  }

  /// Shuffle the whole library (or any list): every track plays exactly once (repeat
  /// off), starting from a random one. Scales to tens of thousands of tracks.
  @override
  Future<void> shuffleAll(List<Track> tracks) async {
    bijZelfGekozen?.call(tracks, -1);
    // Shuffled HERE and then handed over in that order: the speaker is given one track at a time,
    // so it has no notion of shuffling a queue itself.
    //
    // **Eén trekking, en die loopt door [ordenVoor].** Hier stond een eigen `..shuffle()` — en een
    // tweede, verderop, die de lijst nóg eens schudde. Twee shuffle-wegen naast elkaar is precies
    // hoe er één achterblijft zonder weging: de knop "Shuffle alles" ging langs de ene, het
    // shuffle-icoontje langs de andere.
    final shuffled = ordenVoor(tracks, null, shuffle: true, gewicht: _gewichtVanNummer, laag: schudLaag).order;
    // Was deze hele lijst deze ronde al aan de beurt, dan begint er een nieuwe ([bijRondeOm]).
    _rondeOmIn(tracks);
    // Een nieuwe trekking: wat hierna begint, hoort bij deze shuffle ([bijNummerVoorbij]). Het logboek pas ná het openen
    // van het eerste nummer, zodat het laatste nummer van de vorige shuffle nog bij die vorige landt.
    final generatie = ++_schudGeneratie;
    if (await _handedToSpeaker(shuffled, 0, null)) {
      shuffle = true;
      bijSchudden?.call(shuffled, hoe: 'Shuffle alles', generatie: generatie);
      notifyListeners();
      return;
    }
    verderOmdat(kVerderZelfGekozen);
    _zelfGekozen.clear();
    _verlaatRadio();
    _resumable = true;
    resumedPaused = false;
    shuffle = true;
    currentCover = null;
    _original = List.of(tracks);
    // Dezelfde lijst die de speaker hierboven zou hebben gekregen; niet nog een keer schudden.
    _order = shuffled;
    _index = _order.isEmpty ? -1 : 0;
    await _openCurrent();
    bijSchudden?.call(shuffled, hoe: 'Shuffle alles', generatie: generatie);
    _saveQueue();
  }

  /// De hoes van een nummer dat nog binnenkomt ([adres], zie [playUrl]): alleen als dat nog speelt en er nog
  /// geen hoes staat. Saber, 20-10-2026: de hoezen "lopen nu achter op de downloads en radio".
  void toonStroomHoes(String adres, Uint8List bytes) {
    if (current?.path != adres || _hoesNu != null) return;
    currentCover = bytes;
    notifyListeners();
  }

  /// A/B: de bron van het spelende nummer als dat niet het nummer zelf is, maar een klaargezette kopie ([vergelijk]).
  String? get vergelijkBron {
    final v = _vergelijk;
    return v != null && v.pad == current?.path ? v.adres : null;
  }

  ({String pad, String adres})? _vergelijk;

  /// Wat A kreeg toen B begon: terug naar A is weer precies dat (eerlijk A/B, [abVersterking]).
  Bijstelling? _abA;

  /// Het bestand van het spelende nummer is losgelaten ([laatBestandLos]): niets heeft het nu open.
  bool get losgelaten => _losgelaten && current?.path == _losVoor;
  bool _losgelaten = false;
  String? _losVoor;

  /// A/B (Saber, 25-10-2026: "A/B op dezelfde seconde"): het spelende nummer verder op [adres] — B, een klaargezette
  /// studio-, cd- of vinylkopie (op de pc een pad, op een toestel `/kandidaat/` op de pc) — of met null weer op het
  /// nummer zelf (A). Op dezelfde seconde, spelend als het speelde. Niet als een speaker de muziek heeft: die speelt
  /// zijn eigen rij. Geeft terug of het lukte.
  ///
  /// [meting]: de luidheid van B (de pc meet hem bij het klaarzetten). Dan krijgt B zoveel versterking dat hij even
  /// luid klinkt als A nu — anders hoor je bij A/B vooral welke harder staat ([abVersterking]).
  Future<bool> vergelijk(String? adres, {Luidheidsmeting? meting}) async {
    final t = current;
    if (t == null || _bijSpeaker != null) return false;
    final wasB = vergelijkBron != null;
    final lopend = luidheidToegepast ?? Bijstelling(_luidheidGezet.isNaN ? 0 : _luidheidGezet, Bijstelbron.nummer);
    if (!wasB) _abA = lopend;
    final a = _abA ?? lopend;
    final b = adres == null ? a : abVersterking(a, meting);
    _vergelijk = adres == null ? null : (pad: t.path, adres: adres);
    if (adres == null) _abA = null;
    _log?.line('A/B: ${adres == null ? 'A (het nummer zelf)' : 'B ($adres)'} op $position, '
        '${b.db.toStringAsFixed(1)} dB — ${t.title}');
    await _openOpZelfdePlek(t, adres ?? t.path, plek: position, spelen: playing, luidheid: b);
    return true;
  }

  /// Laat het bestand los dat het spelende nummer nu open heeft (A of B): "Deze houden" vervangt het nummer, en Windows
  /// vervangt of verplaatst geen bestand dat open staat. Daarna [heropenNaLoslaten] op dezelfde plek.
  Future<({Duration plek, bool speelde})> laatBestandLos() async {
    final plek = position, speelde = playing;
    _vergelijk = null;
    _losgelaten = true;
    _losVoor = current?.path;
    await _player.stop();
    notifyListeners();
    return (plek: plek, speelde: speelde);
  }

  /// Na [laatBestandLos]: het nummer opnieuw open, op [plek] — nu het bestand dat je hield. [pad]: waar het nu staat,
  /// als dat veranderde (een andere extensie).
  Future<void> heropenNaLoslaten(({Duration plek, bool speelde}) stand, {String? pad}) async {
    final t = current;
    _losgelaten = false;
    if (t == null) return;
    var nu = t;
    if (pad != null && pad != t.path) {
      nu = trackResolver?.call(pad) ?? Track(path: pad, title: t.title, artist: t.artist, album: t.album);
      if (radioMode) return; // de radio heeft zijn eigen rij; daar alleen het volgende nummer
      final i = _order.indexWhere((x) => x.path == t.path);
      if (i >= 0) _order[i] = nu;
      final j = _original.indexWhere((x) => x.path == t.path);
      if (j >= 0) _original[j] = nu;
    }
    await _openOpZelfdePlek(nu, nu.path, plek: stand.plek, spelen: stand.speelde);
  }

  // ── Tussendoor beluisteren ────────────────────────────────────────────────

  /// Een klaargezette kopie beluisteren zonder iets van de wachtrij aan te raken (Saber, 26-10-2026: "als ik op
  /// beluisteren knop klik … mag het wel niet men wachtrij weggooien, ik wil kunnen beluisteren men actuele liedje
  /// stopt dan even om te beluisteren, dan klik ik op gebruiken of weg, en dan moet men liedje hervatten en men
  /// wachtrij moet er nog staan"). Hier stond `playQueue` (de hele plaat als nieuwe rij) of `playUrl` (een rij van
  /// één): de rij was weg.
  ///
  /// Een TWEEDE speler: de eerste pauzeert op zijn plek, met zijn rij, zijn radio en zijn bestand, en wordt niet
  /// aangeraakt. De tweede speelt [Track] [t] zelf (A, jouw kopie) of [b] (B, de nieuwe), A/B op dezelfde seconde
  /// ([tussendoorAB]), even luid ([abVersterking] met [meting]). [tussendoorKlaar] laat hem los (het bestand is dan
  /// dicht: houden kan het vervangen) en zet de eerste weer aan als hij speelde.
  ///
  /// Niet als een speaker de muziek heeft: die speelt zijn eigen rij, en dat doet de pc ([naarSpeaker]; zie
  /// `CastManager.tussendoor`). Geeft terug of het lukte.
  Future<bool> tussendoor(Track t, String b, {Luidheidsmeting? meting}) async {
    if (_bijSpeaker != null) return false;
    final al = _tussendoor;
    final speelde = al?.speelde ?? playing;
    if (al == null && playing) await _player.pause();
    final vers = trackResolver?.call(t.path) ?? t;
    final f = luidheidVoor;
    final luidA = f == null ? Bijstelling.nul : f(vers, rij: [vers], plek: 0, opVolgorde: true);
    final luidB = abVersterking(luidA, meting);
    _tussendoor = (t: vers, b: b, opB: true, speelde: speelde, luidA: luidA, luidB: luidB);
    _log?.line('TUSSENDOOR: B ($b) — ${vers.title}; de rij blijft staan'
        '${speelde ? ', het spelende nummer wacht' : ''}');
    notifyListeners();
    return _proefOpen(b, luidB.db, plek: Duration.zero, spelen: true);
  }

  /// Wat er tussendoor beluisterd wordt: het nummer, en of B (de nieuwe kopie) klinkt. Null: niets.
  ({Track t, bool opB})? get tussendoorStand => _tussendoor == null ? null : (t: _tussendoor!.t, opB: _tussendoor!.opB);

  /// Speelt de tweede speler nu ([tussendoor])?
  bool get tussendoorSpeelt => _tussendoor != null && (_proef?.state.playing ?? false);

  /// A en B wisselen bij het tussendoor beluisteren, op dezelfde seconde.
  Future<bool> tussendoorAB() async {
    final td = _tussendoor;
    final p = _proef;
    if (td == null || p == null) return false;
    final naarB = !td.opB;
    final plek = p.state.position, spelen = p.state.playing;
    _tussendoor = (t: td.t, b: td.b, opB: naarB, speelde: td.speelde, luidA: td.luidA, luidB: td.luidB);
    _log?.line('TUSSENDOOR: ${naarB ? 'B' : 'A'} op $plek — ${td.t.title}');
    notifyListeners();
    return _proefOpen(naarB ? td.b : td.t.path, (naarB ? td.luidB : td.luidA).db, plek: plek, spelen: spelen);
  }

  /// Tussendoor beluisteren stoppen. [hervat]: het nummer dat speelde, gaat verder waar het stond. Geeft terug of het
  /// speelde — wie eerst nog iets vervangt ("Gebruiken"), zet het daarna zelf weer aan ([speelAf]).
  Future<bool> tussendoorKlaar({bool hervat = true}) async {
    final td = _tussendoor;
    if (td == null) return false;
    _tussendoor = null;
    try {
      // Stop sluit het bestand: anders kan Windows het niet vervangen of weggooien.
      await _proef?.stop();
    } catch (_) {}
    _log?.line('TUSSENDOOR klaar${td.speelde && hervat ? ' — het nummer gaat verder' : ''}');
    if (hervat && td.speelde && !playing && _bijSpeaker == null) await _player.play();
    notifyListeners();
    return td.speelde;
  }

  ({Track t, String b, bool opB, bool speelde, Bijstelling luidA, Bijstelling luidB})? _tussendoor;

  // ── Voorproef (Saber, 23-11-2026) ─────────────────────────────────────────

  /// Een fragment beluisteren zonder iets te downloaden en zonder de rij aan te raken: de AI-lijst ("ja van deezer"),
  /// Bronnen en zoekresultaten ("kunnen we ook gebruiken als ik een liedjes zoek en nie zeker weet of het dit is").
  /// Dezelfde tweede speler als [tussendoor]: het spelende nummer pauzeert op zijn plek en gaat na [voorproefKlaar]
  /// verder. [bron]: een http(s)-adres — een fragment van Deezer of iTunes (30 s), of een groeistroom (de Soulseek-proef).
  /// [sleutel]: wat er klinkt, voor de knop die het startte ([voorproefVan]). [duur]: stopt vanzelf (de Soulseek-proef: het
  /// begin van het nummer); een fragment stopt aan zijn eigen einde. Niet tijdens [tussendoor]. Geeft terug of het lukte.
  Future<bool> voorproef(String bron, {required String sleutel, Duration? duur}) async {
    if (_tussendoor != null) return false;
    final al = _voorproef;
    // Met een speaker speelt de pc de rij; die laten we gaan — de proef klinkt hier, op dit toestel.
    final speelde = al?.speelde ?? (playing && _bijSpeaker == null);
    if (al == null && speelde) await _player.pause();
    _voorproef = (sleutel: sleutel, speelde: speelde);
    _voorproefKlok?.cancel();
    _voorproefKlok = duur == null ? null : Timer(duur, () => unawaited(voorproefKlaar(sleutel: sleutel)));
    _log?.line('VOORPROEF: $sleutel${duur == null ? '' : ' (${duur.inSeconds} s)'}${speelde ? ' — het spelende nummer wacht' : ''}');
    notifyListeners();
    try {
      final p = _proef ??= _tweedeSpeler();
      final n = p.platform;
      if (n is NativePlayer) {
        if (!_proefKlaar) {
          await n.setProperty('replaygain', 'no');
          _proefKlaar = true;
        }
        await n.setProperty('replaygain-fallback', '0');
      }
      await p.setVolume(_volumeUit);
      await _voorproefEinde?.cancel();
      _voorproefEinde = p.stream.completed.listen((klaar) {
        if (klaar && _voorproef?.sleutel == sleutel) unawaited(voorproefKlaar(sleutel: sleutel));
      });
      await p.open(Media(bron), play: true);
      return true;
    } catch (e) {
      _log?.line('VOORPROEF mislukt: $e');
      await voorproefKlaar(sleutel: sleutel);
      return false;
    }
  }

  /// Wat er nu als voorproef klinkt ([voorproef]), of null.
  String? get voorproefVan => _voorproef?.sleutel;

  /// De voorproef stoppen. [sleutel]: alleen als die nog klinkt (een oude klok stopt geen nieuwe proef). [hervat]: het
  /// nummer dat speelde, gaat verder waar het stond.
  Future<void> voorproefKlaar({String? sleutel, bool hervat = true}) async {
    final vp = _voorproef;
    if (vp == null || (sleutel != null && vp.sleutel != sleutel)) return;
    _voorproef = null;
    _voorproefKlok?.cancel();
    _voorproefKlok = null;
    try {
      await _proef?.stop();
    } catch (_) {}
    _log?.line('VOORPROEF klaar${vp.speelde && hervat ? ' — het nummer gaat verder' : ''}');
    if (hervat && vp.speelde && !playing && _bijSpeaker == null) await _player.play();
    notifyListeners();
  }

  ({String sleutel, bool speelde})? _voorproef;
  Timer? _voorproefKlok;
  StreamSubscription<bool>? _voorproefEinde;

  /// De tweede speler, voor [tussendoor]. Pas gemaakt bij de eerste keer, en daarna bewaard.
  Player? _proef;
  bool _proefKlaar = false;

  /// [bron] open in de tweede speler, met [db] versterking (zoals [_luidheidHaak] doet bij de eerste), op [plek].
  Future<bool> _proefOpen(String bron, double db, {required Duration plek, required bool spelen}) async {
    try {
      final p = _proef ??= _tweedeSpeler();
      final n = p.platform;
      if (n is NativePlayer) {
        if (!_proefKlaar) {
          await n.setProperty('replaygain', 'no');
          _proefKlaar = true;
        }
        await n.setProperty('replaygain-fallback', luidheidVoorStand(_stand, db).toStringAsFixed(2));
      }
      await p.setVolume(_volumeUit);
      await p.open(Media(mediaResolver(bron)), play: spelen);
      if (plek > Duration.zero) {
        for (var i = 0; i < 50 && p.state.duration <= Duration.zero; i++) {
          await Future.delayed(const Duration(milliseconds: 100));
        }
        for (var poging = 0; poging < 30; poging++) {
          await p.seek(plek);
          await Future.delayed(const Duration(milliseconds: 150));
          if ((p.state.position - plek).abs() < const Duration(seconds: 3)) break;
        }
      }
      notifyListeners();
      return true;
    } catch (e) {
      _log?.line('TUSSENDOOR OPENEN MISLUKT: $e');
      return false;
    }
  }

  /// Heeft een speaker de muziek ([Speakerbediening])? Dan beluister je daar, via de pc.
  bool get naarSpeaker => _bijSpeaker != null;

  // ── Versies (versies.dart) ────────────────────────────────────────────

  /// Welke versie er voor een nummer speelt als je niets kiest: het pad van die versie, of het pad zelf. Gezet door
  /// main.dart (`library.speelPadVoor`). Null: altijd het nummer zelf.
  String Function(String path)? versieVoor;

  /// Een versie die je tijdens het spelen koos ([wisselVersie]): alleen voor dit nummer, tot er een ander begint.
  ({String anker, String pad})? _versieGekozen;

  /// Gaat omhoog bij elk nieuw nummer en elke wissel: een wissel die nog liep, houdt dan op.
  int _versieWissel = 0;

  /// Het bestand dat er voor [path] klinkt.
  String _speelPad(String path) {
    final g = _versieGekozen;
    if (g != null && g.anker == path) return g.pad;
    return versieVoor?.call(path) ?? path;
  }

  /// De leider van een groep speelt een andere versie van het spelende nummer (samen.dart, `_volgVersie`): die hier ook,
  /// op dezelfde plek. Gelijk springen doet de volger daarna zelf.
  Future<void> volgVersie(String pad) async {
    final t = current;
    if (t == null || _speelPad(t.path) == pad) return;
    _versieGekozen = (anker: t.path, pad: pad);
    _versieWissel++;
    _log?.line('VERSIE VAN DE LEIDER — ${t.title}: ${pad.split(RegExp(r'[\\/]')).last}');
    await _hervatOpDezelfdePlek();
  }

  /// Het bestand dat er voor [path] gaat klinken — voor wie het alvast wil klaarzetten (het vooruithalen in main.dart).
  ///
  /// **Waarom (29-10-2026).** Het vooruithalen haalde het nummer uit de rij (bij "Etta James – At Last" de 24/96), en de
  /// speler speelde de gekozen versie (de 24/192): de kopie stond onder het verkeerde pad, en het nummer kwam twee keer
  /// over de lijn (stroom.log 28-10, 10:55 en 10:59 op een zwakke wifi).
  String speelPadVan(String path) => _speelPad(path);

  /// Het pad van wat er nu klinkt voor het spelende nummer: het nummer zelf, of een versie ervan.
  String? get speelPad {
    final t = current;
    return t == null ? null : _speelPad(t.path);
  }

  /// Hoe lang de overvloei duurt (Saber, 26-10-2026: "kort overvloeien"), en de terugweg naar de eerste speler — die is
  /// korter: daar klinkt aan beide kanten hetzelfde bestand.
  static const kVersieOvervloei = Duration(milliseconds: 300);
  static const kVersieTerug = Duration(milliseconds: 150);

  /// Tijdens het spelen naar een andere versie van het nummer (Saber, 26-10-2026: *"tijdens het spelen wil ik
  /// probleemloos, vloeiend kunnen springen van cd, naar studio of vinyl, en andersom"*). Op hetzelfde moment in de muziek
  /// ([VersieInfo.plekVanAnker]: een vinylrip begint vaak later en draait niet precies op toeren), even luid (elke versie
  /// heeft haar eigen meting), met een korte overvloei.
  ///
  /// Zo: de tweede speler opent [naar] stil, iets vóór; zodra hij loopt, schuift hij bij tot hij gelijk loopt met de
  /// eerste, en dan vloeit de eerste in [kVersieOvervloei] over naar de tweede. Daarna neemt de eerste speler het stil
  /// weer over — op hetzelfde bestand, dus zonder dat je iets hoort — zodat de rij, de telling en het volgende nummer bij
  /// hem blijven. Op pauze: gewoon op de plek open.
  ///
  /// [lijst]: alle versies (`library.versiesVan`), om te weten wat er nu klinkt. Niet als een speaker de muziek heeft:
  /// dat doet de pc (`CastManager.wisselVersie`). Geeft terug of het lukte.
  Future<bool> wisselVersie(VersieInfo naar, List<VersieInfo> lijst) async {
    final t = current;
    if (t == null || _bijSpeaker != null || _tussendoor != null) return false;
    final nuPad = _speelPad(t.path);
    if (nuPad == naar.track.path) return true;
    final van = lijst.where((v) => v.track.path == nuPad).firstOrNull ?? lijst.where((v) => v.anker).firstOrNull;
    if (van == null) return false;
    final gen = ++_versieWissel;
    final vorige = _versieGekozen;
    _versieGekozen = (anker: t.path, pad: naar.track.path);
    final f = luidheidVoor;
    final luid = f == null ? Bijstelling.nul : f(naar.track, rij: _order, plek: _index, opVolgorde: !shuffle);
    final volume = _volumeUit;
    int naarPlek(Duration hoofd) => naar.plekVanAnker(van.ankerPlek(hoofd.inMilliseconds));
    _log?.line('VERSIE: ${van.label} → ${naar.label} op ${position.inMilliseconds} ms '
        '(daar ${naarPlek(position)} ms), ${luid.db.toStringAsFixed(1)} dB — ${t.title}');
    notifyListeners();
    if (!playing) {
      await _openOpZelfdePlek(t, t.path, plek: Duration(milliseconds: naarPlek(position)), spelen: false, luidheid: luid);
      luidheidNu = luid;
      notifyListeners();
      return true;
    }
    final proef = _proef ??= _tweedeSpeler();
    try {
      // 1. De tweede speler: stil, op de plek waar de eerste zo zal zijn.
      final n = proef.platform;
      if (n is NativePlayer) {
        if (!_proefKlaar) {
          await n.setProperty('replaygain', 'no');
          _proefKlaar = true;
        }
        await n.setProperty('replaygain-fallback', luidheidVoorStand(_stand, luid.db).toStringAsFixed(2));
      }
      await proef.setVolume(0);
      final url = mediaResolver(naar.track.path);
      // Onderweg zet de pc het nummer eerst helemaal om (lan/transcode.dart): dan duurt het even voor het speelt, en de
      // eerste speler loopt intussen gewoon door. Zo ver vooruit openen helpt dan niet; bijschuiven hieronder wel.
      final omzetten = grensUitUrl(url) != null || eqUitUrl(url) != null;
      const voor = Duration(milliseconds: 400);
      await proef.open(Media(url, start: Duration(milliseconds: naarPlek(position + voor))), play: true);
      // Wachten tot hij echt loopt (een stroom van de pc kan even duren, omgezet nog langer).
      final tot = DateTime.now().add(omzetten ? const Duration(seconds: 25) : const Duration(seconds: 8));
      while (!proef.state.playing || proef.state.position <= Duration.zero) {
        if (gen != _versieWissel || current?.path != t.path) throw const _WisselGestopt();
        if (DateTime.now().isAfter(tot)) throw StateError('de nieuwe versie begon niet');
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      // 2. Gelijk laten lopen: hooguit drie keer bijschuiven.
      for (var poging = 0; poging < 3; poging++) {
        final verschil = proef.state.position.inMilliseconds - naarPlek(position);
        if (verschil.abs() <= 40) break;
        await proef.seek(Duration(milliseconds: naarPlek(position) + 60));
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      if (gen != _versieWissel || current?.path != t.path) throw const _WisselGestopt();
      // 3. Overvloeien: de eerste zachter, de tweede harder (even sterk: cos/sin).
      const stappen = 12;
      for (var i = 1; i <= stappen; i++) {
        final x = i / stappen;
        await Future.wait([
          _player.setVolume(volume * cos(x * pi / 2)),
          proef.setVolume(volume * sin(x * pi / 2)),
        ]);
        await Future<void>.delayed(kVersieOvervloei ~/ stappen);
      }
      // 4. De eerste speler neemt het stil weer over, op hetzelfde bestand.
      final bron = _bron(t.path);
      _onthoudLuidheid(bron, luid, t.title);
      luidheidNu = luid;
      await _player.open(Media(bron, start: proef.state.position + voor), play: true);
      final hoofdTot = DateTime.now().add(omzetten ? const Duration(seconds: 25) : const Duration(seconds: 8));
      while ((!playing || position <= Duration.zero) && DateTime.now().isBefore(hoofdTot)) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      if (!playing) {
        // De eerste speler kwam niet op gang: dan zelf op de plek van de tweede verder, en die stil.
        final plek = proef.state.position;
        await _player.setVolume(_volumeUit);
        await proef.stop();
        await _openOpZelfdePlek(t, t.path, plek: plek, spelen: true, luidheid: luid);
        _log?.line('VERSIE: de eerste speler kwam niet op gang — opnieuw geopend op ${plek.inMilliseconds} ms');
        notifyListeners();
        return true;
      }
      for (var poging = 0; poging < 3; poging++) {
        final verschil = position.inMilliseconds - proef.state.position.inMilliseconds;
        if (verschil.abs() <= 30) break;
        await _player.seek(proef.state.position + const Duration(milliseconds: 60));
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      // Hetzelfde bestand aan beide kanten: lineair, dan blijft het samen even luid.
      const terug = 6;
      for (var i = 1; i <= terug; i++) {
        final x = i / terug;
        await Future.wait([_player.setVolume(volume * x), proef.setVolume(volume * (1 - x))]);
        await Future<void>.delayed(kVersieTerug ~/ terug);
      }
      await proef.stop();
      await _player.setVolume(_volumeUit);
      _log?.line('VERSIE: klaar — ${naar.label} op ${position.inMilliseconds} ms');
      notifyListeners();
      return true;
    } catch (e) {
      // Een ander nummer, pauze, of de nieuwe versie wilde niet: terug naar wat er klonk, op volle sterkte.
      if (gen == _versieWissel && e is! _WisselGestopt) _versieGekozen = vorige;
      try {
        await proef.stop();
      } catch (_) {}
      await _player.setVolume(_volumeUit);
      _log?.line('VERSIE: wisselen ${e is _WisselGestopt ? 'onderbroken' : 'mislukt: $e'}');
      notifyListeners();
      return false;
    }
  }

  /// [t] opnieuw open met de bron [pad], op [plek]: gelijk volume zoals het liep (zelfde nummer), en springen pas als
  /// het bestand echt loopt — zie [_hervatOpDezelfdePlek] voor waarom.
  Future<void> _openOpZelfdePlek(Track t, String pad,
      {required Duration plek, required bool spelen, Bijstelling? luidheid}) async {
    try {
      final bron = _bron(pad);
      final lopend =
          luidheid ?? luidheidToegepast ?? Bijstelling(_luidheidGezet.isNaN ? 0 : _luidheidGezet, Bijstelbron.nummer);
      _onthoudLuidheid(bron, lopend, t.title);
      await _player.open(Media(bron), play: spelen);
      notifyListeners();
      if (plek <= Duration.zero) return;
      for (var i = 0; i < 50 && duration <= Duration.zero; i++) {
        await Future.delayed(const Duration(milliseconds: 100));
        if (current?.path != t.path) return;
      }
      for (var poging = 0; poging < 30; poging++) {
        if (current?.path != t.path) return;
        await _player.seek(plek);
        await Future.delayed(const Duration(milliseconds: 150));
        if ((position - plek).abs() < const Duration(seconds: 3)) break;
      }
      position = plek;
      notifyListeners();
    } catch (e) {
      _log?.line('A/B OPENEN MISLUKT: $e');
    }
  }

  /// Play a remote URL (e.g. a resolved TorBox stream) as a one-item queue.
  ///
  /// [album]: waar het nummer op staat, als dat bekend is (▶ weet het) — dan zoekt Nu speelt al tijdens het
  /// streamen de achterkant en de cd van dat album, en niet van een plaat zonder naam.
  Future<void> playUrl(String url, {required String title, required String artist, String album = ''}) async {
    keuzes++;
    _verlaatRadio();
    _resumable = false;
    currentCover = null;
    _original = [Track(path: url, title: title, artist: artist, album: album)];
    bijZelfGekozen?.call(_original, 0);
    _order = List.of(_original);
    _index = 0;
    await _openCurrent();
  }

  /// Start a Radio / Smart-Shuffle queue of mixed local + online items.
  ///
  /// Een lopende radio wordt eerst netjes verlaten. Anders schuift de tweede radio over de eerste
  /// heen zonder dat er iemand van weet, en blijft alles wat die eerste opgehaald had zwerven.
  @override
  Future<void> playRadio(List<RadioItem> items, {int start = 0}) async {
    keuzes++;
    _verlaatRadio();
    radioMode = true;
    _resumable = false;
    _radioSession++; // invalidate any in-flight extend from a previous radio
    _extending = false;
    currentCover = null;
    _radio = items;
    _radioIndex = items.isEmpty ? -1 : start.clamp(0, items.length - 1);
    _wilVerder = false;
    await _openRadioCurrent();
  }

  /// Naar een ander nummer in de LOPENDE radio, zonder de radio te verlaten.
  ///
  /// Zonder dit deed een tik op een radioregel `playQueue` — en die verlaat de radio. Je klikte op
  /// het derde nummer van je radio en had er geen radio meer, alleen dat ene nummer.
  Future<void> springInRadio(int plek) async {
    if (!radioMode || plek < 0 || plek >= _radio.length) return;
    _radioIndex = plek;
    _wilVerder = false;
    await _openRadioCurrent();
  }

  /// De radio verlaten. De enige weg naar `radioMode = false`.
  ///
  /// Het sessienummer gaat omhoog zodat een aanvulling die nog onderweg is niet alsnog in een lijst
  /// valt die niemand meer speelt. Wat er gespeeld is blijft staan: [bijRadioEinde] moet erover
  /// kunnen vertellen, en dat kan niet als het hier al weggegooid is.
  /// De radio speelt voortaan op een speaker (`speaker_radio.dart`): hier stilvallen en de radio loslaten.
  @override
  Future<void> verlaatRadio() async {
    if (!radioMode) return;
    // Het nummer dat hier klonk blijft staan, als rij van één (12-12-2026, reeks W). Zonder dit stond hier daarna de rij
    // van vóór de radio: de spelerbalk toonde een oud nummer, en een melding ging over dat oude nummer.
    final klonk = current;
    _verlaatRadio();
    if (klonk != null) {
      _original = [klonk];
      _order = [klonk];
      _index = 0;
    }
    if (playing) await _player.pause();
    notifyListeners();
    // Ook als hij al stilstond: dan komt er geen pauzesignaal van mpv, en zonder melding bleef de zone op "speelt".
    unawaited(_saveProgress(force: true));
  }

  void _verlaatRadio() {
    if (!radioMode) return;
    _pauzeGen++;
    radioMode = false;
    radioStatus = '';
    _radioSession++;
    _extending = false;
    unawaited(_lijsten.wis());
    bijRadioEinde?.call(List.of(_radio));
  }

  /// Resolve an item's URL, sharing a single in-flight call between the foreground
  /// open and the background prefetch so they never race a second resolver.
  Future<String?> _resolveItem(RadioItem it) {
    if (it.url != null) return Future.value(it.url);
    if (it.failed) return Future.value(null);
    return it.pending ??= () async {
      final url = await resolver?.call(it.artist, it.title);
      if (url != null) {
        it.url = url;
      } else {
        it.failed = true;
      }
      it.pending = null;
      return it.url;
    }();
  }

  /// Open het radionummer dat aan de beurt is; met [spelen] onwaar gepauzeerd ([vergeetPaden] op pauze).
  Future<void> _openRadioCurrent({bool spelen = true}) async {
    final gen = ++_radioGen; // any earlier in-flight open is now stale
    _radioStil = false;
    while (_radioIndex >= 0 && _radioIndex < _radio.length) {
      final it = _radio[_radioIndex];
      if (it.url == null && !it.failed && !it.isLocal) {
        radioStatus = 'Bron zoeken: ${it.artist} — ${it.title}…';
        notifyListeners();
        await _resolveItem(it);
        if (gen != _radioGen) return; // superseded by a newer next()/prev()
      }
      final path = it.isLocal ? it.local!.path : it.url;
      if (path != null) {
        radioStatus = '';
        _radioDroog = false;
        currentCover = it.isLocal ? coverResolver?.call(it.local!) : null;
        notifyListeners();
        _nieuwVoorDeTelling(it.local);
        final bron = _bron(path);
        // Radio is per nummer: geen plaat op volgorde.
        _zetLuidheid(it.local ?? Track(path: path, title: it.title, artist: it.artist, album: ''),
            adres: bron, rij: const [], plek: 0, opVolgorde: false);
        final pauze = _pauzeGen;
        await _player.open(Media(bron), play: spelen);
        // Gepauzeerd of de radio verlaten terwijl dit opende (Saber, 22-11-2026: Mac → tv, "spelen ze beide"): niet
        // alsnog laten klinken.
        if (pauze != _pauzeGen || !radioMode) {
          if (gen == _radioGen) await _player.pause();
          return;
        }
        if (gen != _radioGen) return; // superseded while opening
        _prefetchNext();
        _maybeExtend();
        return;
      }
      if (_radioIndex >= _radio.length - 1) break; // don't overrun the end
      _radioIndex++; // couldn't source this one — skip forward
    }
    _radioIndex = _radio.isEmpty ? -1 : _radioIndex.clamp(0, _radio.length - 1);
    radioStatus = 'Radio klaar';
    _radioDroog = spelen;
    _radioStil = !spelen;
    notifyListeners();
    _maybeExtend();
  }

  /// De radio staat droog: hij is door zijn rij heen en wacht op wat er nog komt.
  ///
  /// Zonder dit was "de rij is op" niet te onderscheiden van "er speelt gewoon niets", en dan zou een
  /// nummer dat vijf seconden later alsnog binnenkomt stil achteraan blijven liggen.
  bool _radioDroog = false;

  /// De radio staat op pauze, en het nummer waarop hij stond ging weg zonder dat er een volgende was ([vergeetPaden]):
  /// "afspelen" opent wat er intussen landde ([_heropenBijAfspelen]).
  bool _radioStil = false;

  /// Nummers achter de radiorij plakken zonder hem te onderbreken.
  ///
  /// **Waarom een radio dit nodig heeft.** De rij van een radio is niet vooraf bekend: hij groeit
  /// terwijl je luistert, telkens als er weer een bestand geland is. Er was hier maar één weg naar
  /// binnen — [radioExtend], en die vuurt pas als je bijna aan het eind bent. Voor een radio die
  /// vooruit meeloopt is dat te laat en te weinig.
  ///
  /// Stond de radio dróóg, dan begint hij hier meteen weer. Dat is het geval waarin je nog niets van
  /// de eerste nummers had: dan is de rij bij de start leeg, en zonder deze regel blijft hij dat.
  @override
  void voegToeAanRadio(List<RadioItem> meer) {
    if (!radioMode || meer.isEmpty) return;
    final was = _radio.length;
    _radio.addAll(meer);
    if (_radioDroog || _wilVerder) {
      // Eén sprong: de vlag gaat hier uit, anders brak elke volgende landing het spelende nummer af.
      _radioDroog = false;
      _wilVerder = false;
      _radioIndex = was;
      unawaited(_openRadioCurrent());
      return; // die roept zelf notifyListeners aan
    }
    notifyListeners();
  }

  /// Eén nummer uit de LOPENDE radiorij halen. True als er werkelijk iets weg is.
  ///
  /// **Waarom dit er is.** Een duim omlaag wist het bestand meteen — zo is het gevraagd. Bleef het
  /// nummer daarna in de rij staan, dan kwam de radio er even later alsnog bij, vond niets, en stond
  /// je met een stilte waar je nooit om gevraagd hebt. Weg is weg, ook hier.
  ///
  /// **Eerst doorspoelen, dan pas terugmelden.** Speelt het nummer dat weg moet op ditzelfde moment,
  /// dan gaat de radio eerst een nummer verder. libmpv houdt een bestand open zolang het klinkt, en
  /// op Windows laat een geopend bestand zich niet wissen — zonder deze volgorde zou de duim omlaag
  /// er precies bij het nummer dat je hoorde niets doen. Is er niets om naar door te gaan, dan valt
  /// de radio stil tot er weer iets landt; [voegToeAanRadio] pakt hem daar weer op.
  @override
  Future<bool> haalUitRadio(String pad) async {
    if (!radioMode) return false;
    bool ditIsHem(RadioItem it) => it.isLocal && it.local!.path == pad;
    if (!_radio.any(ditIsHem)) return false;

    if (_radioIndex >= 0 && _radioIndex < _radio.length && ditIsHem(_radio[_radioIndex])) {
      if (_radioIndex < _radio.length - 1) {
        await next();
      } else {
        if (playing) await _player.pause();
        _radioDroog = true;
      }
      // Een tel om libmpv het bestand te laten loslaten. Zonder dat is het wissen een race die je
      // een op de vijf keer verliest, en dan blijft er een nummer op je schijf staan dat je hebt
      // weggegooid.
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }

    // Het nummer waar de radio NU op staat, als voorwerp: na het weghalen schuiven de indexen op, en
    // een index die je vasthoudt wijst dan naar de buurman.
    final hier = _radioIndex >= 0 && _radioIndex < _radio.length ? _radio[_radioIndex] : null;
    _radio.removeWhere(ditIsHem);
    final terug = hier == null ? -1 : _radio.indexOf(hier);
    _radioIndex = terug >= 0 ? terug : _radio.length - 1;
    notifyListeners();
    return true;
  }

  /// Warm the next couple of online items so skipping ahead is snappy (shares the call).
  void _prefetchNext() {
    for (var i = 1; i <= 2; i++) {
      final ni = _radioIndex + i;
      if (ni >= _radio.length) break;
      final it = _radio[ni];
      if (!it.isLocal && it.url == null && !it.failed) _resolveItem(it);
    }
  }

  /// Keep the radio endless: near the tail, fetch and append more recommendations.
  void _maybeExtend() {
    if (radioExtend == null || _extending || _radioIndex < _radio.length - 3) return;
    _extending = true;
    final session = _radioSession; // tie this extend to the current radio
    radioExtend!().then((more) {
      if (session != _radioSession) return; // a newer radio started; drop this batch
      if (radioMode && more.isNotEmpty) _radio.addAll(more);
      _extending = false;
      notifyListeners();
    }).catchError((_) {
      if (session == _radioSession) _extending = false;
    });
  }

  /// [behoudGespeeld] laat staan wat al geklonken heeft.
  ///
  /// **Dit is de reparatie van "hij speelt telkens hetzelfde".** Zonder dit bouwde één tik op het
  /// shuffle-icoontje een compleet nieuwe volgorde van ALLES met [_index] terug op nul — alles wat
  /// je net gehoord had stond weer voor je, en bij vijfduizend nummers is dat het verschil tussen
  /// een doorloop en een vijver waarin je rondjes zwemt. Android Auto loopt langs diezelfde knop
  /// (`now_playing.dart`), dus in de auto was het één druk.
  ///
  /// Een NIEUWE wachtrij heeft geen verleden; daar blijft dit uit.
  void _rebuildOrder({Track? start, bool behoudGespeeld = false}) {
    final prefix = (behoudGespeeld && _index > 0)
        ? reedsGespeeldIn(_order, _index, _geopendDezeSessie.contains)
        : const <Track>[];
    final uit = ordenVoor(_original, start ?? current,
        shuffle: shuffle, reedsGespeeld: prefix, gewicht: _gewichtVanNummer, laag: schudLaag);
    _order = uit.order;
    _index = uit.index;
  }

  /// Hoe zwaar een nummer weegt in de trekking, of null als er niets te wegen valt.
  ///
  /// Null wordt doorgegeven als "gelijk gewicht", en dat is wat een verse installatie, een toestel
  /// zonder gedeelde staat en elke toets krijgt: dan is het gewoon de shuffle die er altijd was.
  /// De weging van een shuffle hier, voor wie elders schudt met dezelfde regels (een speaker in een zone, `schudIdsGewogen`).
  double Function(Track)? get schudGewicht => _gewichtVanNummer;

  double Function(Track)? get _gewichtVanNummer {
    final lees = speelstandVan;
    final duim = oordeelWeging;
    final recent = geopendOp;
    final overslaan = overslaanVan;
    if (lees == null && duim == null && recent == null && overslaan == null) return null;
    final nu = DateTime.now().millisecondsSinceEpoch;
    return (t) {
      var basis = lees == null ? 1.0 : gewichtVan(lees(t), nuMs: nu);
      if (duim != null) basis *= duim(t);
      // Opende het de laatste drie dagen op een van je toestellen — gehoord of overgeslagen — dan achteraan.
      if (recent != null) basis *= recentFactor(recent(t), nuMs: nu);
      // Overgeslagen: een tijd verder weg, en dat ebt weg (Saber, 11-12-2026).
      if (overslaan != null) basis *= overslaan(t);
      // **Wat deze sessie al geopend werd, weegt lichter — ook als het niet als beluisterd telde.**
      // "Precies één keer" geldt per trekking. Druk je halverwege nog eens op shuffle, dan is dat
      // een nieuwe trekking, en een nummer dat je na twintig seconden wegklikte draagt geen straf
      // omdat het de helft niet haalde. Zonder deze regel hoor je bij twee keer drukken dezelfde
      // handvol nummers. In het geheugen, dus bij een herstart is het weer schoon.
      return _geopendDezeSessie.contains(t.path) ? basis * .3 : basis;
    };
  }

  /// Ask again what the playing track's cover is.
  ///
  /// [currentCover] is otherwise a snapshot taken when a track opens, so correcting a sleeve while
  /// it plays left this holding the old bytes — and they are what the mini bar, the backdrop and
  /// the tap-to-zoom all read. The album page showed the new sleeve, the zoom showed the old one,
  /// on the same screen.
  ///
  /// Dezelfde plaat, opnieuw opgezocht: een leeg antwoord telt niet mee. Zie [hoesOpScherm].
  void refreshCover() => _zetHoes(zelfdeNummer: true);

  void _zetHoes({required bool zelfdeNummer}) {
    final t = current;
    if (t == null || coverResolver == null) return;
    final nieuw = hoesOpScherm(currentCover, coverResolver!(t), zelfdeNummer: zelfdeNummer);
    if (identical(nieuw, currentCover)) return;
    currentCover = nieuw;
    notifyListeners();
  }

  /// Ask again what the queued tracks are CALLED.
  ///
  /// The same bug as [refreshCover], one layer up and never fixed. The queue holds `Track` values
  /// taken when it was built; `Track` is immutable and a correction builds new ones, so the player
  /// keeps pointing at the old objects for as long as the queue lives. Correct an artist while it
  /// plays and every list in the app updates except the three places you are actually looking at —
  /// the player bar, the now-playing screen and the lockscreen — where the old name simply stays.
  ///
  /// Remapping both lists element-wise keeps the shuffle permutation and [_index] exactly as they
  /// were: the two hold the same instances in different orders, so replacing values in place moves
  /// nothing. Nothing reopens, so the music does not skip.
  void refreshTracks() {
    // Radio items carry their own artist/title from the recommender, not from the library, and the
    // local ones are held in a final field. Nothing here to refresh, and nothing stale either.
    if (radioMode || _original.isEmpty) return;
    final resolve = trackResolver;
    if (resolve == null) return;

    // The guard that makes this affordable. The library notifies once per cached cover during
    // startup enrichment — hundreds of times — and a shuffled queue can be the entire library, so
    // walking it on every notification would be millions of lookups for nothing. An integer says
    // "no track's text has changed since you last asked" in one comparison.
    final rev = metaRevOf?.call() ?? 0;
    if (rev == _seenMetaRev) return;
    _seenMetaRev = rev;
    remapCount++;

    final next = remapQueue(_original, _order, resolve);
    if (next == null) return;
    _original = next.original;
    _order = next.order;
    notifyListeners();
  }

  /// Deze bestanden bestaan straks niet meer: uit de wachtrij, en speelt er één van, dan door naar
  /// het volgende nummer.
  ///
  /// **Waarom dit er moest komen.** Saber op 20-09-2026: *"ik wil als ik een liedje verwijder, het
  /// naar volgende liedje gaat, nu loopt het liedje verder, maar dat kan toch niet? verwijderen is
  /// verwijderen"*. Het wissen zit in de bibliotheek en die kent de speler niet, dus bleef mpv het
  /// bestand gewoon uitspelen. Op Windows is dat erger dan vreemd: een bestand dat mpv open heeft
  /// staan láát zich niet wissen — `removeTracks` vangt die fout op en laat het nummer staan, dus
  /// bleef het óók nog op schijf.
  ///
  /// **Eerst doorschakelen, dan pas wissen.** Daarom roept [LibraryStore.removeTracks] dit aan
  /// vóórdat er iets van schijf gaat: pas als de speler het bestand heeft losgelaten, kan het weg.
  ///
  /// **Op pauze blijft pauze** (27-12-2026): sinds elk toestel het hoort als je ergens iets wist, mag een gsm die stil
  /// in je zak zit niet ineens beginnen te spelen. Het volgende staat dan klaar.
  ///
  /// **Heeft een speaker de muziek**, dan gaat die zelf door (de pc zegt het hem, `CastManager.vergeet`); hier alleen
  /// de lijst, op dezelfde plek als de zijne.
  ///
  /// [door] onwaar: dit toestel volgt een groep. Het spelende nummer blijft staan tot de leider zegt waar het heen
  /// gaat.
  Future<void> vergeetPaden(Iterable<String> paden, {bool door = true}) async {
    final weg = {for (final p in paden) sleutelVoor(p)};
    if (current case final t? when !door) weg.remove(sleutelVoor(t.path));
    if (weg.isEmpty) return;
    final speelde = playing;
    bool isWeg(String? pad) => pad != null && pad.isNotEmpty && weg.contains(sleutelVoor(pad));

    if (_bijSpeaker == null && isWeg(current?.path)) {
      final plek = radioMode
          ? plekNaWeghalen(_radio.length, _radioIndex, (i) => !isWeg(_radio[i].local?.path))
          : plekNaWeghalen(_order.length, _index, (i) => !isWeg(_order[i].path),
              rondAf: repeat == RepeatMode.all);
      if (plek != null && radioMode) {
        _wilVerder = false;
        _radioIndex = plek;
        await _openRadioCurrent(spelen: speelde);
      } else if (plek != null) {
        _index = plek;
        await _openCurrent(spelen: speelde);
      } else {
        // Niets meer om naar door te gaan: stoppen, en het bestand loslaten. In een radio niet op -1:
        // dan vond de droogtak hieronder het spelende nummer niet terug, zette `clamp` de index op 0
        // en lag de radio dood (beoordeling van 08-10-2026).
        await _player.stop();
        if (radioMode) {
          _radioDroog = speelde;
        } else {
          _index = -1;
        }
      }
    }

    // En uit de lijsten, zodat er straks niet alsnog naar een verdwenen bestand gesprongen wordt.
    final uit = rijZonderPaden(_original, _order, _index, (pad) => isWeg(pad));
    _original = uit.original;
    _order = uit.order;
    _index = uit.index;

    if (_radio.isNotEmpty) {
      final huidig = (_radioIndex >= 0 && _radioIndex < _radio.length) ? _radio[_radioIndex] : null;
      _radio = [for (final it in _radio) if (!isWeg(it.local?.path)) it];
      final nieuw = huidig == null ? -1 : _radio.indexWhere((it) => identical(it, huidig));
      if (radioMode && nieuw < 0 && huidig != null && _bijSpeaker == null) {
        // Het nummer dat speelde is weg en er kwam niets na: droog, op het laatste nummer dat over is. Stond hij op
        // pauze, dan begint wat er landt niet vanzelf, maar pas als je op afspelen drukt.
        _radioIndex = radioIndexNaWeghalen(lengteNa: _radio.length);
        _radioDroog = speelde;
        _radioStil = !speelde;
      } else {
        _radioIndex = _radio.isEmpty ? -1 : (nieuw >= 0 ? nieuw : _radioIndex.clamp(0, _radio.length - 1));
      }
    }
    notifyListeners();
  }

  /// Hoe vaak er een nummer geopend werd ([_openCurrent]); zie [neemOver] en [_openGepauzeerd].
  int _openTeller = 0;

  /// Open het nummer dat aan de beurt is; met [spelen] onwaar gepauzeerd ([neemOver] bij klaarzetten).
  Future<void> _openCurrent({bool spelen = true, Duration vanaf = Duration.zero}) async {
    _openTeller++;
    final t = current;
    if (t == null) return;
    // Op mobiele data alleen wat op dit toestel staat ([alleenHier]): een stroom van de pc slaat hij over, door naar het
    // eerstvolgende nummer dat hier staat. Staat er niets meer, dan stil, met de reden erbij.
    if (alleenHier?.call() == true && stroomtVanDePc(mediaResolver(_speelPad(t.path)))) {
      final i = _eerstHierVanaf(_index + 1);
      if (i == null) {
        _log?.line('ALLEEN HIER — op mobiele data, en verder in de rij staat niets op dit toestel — ${t.title}');
        await _player.stop();
        _meldStilstand(kAlleenHierZin);
        notifyListeners();
        return;
      }
      _log?.line('ALLEEN HIER — op mobiele data: ${t.title} staat niet op dit toestel, door naar ${_order[i].title}');
      _index = i;
      return _openCurrent(spelen: spelen);
    }
    // Een ander nummer dan wat je tussendoor beluisterde: dat stopt ([tussendoor]); jij koos iets anders.
    if (_tussendoor != null) {
      _tussendoor = null;
      unawaited(_proef?.stop());
    }
    // Een nieuw nummer: geen A/B meer ([vergelijk]), en niets losgelaten ([laatBestandLos]).
    _vergelijk = null;
    _abA = null;
    _losgelaten = false;
    // En de versie die je tijdens het vorige nummer koos ([wisselVersie]) geldt alleen voor dat nummer.
    if (_versieGekozen?.anker != t.path) _versieGekozen = null;
    _versieWissel++;
    // Een nieuw nummer verdient zijn eigen geduld: de klacht van het vorige zegt niets over dit.
    _wacht.reset();
    _meldStilstand(null);
    _hervatpogingen = 0;
    // Een nummer dat je opnieuw aanzet verdient opnieuw een tweede kans. Alleen hier, want dit is
    // de weg voor een NIEUW nummer — de tweede poging zelf loopt langs [_hervatOpDezelfdePlek].
    _tweedePogingVoor = null;
    // En het wachten op de pc hoort bij het vorige nummer.
    _stopPcWacht();
    _vooruitLaatst = null;
    if (coverResolver != null) currentCover = coverResolver!(t);
    _nieuwVoorDeTelling(t);
    final bron = _bron(t.path);
    _zetLuidheid(t, adres: bron, rij: _order, plek: _index, opVolgorde: !shuffle);
    // Een gewone wissel in een groep: gepauzeerd openen en pas na [wisselWacht] spelen — of eerder, als het anker van de
    // leider er is (samen.dart start dan zelf op de juiste plek).
    final wacht = _natuurlijkeWissel ? (wisselWacht?.call() ?? Duration.zero) : Duration.zero;
    _natuurlijkeWissel = false;
    final gen = ++_wisselGen;
    // [vanaf]: een overname ([neemOver]) opent het bestand op de plek (mpv `start`, bij het uitladen weer `none`), zodat
    // je niet eerst het begin hoort. Niet in een groeistroom (springen in een FLAC die nog binnenkomt, zie
    // [Groeistroom.isAdres]), en niet voorbij het einde: dan zou hij meteen doorschuiven.
    final lengte = t.duration;
    final start = vanaf > Duration.zero && !Groeistroom.isAdres(bron) && (lengte == null || vanaf < lengte - const Duration(seconds: 1))
        ? vanaf
        : null;
    await _player.open(Media(bron, start: start), play: spelen && wacht <= Duration.zero);
    if (spelen && wacht > Duration.zero) {
      _log?.line('WISSEL IN DE GROEP — ${t.title}: ${wacht.inMilliseconds} ms wachten op de leider');
      Timer(wacht, () {
        if (gen == _wisselGen && !playing && _heropenBijAfspelen()) return;
        if (gen == _wisselGen && current?.path == t.path && !playing) unawaited(_player.play());
      });
    }
    _saveProgress(force: true); // track changed → persist the new spot
    _zetVolgendeKlaar();
    notifyListeners();
  }

  /// Het volgende nummer in de rij vast laten klaarzetten. Zie [onKlaarzetten].
  ///
  /// Alleen als er echt iets klaar te zetten valt: zonder plafond op de lijn serveert de pc gewoon
  /// het origineel, en dan is een `HEAD` vooruit verkeer voor niets. Buiten de wachtrij (radio) ook
  /// niet — daar staat het volgende nummer nog niet vast.
  void _zetVolgendeKlaar() {
    if (onKlaarzetten == null || radioMode) return;
    final volgende = _index + 1;
    if (volgende < 0 || volgende >= _order.length) return;
    final url = mediaResolver(_speelPad(_order[volgende].path));
    if (grensUitUrl(url) == null && eqUitUrl(url) == null) return;
    onKlaarzetten!(url);
  }

  /// De schakelaar van DIT toestel, met opzet niet omgeleid naar de speaker.
  ///
  /// Zijn andere aanroepers gaan namelijk over de audio hier: een telefoongesprek dat erdoorheen
  /// komt, een koptelefoon die eruit wordt getrokken, een zender die stopt met casten naar deze tv.
  /// Zou dit meelopen met de speaker, dan pauzeerde een melding op de Shield de muziek in een andere
  /// kamer. Wat de gebruiker zelf indrukt gaat via [speelAf] en [pauzeer].
  @override
  void playPause() {
    // Een pauze na "volgende" op het laatste radionummer: dan hoort wat er landt niet midden in die
    // pauze te beginnen.
    if (playing) _wilVerder = false;
    // Tussendoor ([tussendoor]): de knop van het toestel (oortjes, een telefoontje) bedient wat je nu hoort.
    if (_proefSpeeltMee) {
      unawaited(_proef!.playOrPause());
      return;
    }
    if (!playing && _hervatDeLijst()) return;
    _hervatter.laatMaar();
    if (!playing && _heropenBijAfspelen()) return;
    _player.playOrPause();
  }

  /// Hoort wat je bedient bij [tussendoor]? Dan bedienen afspelen en pauzeren de tweede speler, niet de wachtrij.
  bool get _proefSpeeltMee => _tussendoor != null && _proef != null;

  /// Wat er klinkt, en waar het staat -- niet wat libmpv doet.
  ///
  /// Tijdens het casten staat libmpv hier stil, en dat is precies wat er aan het systeem gemeld
  /// werd. Android geloofde dus dat de app gepauzeerd was terwijl de Sonos speelde: de melding
  /// toonde een play-knop bij een lopend nummer, de positie bevroor, en de play/pauzetoets van de
  /// afstandsbediening loste daardoor altijd op naar "afspelen" -- wat al speelde. Eén druk deed
  /// dus niets, en pauzeren op afstand bestond niet.
  @override
  bool get speeltErgens => _bijSpeaker?.isPlaying ?? playing;
  @override
  Duration get positieErgens => _bijSpeaker?.position ?? position;
  @override
  Duration get duurErgens => _bijSpeaker?.duration ?? duration;

  /// "Speel af" en "pauzeer" als OPDRACHT, op de plek waar de muziek is.
  ///
  /// Het vergrendelscherm, de mediatoetsen en Android Auto sturen play óf pause -- geen schakelaar.
  /// Een schakelaar heeft een stand nodig, en tijdens het casten staat de stand hier op stil terwijl
  /// er in de kamer muziek speelt. Zo werd "afspelen" op de afstandsbediening een pauze op de Sonos.
  @override
  void speelAf() {
    if (_proefSpeeltMee) {
      if (!_proef!.state.playing) unawaited(_proef!.play());
      notifyListeners();
      return;
    }
    final s = _bijSpeaker;
    if (s != null) {
      if (!s.isPlaying) unawaited(s.playPause());
      return;
    }
    if (!playing && _hervatDeLijst()) return;
    // Het klaarstaande nummer klonk intussen elders (of werd er overgeslagen): dan het volgende ([klaarstaandWeg]).
    if (!playing && _klaarstaandElders()) {
      unawaited(_openCurrent());
      return;
    }
    // Een ander toestel nam deze muziek over en speelde dit nummer verder ([markeerOvergenomen]): dan het volgende.
    if (!playing && _overgenomenWeg()) {
      unawaited(_openCurrent());
      return;
    }
    if (!playing && _heropenBijAfspelen()) return;
    // [play], geen omschakelaar: zie [pauzeer].
    if (!playing) unawaited(_player.play());
  }

  @override
  void pauzeer() {
    // Wie zelf op pauze drukt terwijl we op de pc wachten, wil niet dat het nummer daarna alsnog
    // begint zodra de verbinding terug is. En niet zodra er een radionummer landt.
    _stopPcWacht();
    _hervatter.laatMaar();
    _wilVerder = false;
    // En niet als er net een radionummer opent: dan is [playing] nog onwaar en deed de pauze niets ([_pauzeGen]).
    _pauzeGen++;
    if (_proefSpeeltMee) {
      if (_proef!.state.playing) unawaited(_proef!.pause());
      notifyListeners();
      return;
    }
    final s = _bijSpeaker;
    if (s != null) {
      if (s.isPlaying) unawaited(s.playPause());
      return;
    }
    // [pause], geen omschakelaar ([Player.playOrPause]): [playing] komt pas later van libmpv. Twee pauzes in dezelfde
    // beurt schakelden dus twee keer om, en dan speelde het gewoon door (12-12-2026: na een overdracht kreeg de tv de
    // stand én "verplaatst" in één pakje; tv en pc namen het acht minuten lang om de tien seconden van elkaar over).
    if (playing) unawaited(_player.pause());
  }

  @override
  Future<void> next() async {
    final s = _bijSpeaker;
    if (s != null) return s.next();
    if (_hervatDeLijst(volgende: true)) return;
    if (radioMode) {
      if (_radioIndex < _radio.length - 1) {
        _wilVerder = false;
        _radioIndex++;
        await _openRadioCurrent();
      } else {
        // Het laatste nummer: niet stil niets doen. Het eerstvolgende nummer dat landt, speelt meteen.
        _wilVerder = true;
        notifyListeners();
      }
      return;
    }
    if (_index < _order.length - 1) {
      _index++;
      await _openCurrent();
    } else if (repeat == RepeatMode.all && _order.isNotEmpty) {
      // **Ronde twee is een nieuwe trekking, niet dezelfde volgorde nog eens.** Bij vijfduizend
      // nummers duurt een doorloop dagen, en wie hem uitzit hoort daarna liever niet exact dezelfde
      // reeks. Alleen bij shuffle: staat die uit, dan is de volgorde van de plaat de bedoeling.
      // Zonder anker: elk nummer mag ronde twee openen. `_rebuildOrder` zou hier `current` als
      // anker nemen — het laatste nummer van ronde één — en dat vooraan vastzetten.
      if (shuffle) {
        _order = ordenVoor(_original, null, shuffle: true, gewicht: _gewichtVanNummer, laag: schudLaag).order;
      }
      _index = 0;
      await _openCurrent();
    }
    _natuurlijkeWissel = false;
  }

  @override
  Future<void> prev() async {
    // Vóór de drie-secondenregel: die leest `position` van libmpv, en die staat tijdens het casten
    // stil op nul. De speaker krijgt gewoon te horen dat hij een nummer terug moet.
    final s = _bijSpeaker;
    if (s != null) return s.previous();
    if (position > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
      return;
    }
    if (radioMode) {
      // Step back to the previous item that's playable or still resolvable
      // (skip ones already known to have failed to source).
      // Elk mislukt nummer overslaan, ook een eigen bestand dat bij het openen stuk bleek: anders
      // sprong "vorige" erop terug, gaf weer een fout, en sprong weer vooruit.
      var i = _radioIndex - 1;
      while (i >= 0 && _radio[i].failed) {
        i--;
      }
      if (i >= 0) {
        _wilVerder = false;
        _radioIndex = i;
        await _openRadioCurrent();
      }
      return;
    }
    if (_index > 0) {
      _index--;
      await _openCurrent();
    }
  }

  @override
  void seek(Duration d) {
    final s = _bijSpeaker;
    if (s != null) return unawaited(s.seekTo(d));
    _player.seek(d);
  }

  /// Het volume dat de gebruiker heeft ingesteld, los van wat er nu klinkt.
  ///
  /// Twee getallen omdat er twee dingen zijn: wat jij gekozen hebt, en wat er op dit moment uit de
  /// speakers komt. Zonder dat onderscheid komt een navigatiestem die halverwege afgebroken wordt
  /// nooit meer terug op je eigen stand — of erger, hij bewaart de gedempte stand als de jouwe.
  double _volume = 100;
  bool _gedempt = false;

  /// Speaker & Room DSP (Saber, 07-12-2026): de volumestand van de uitgang die nu speelt (ingehangen in main.dart).
  /// Vast: mpv op 100, je regelt het volume op de speaker. Bit-perfect: ook geen demping en geen gelijk volume, en de
  /// uitgang exclusief ([kiesUitgang]).
  VolumeStand Function()? volumeStand;
  VolumeStand get _stand => volumeStand?.call() ?? VolumeStand.normaal;

  /// Wat mpv als volume krijgt.
  double get _volumeUit => volumeVoorStand(_stand, volume: _volume, gedempt: _gedempt);

  /// Het ingestelde volume van de app, 0–100 (Saber, 21-10-2026: het volume van een zone is dat van de
  /// app, niet dat van het toestel).
  @override
  double get volume => _volume;

  /// Gezet bij elke wijziging, om te bewaren. Zie main.dart.
  void Function(double v)? bijVolume;

  @override
  void setVolume(double v) {
    v = v.clamp(0, 100).toDouble();
    if (v == _volume) return;
    _volume = v;
    if (!_gedempt && _stand == VolumeStand.normaal) _player.setVolume(v);
    bijVolume?.call(v);
    notifyListeners();
    // Melden (en bewaren) pas als het schuiven even stilstaat: elke stap meldde de hele stand aan de pc, en die gaf
    // hem door aan elk toestel — bij een schuif van de Mac twintig keer per seconde, per lid (27-11-2026).
    _volumeMelding?.cancel();
    _volumeMelding = Timer(kVolumeMeldenNa, () => unawaited(_saveProgress(force: true)));
  }

  /// Zo lang na de laatste volumestap meldt de speler zijn stand ([setVolume]).
  static const kVolumeMeldenNa = Duration(milliseconds: 250);
  Timer? _volumeMelding;

  /// Een kwart van de ingestelde stand. Zacht genoeg om overheen te praten, hard genoeg om te horen
  /// dat de muziek niet gestopt is.
  @override
  void zetDemping(bool aan) {
    if (_gedempt == aan) return;
    _gedempt = aan;
    _player.setVolume(_volumeUit);
  }

  /// De speaker dezelfde nieuwe volgorde geven, zonder het lopende nummer opnieuw te beginnen.
  ///
  /// Wordt ALTIJD aangeroepen bij het herschikken, ook als er niets gecast wordt. Dat is met opzet: de
  /// vorige versie vroeg eerst aan een vlag in deze klasse of de wachtrij bij een speaker stond, en die
  /// vlag stond uit omdat de speakerkiezer buiten [_handedToSpeaker] om ging. De reparatie kwam daardoor
  /// nooit aan de beurt en niets verried dat -- er is geen foutpad, er gebeurt alleen niets.
  ///
  /// Wie de speakers bedient wéét of er een speaker gekozen is; die kant beslist. Eén waarheid in plaats
  /// van een kopie die kan verlopen, en als bijvangst komt elke druk op shuffle in cast.log terecht.
  Future<void> Function(List<Track> volgorde, int index)? castReorder;

  @override
  void toggleShuffle() {
    shuffle = !shuffle;
    if (_original.isEmpty) {
      notifyListeners();
      return;
    }
    _rebuildOrder(behoudGespeeld: true);
    // Aan gezet: een nieuwe trekking van wat nog komt, met het spelende nummer erbij (dat speelt door, en hoort voortaan
    // bij deze shuffle). Voor het schudlogboek; alleen de hele bibliotheek telt daar.
    if (shuffle && !radioMode) {
      _telGeneratie = ++_schudGeneratie;
      _telInSchud = true;
      _telPlek = _index;
      _telLengte = _order.length;
      bijSchudden?.call(_order, hoe: 'shuffle-knop', vanaf: _index, generatie: _schudGeneratie);
    }
    // Heeft een speaker de wachtrij, dan moet DIE dezelfde volgorde krijgen.
    //
    // Zonder deze regel schudde de app haar eigen lijst en liet die van de speaker staan. De index die
    // de speaker daarna elke twee seconden terugmeldt wees vanaf dat moment in twee verschillende
    // lijsten: het scherm toonde een ander album dan er klonk, zonder dat er iets haperde. Precies wat
    // [_handedToSpeaker] voor de overdracht al voorkomt -- alleen kon shuffle het daarna weer stukmaken.
    //
    // [_rebuildOrder] zet het spelende nummer vooraan, dus de speaker hoeft niets opnieuw te openen.
    unawaited(castReorder?.call(_order, _index) ?? Future<void>.value());
    _rijBewaren.straks();
    notifyListeners();
  }

  @override
  void cycleRepeat() {
    repeat = RepeatMode.values[(repeat.index + 1) % RepeatMode.values.length];
    _rijBewaren.straks();
    notifyListeners();
  }

  /// Shuffle op een stand zetten. Via [toggleShuffle], want daar zit de speaker-afhandeling in.
  @override
  void zetShuffle(bool aan) {
    if (shuffle != aan) toggleShuffle();
  }

  @override
  void zetHerhaal(RepeatMode m) {
    if (repeat == m) return;
    repeat = m;
    _rijBewaren.straks();
    notifyListeners();
  }

  // ── De wachtrij bijwerken ──────────────────────────────────────────────────
  //
  // Tot nu toe kon deze app precies één ding met een wachtrij: hem vervangen. Elke klik in de hele
  // app roept [playQueue] aan.
  //
  // DE VAL, en die is stil. Er zijn TWEE lijsten: [_original] is de verzameling zoals aangeleverd,
  // [_order] is hoe hij echt speelt. [toggleShuffle] bouwt `_order` opnieuw op uit `_original`
  // (zie [_rebuildOrder]). Wat alleen in `_order` wordt gezet, verdwijnt dus zodra iemand shuffle
  // aantikt — zonder foutmelding, zonder crash, gewoon weg. Daarom raakt elke methode hieronder
  // beide lijsten, behalve waar het uitdrukkelijk anders hoort.
  //
  // Radio blijft ongemoeid: dat is een oneindige stroom die zichzelf aanvult ([_maybeExtend]), geen
  // lijst die je samenstelt. Iets invoegen tussen items die nog gegenereerd moeten worden betekent
  // niets.

  /// Wat er na elke wijziging moet gebeuren — dezelfde drie dingen als bij [toggleShuffle].
  ///
  /// De speaker hoort erbij: heeft een KEF of Sonos de wachtrij, dan moet DIE dezelfde volgorde
  /// krijgen, anders wijst de index die hij elke twee seconden terugmeldt in een andere lijst dan
  /// die op het scherm. [CastManager.requeue] heropent het lopende nummer niet, dus de muziek slaat
  /// nergens over.
  void _naWijziging() {
    _rijBewaren.straks();
    unawaited(castReorder?.call(_order, _index) ?? Future<void>.value());
    notifyListeners();
  }

  /// Zet [nieuw] direct achter het nummer dat nu klinkt.
  @override
  void speelHierna(List<Track> nieuw) => _voegIn(nieuw, hierna: true);

  /// Hang [nieuw] achteraan de wachtrij.
  @override
  void zetAchteraan(List<Track> nieuw) => _voegIn(nieuw, hierna: false);

  void _voegIn(List<Track> nieuw, {required bool hierna}) {
    if (nieuw.isEmpty) return;
    bijZelfGekozen?.call(nieuw, 0);
    if (radioMode) {
      _voegInRadio(nieuw, hierna: hierna);
      return;
    }
    _zelfGekozen.addAll(nieuw.map((t) => t.path));
    // Niets om achter te zetten: dan is dit gewoon "speel dit". Anders zou de eerste klik op
    // "toevoegen aan de wachtrij" bij een stille app niets hoorbaars doen.
    if (_order.isEmpty) {
      _speelRij(nieuw, 0);
      return;
    }
    _pas(voegInWachtrijVerplaatsend(_nu, nieuw, hierna: hierna));
  }

  /// In de lopende radio: achter het spelende nummer, of achteraan — de radio vult daarna gewoon verder aan
  /// (Saber, 21-10-2026: "Hetzelfde menu, ook in de radio"). Wat al komt en hetzelfde bestand is, verhuist.
  /// De radio kent deze regels niet als zijn plekken (`_plekVan` in radio.dart) en laat ze dus staan.
  void _voegInRadio(List<Track> nieuw, {required bool hierna}) {
    final paden = {for (final t in nieuw) t.path};
    for (var i = _radio.length - 1; i > _radioIndex; i--) {
      if (paden.contains(_radio[i].local?.path)) _radio.removeAt(i);
    }
    final items = [for (final t in nieuw) RadioItem(artist: t.artist, title: t.title, local: t)];
    final plek = hierna ? (_radioIndex + 1).clamp(0, _radio.length) : _radio.length;
    _radio.insertAll(plek, items);
    if (_radioDroog || _wilVerder) {
      // Stond de radio droog, dan meteen het eerste van wat erbij kwam — zoals [voegToeAanRadio].
      _radioDroog = false;
      _wilVerder = false;
      _radioIndex = plek;
      unawaited(_openRadioCurrent());
      return;
    }
    notifyListeners();
  }

  /// "Nu spelen, rest laten staan" (Roon "Play Now"): [t] klinkt meteen, en wat er daarna in de wachtrij
  /// stond, blijft erachter staan. Het nummer dat speelde, gaat naar "Eerder gespeeld". In een radio net zo.
  @override
  Future<void> speelNuMetRest(Track t) async {
    bijZelfGekozen?.call([t], 0);
    if (radioMode) {
      final doel = _radioIndex + 1;
      _voegInRadio([t], hierna: true);
      if (_radioIndex != doel) await springInRadio(doel);
      return;
    }
    if (_order.isEmpty || current == null) return _speelRij([t], 0);
    _zelfGekozen.add(t.path);
    _pas(voegInWachtrijVerplaatsend(_nu, [t], hierna: true));
    await _springNaar(_index + 1);
  }

  /// Zoals [speelNuMetRest], voor een nummer dat nog binnenkomt: [adres] is een groeistroom (groeistroom.dart). Landt
  /// het, dan maakt [wordtLokaal] er je eigen nummer van.
  ///
  /// In een radio een stroomregel, zoals de radio ze zelf inzet, en geen "eigen" nummer: dat heeft een bestand.
  Future<void> speelStroomNuMetRest(String adres,
      {required String titel, required String artiest, String album = ''}) async {
    if (!radioMode) return speelNuMetRest(Track(path: adres, title: titel, artist: artiest, album: album));
    bijZelfGekozen?.call([Track(path: adres, title: titel, artist: artiest, album: album)], 0);
    final plek = (_radioIndex + 1).clamp(0, _radio.length);
    _radio.insert(plek, RadioItem(artist: artiest, title: titel)..url = adres);
    await springInRadio(plek);
  }

  /// Samen spelen (`samen.dart`): de leider kreeg een andere wachtrij (iets "hierna", verplaatst, weg).
  /// Neem die over zonder het lopende nummer opnieuw te openen — alleen als op [index] het nummer staat dat
  /// hier nu klinkt. False als dat niet zo is, of in een radio.
  @override
  bool zetRijRondHuidig(List<Track> rij, int index) {
    if (radioMode) return false;
    final w = rijRondHuidig(current, rij, index);
    if (w == null) return false;
    _pas(w);
    _zetVolgendeKlaar();
    return true;
  }

  /// Naar het nummer op [plek] in de wachtrij — ook een dat al klonk — ZONDER opnieuw te schudden.
  ///
  /// **Waarom (Saber, 21-10-2026).** Een tik in de wachtrij liep langs [playQueue], en die bouwt de
  /// speelvolgorde opnieuw: met shuffle aan werd alles opnieuw door elkaar gehaald en was "Eerder gespeeld"
  /// weg. "een liedje van in de wachtrij die al gespeeld heeft weer laten afspelen als ik die selecteer".
  /// Nu blijft de volgorde staan en gaat het daarna verder waar je in de rij zat.
  @override
  Future<void> springNaar(int plek) async {
    if (radioMode) {
      if (plek >= 0 && plek < _radio.length) {
        final r = _radio[plek];
        bijZelfGekozen?.call([r.local ?? Track(path: '', title: r.title, artist: r.artist, album: '')], 0);
      }
      return springInRadio(plek);
    }
    if (plek < 0 || plek >= _order.length) return;
    bijZelfGekozen?.call([_order[plek]], 0);
    return _springNaar(plek);
  }

  Future<void> _springNaar(int plek) async {
    keuzes++;
    if (_bijSpeaker != null && await _handedToSpeaker(List.of(_order), plek, currentCover)) return;
    verderOmdat(kVerderZelfGekozen);
    _zelfGekozen.add(_order[plek].path);
    _index = plek;
    resumedPaused = false;
    await _openCurrent();
    unawaited(_saveQueue());
    notifyListeners();
  }

  /// Haal het nummer op [plek] in de speelvolgorde uit de wachtrij. Raakt geen bestand aan.
  @override
  bool haalUitWachtrij(int plek) {
    if (radioMode) return false;
    final uit = haalUitWachtrijLijst(_nu, plek);
    if (identical(uit.volgorde, _order)) return false; // niets veranderd
    _pas(uit);
    return true;
  }

  /// Versleep het nummer van [van] naar [naar] in de speelvolgorde.
  @override
  bool verplaatsInWachtrij(int van, int naar) {
    if (radioMode) return false;
    final uit = verplaatsInWachtrijLijst(_nu, van, naar, shuffle: shuffle);
    if (identical(uit.volgorde, _order)) return false;
    _pas(uit);
    return true;
  }

  /// Wat in [paden] staat en hier nog moet komen, naar achteren ([naarAchterenLijst]): een ander toestel speelde het net.
  /// Alleen in een gewone shuffle — niet in een radio (die vult zichzelf), niet zonder shuffle (een album speelt in zijn
  /// volgorde). Waar of er iets verschoof.
  bool schuifNaarAchteren(Set<String> paden) {
    if (!shuffle || radioMode || _order.isEmpty) return false;
    final uit = naarAchterenLijst(_nu, paden);
    if (identical(uit.volgorde, _order)) return false;
    _pas(uit);
    return true;
  }

  Wachtrij get _nu => (origineel: _original, volgorde: _order, index: _index);

  void _pas(Wachtrij w) {
    _original = w.origineel;
    _order = w.volgorde;
    _index = w.index;
    _naWijziging();
  }

  // ── Resume (persist the library queue + position) ──────────────────────────

  /// Het wachtrijbestand hoogstens om de [kRijBewaarRust] (19-11-2026). Een wijziging na een gewone tik, een
  /// verplaatsing of een nummer dat elders opende: allemaal `_naWijziging`, en die schreef telkens 2000 paden weg.
  late final Naklok _rijBewaren = Naklok(kRijBewaarRust, _saveQueue);

  /// Bij het afsluiten: een wachtende beurt meteen doen.
  Future<void> bewaarRijNu() => _rijBewaren.wacht ? _rijBewaren.nu() : Future<void>.value();

  Future<void> _saveQueue() async {
    if (!_resumable) return;
    try {
      await Directory(_appDir).create(recursive: true);
      await _queueFile.writeAsString(jsonEncode({
        'order': _order.map((t) => t.path).toList(),
        'shuffle': shuffle,
        'repeat': repeat.index,
      }));
    } catch (_) {}
  }

  /// Meld nu meteen waar de speler staat, buiten de vijf seconden om: na een opdracht van een ander
  /// toestel (zones) moet wie bedient de uitkomst zien, niet pas bij de volgende melding.
  void meldStandNu() => unawaited(_saveProgress(force: true));

  /// De plek nu op schijf (resume_pos.json), en wachten tot het er staat: vlak vóór de app zichzelf herstart
  /// (herstart.dart), zodat [restore] precies hier verder gaat en niet tot vijf seconden eerder.
  Future<void> bewaarPlekNu() => _saveProgress(force: true);

  Future<void> _saveProgress({bool force = false}) async {
    if (_restoring) return;
    if (!_resumable) {
      // Een radio wordt niet bewaard (hij is niet te herstellen; een AI-lijst wel, [_bewaarLijst]), maar wel gemeld: "Hier verder
      // luisteren" neemt ook een radio over (Saber, 17-10-2026) — rond het nummer dat nu speelt. En de rij van
      // de radio, voor wie deze zone op een ander toestel bekijkt (20-11-2026, zie [radioMelding]).
      // Buiten de radio ook, na een radio die elders verder ging of een los adres ([meldingZonderBewaren], 12-12-2026).
      final nu = DateTime.now();
      if (!force && nu.difference(_lastPosSave).inSeconds < 5) return;
      _lastPosSave = nu;
      final t = current;
      if (t != null) {
        final m = meldingZonderBewaren(t,
            radio: radioMode, radioRij: _radio, radioIndex: _radioIndex, rij: _order, index: _index);
        onProgress?.call(t, positieNauwkeurig, playing, m.rij, m.index);
        await _bewaarLijst(t, m);
      }
      return;
    }
    final now = DateTime.now();
    if (!force && now.difference(_lastPosSave).inSeconds < 5) return; // throttle
    _lastPosSave = now;
    final t = current;
    if (t == null) return;
    onProgress?.call(t, positieNauwkeurig, playing, _order, _index);
    unawaited(_lijsten.wis());
    try {
      await Directory(_appDir).create(recursive: true);
      await _posFile.writeAsString(jsonEncode({
        'index': _index,
        'positionMs': position.inMilliseconds,
        'path': t.path,
        if (_overgenomenPad == t.path) 'overgenomen': true,
      }));
    } catch (_) {}
  }

  /// Koos iemand intussen al iets, terwijl de oude wachtrij nog gelezen werd? Een tik op de widget start de app én een
  /// plaat; die moet dan blijven staan (28-12-2026).
  bool get _ietsOpgezet => radioMode || current != null;

  /// On startup, reopen the last library queue at the saved song + position — PAUSED,
  /// so nothing blasts out; the player bar shows it and the user presses play to resume.
  Future<void> restore(Track? Function(String path) resolveTrack) async {
    _restoring = true;
    try {
      if (await _zetLijstKlaar(resolveTrack)) return;
      if (!await _queueFile.exists()) return;
      final q = jsonDecode(await _queueFile.readAsString()) as Map<String, dynamic>;
      final paths = ((q['order'] as List?) ?? const []).cast<String>();
      final tracks = paths.map(resolveTrack).whereType<Track>().toList();
      if (tracks.isEmpty) return;

      var idx = 0, posMs = 0;
      var overgenomen = false;
      if (await _posFile.exists()) {
        final p = jsonDecode(await _posFile.readAsString()) as Map<String, dynamic>;
        final byPath = tracks.indexWhere((t) => t.path == (p['path'] as String? ?? ''));
        idx = byPath >= 0 ? byPath : ((p['index'] as int?) ?? 0);
        posMs = (p['positionMs'] as int?) ?? 0;
        overgenomen = byPath >= 0 && p['overgenomen'] == true;
      }
      if (_ietsOpgezet) return;
      shuffle = q['shuffle'] == true;
      repeat = RepeatMode.values[((q['repeat'] as int?) ?? 0).clamp(0, RepeatMode.values.length - 1)];
      _original = List.of(tracks);
      _order = tracks;
      _index = idx.clamp(0, _order.length - 1);
      _resumable = true;
      _verlaatRadio();
      var t = current;
      if (t == null) return;
      // Na een herstart: klonk het klaarstaande nummer intussen al — hier vóór de herstart, of op een ander toestel —
      // dan staat het volgende klaar ([klaarstaandWeg]). Vóór [_nieuwVoorDeTelling]: die meldt het als geopend.
      // Of een ander toestel nam deze muziek over en speelde dit nummer verder ([markeerOvergenomen]).
      if (shuffle &&
          (overgenomen ||
              klaarstaandWeg(
                  geopendOp: geopendOp?.call(t),
                  hierOp: null,
                  plek: Duration(milliseconds: posMs),
                  nuMs: DateTime.now().millisecondsSinceEpoch))) {
        final uit = klaarstaandNaarAchteren(_nu);
        if (!identical(uit, _nu)) {
          _log?.line(overgenomen
              ? 'OVERGENOMEN NAAR ACHTEREN na een herstart — ${t.title}: speelde verder op een ander toestel'
              : 'KLAARSTAAND NAAR ACHTEREN na een herstart — ${t.title}: opende intussen al');
          _pas(uit);
          posMs = 0;
          t = current!;
        }
      }
      // En wat er nog komt en intussen ergens opende, terwijl deze app dicht was ([haalGeopendIn]).
      if (shuffle) haalGeopendIn(waarom: 'na een herstart');
      currentCover = coverResolver?.call(t);
      if (shuffle) bijHervatten?.call(_order, hoe: 'na een herstart', vanaf: _index, generatie: ++_schudGeneratie);
      _nieuwVoorDeTelling(t);
      await _openGepauzeerd(t, posMs);
    } catch (_) {
    } finally {
      _restoring = false;
    }
  }

  /// [t] openen zonder te spelen, op [posMs]: wat er na een herstart klaarstaat.
  Future<void> _openGepauzeerd(Track t, int posMs) async {
    final bron = _bron(t.path);
    // Iets anders opgezet terwijl dit opende: dan is dat het, en springt het niet naar deze plek. Op het openen en niet op
    // de rij: die wordt bij het starten ook vervangen door de verse catalogus of door [haalGeopendIn].
    final mijn = _openTeller, gen = _radioGen;
    bool nogDit() => _openTeller == mijn && _radioGen == gen;
    _zetLuidheid(t, adres: bron, rij: _order, plek: _index, opVolgorde: !shuffle);
    await _player.open(Media(bron), play: false); // reopen PAUSED
    if (posMs > 0) {
      // The seek only sticks once libmpv has loaded the file (duration known);
      // seeking too early is silently dropped → playback would restart at 0.
      for (var i = 0; i < 40 && duration <= Duration.zero && nogDit(); i++) {
        await Future.delayed(const Duration(milliseconds: 75));
      }
      if (!nogDit()) return;
      await _player.seek(Duration(milliseconds: posMs));
      position = Duration(milliseconds: posMs);
    }
    if (!nogDit()) return;
    resumedPaused = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _volumeMelding?.cancel();
    _rijBewaren.stop();
    _stilstandTikker?.cancel();
    _player.dispose();
    _proef?.dispose();
    super.dispose();
  }
}

/// De paden in de wachtrij die [PlayerStore.restore] zo terugzet, uit de bestanden in [map]. Leeg als er niets ligt.
///
/// Voor een tv die alleen als dienst draait: die laadt dan niet zijn hele bibliotheek om één wachtrij klaar te zetten
/// (`ClientSession.sluimert`).
Future<Set<String>> bewaardeWachtrijPaden([String? map]) async {
  final uit = <String>{};
  Future<Map<String, dynamic>?> lees(String naam) async {
    final f = File('${map ?? appDir}${Platform.pathSeparator}$naam');
    return await f.exists() ? jsonDecode(await f.readAsString()) as Map<String, dynamic> : null;
  }

  try {
    final rij = await lees('resume_queue.json');
    uit.addAll(((rij?['order'] as List?) ?? const []).whereType<String>());
    final plek = await lees('resume_pos.json');
    if (plek?['path'] case final String p when p.isNotEmpty) uit.add(p);
    // En het nummer van een AI-lijst die speelde (lijst_hervatten.dart).
    if (BewaardeLijst.uitJson(await lees('resume_lijst.json')) case final l? when l.pad.isNotEmpty) uit.add(l.pad);
  } catch (_) {/* een half geschreven bestand: dan wat er gelezen is, zoals restore zelf */}
  return uit;
}

/// Wat de spelerbalk en Nu speelt van een speler lezen en kunnen — de speler van dit toestel
/// ([PlayerStore]) of een zone op afstand (`ZoneSpeler` in zone_speler.dart).
///
/// **Waarom (Saber, 21-10-2026).** "Speelt op: … ▾": kies je de pc als zone op je gsm, dan tonen de balk
/// en Nu speelt wat de pc speelt, en sturen hun knoppen de pc. Door de schermen tegen deze vorm te laten
/// praten in plaats van tegen [PlayerStore] zegt de compiler waar een scherm nog aan de eigen speler
/// hangt — en dat is precies de fout die je anders pas merkt als je op je gsm op pauze drukt en de pc
/// doorspeelt.
abstract interface class Speelbron implements NowPlayingSource {
  /// De kleur en de kleurvlekken van de hoes, voor de was achter de balk en Nu speelt.
  int? get wasKleur;
  List<HoesVlek> get hoesVlekken;

  bool get radioMode;
  bool get hasNext;
  bool get hasPrev;

  /// Waarom er niets klinkt, als er iets mis is (een bestand dat niet open gaat; een zone die niet
  /// bereikbaar is).
  String? get speelFout;
  bool get speeltHerhaling;
  int get currentIndex;
  List<Track> get queueTracks;
  Track? get volgendNummer;
  Bijstelling? get luidheidToegepast;

  /// Het volume van de app (0–100), los van het volume van het toestel.
  double get volume;
  void setVolume(double v);

  void toggleShuffle();
  void cycleRepeat();
  Future<void> springNaar(int plek);

  /// Het nummer op [plek] in [queueTracks] eruit, of van [van] naar [naar]. False als het niet kon.
  bool haalUitWachtrij(int plek);
  bool verplaatsInWachtrij(int van, int naar);
}

/// Een wachtrij beginnen of aanvullen — hier, of in de gekozen zone. Zie `rijVoor` in main.dart.
abstract interface class Rijbediening {
  Future<void> playQueue(List<Track> queue, int index, {Uint8List? cover});
  Future<void> shuffleAll(List<Track> tracks);
  void speelHierna(List<Track> nummers);
  void zetAchteraan(List<Track> nummers);
  Future<void> speelNuMetRest(Track t);
}

/// Wat een volger van de speler nodig heeft (samen spelen, `samen.dart`). Een interface, zodat de volger in
/// een toets te maken is: [PlayerStore] bouwt een libmpv-speler in een veld.
abstract interface class VolgSpeler {
  Track? get current;
  bool get playing;
  Duration get positieNauwkeurig;
  List<Track> get queueTracks;
  void pauzeer();
  void seek(Duration d);
  void speelAf();
  Future<void> zetSnelheid(double v);
  Future<void> neemOver(List<Track> rij, int index, Duration positie,
      {bool spelen, bool shuffle, RepeatMode herhaal});
  bool zetRijRondHuidig(List<Track> rij, int index);
}

/// Wat de radio van een uitgang nodig heeft (`radio.dart`): de speler van dit toestel ([PlayerStore]), of een
/// speaker die de pc stuurt (`speaker_radio.dart`; Saber, 22-10-2026: "pc draait, speaker speelt"). Er is één
/// radio; bij elke start kiest hij zijn uitgang.
abstract interface class Radiospeler implements Listenable {
  List<RadioItem> get radioQueue;
  int get radioIndex;
  bool get radioDroog;
  bool get wilVerder;
  bool get playing;
  Duration get duration;
  Duration get positieErgens;
  abstract Future<List<RadioItem>> Function()? radioExtend;
  abstract void Function(List<RadioItem> gespeeld)? bijRadioEinde;
  abstract void Function(RadioItem item, {required bool bestand})? bijRadioOverslaan;
  Future<void> playRadio(List<RadioItem> items, {int start = 0});
  void voegToeAanRadio(List<RadioItem> meer);
  Future<bool> haalUitRadio(String pad);
  RadioItem? wordtLokaalInRadio(RadioItem oud, Track t);

  /// De plaatshouder van een voorstel (manuele radio) vervangen door het gekozen nummer, of weghalen (null).
  bool vervangInRadio(RadioItem oud, RadioItem? nieuw);

  /// De radio speelt voortaan op een andere uitgang: stilvallen en de radio loslaten.
  Future<void> verlaatRadio();
}
