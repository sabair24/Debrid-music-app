/// Inspreken bij "Zeg wat je wil horen" (Saber, 16-12-2026): je toestel maakt van je stem een zin (gratis), en die zin
/// gaat dezelfde weg als een getypte (vaste_opdracht.dart, opdracht.dart).
///
/// Het toestel luistert alleen (Inspraak.kt, Inspraak.swift). Wanneer je klaar bent, beslist dit bestand: na anderhalve
/// seconde zonder nieuw woord, zijn keuze "vanzelf verder".
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

import 'tv.dart';

/// Zo lang stil = klaar met praten.
const Duration kInspraakStilte = Duration(milliseconds: 1500);

/// Zo lang wachten op het eerste woord.
const Duration kInspraakEerste = Duration(seconds: 7);

/// Nooit langer dan dit: Apple stopt zelf na een minuut.
const Duration kInspraakHoogstens = Duration(seconds: 40);

/// Zo lang krijgt het toestel na het laatste woord om er zijn beste versie van te maken.
const Duration kInspraakAfronden = Duration(milliseconds: 1200);

/// De talen waarin je kan praten; het knopje wisselt ertussen.
enum InspraakTaal {
  /// Vlaams eerst: "schoon", "zet eens wat stiller". Kent het toestel dat niet, dan het Nederlands van Nederland.
  nl('NL', ['nl-BE', 'nl-NL']),
  en('EN', ['en-US', 'en-GB']);

  const InspraakTaal(this.kort, this.codes);
  final String kort;
  final List<String> codes;

  static InspraakTaal uit(String naam) => values.asNameMap()[naam] ?? nl;
}

/// Wat er verstaan is: de beste lezing, en wat het ook kon zijn (voor namen die het toestel niet kent).
class Verstaan {
  const Verstaan(this.tekst, [this.ook = const []]);
  final String tekst;
  final List<String> ook;

  /// De zin voor het model: met de andere lezingen erbij kiest het per naam wat klopt ("wes" of "west").
  /// [eigen]: wat er in je bibliotheek net zo klinkt (klank.dart).
  String voorModel([List<String> eigen = const []]) {
    final anders = {for (final o in ook) if (o.trim().isNotEmpty && o.trim() != tekst) o.trim()};
    return '$tekst\n(ingesproken'
        '${anders.isEmpty ? '' : ', ook verstaan als: ${anders.take(3).join(' | ')}'}'
        '${eigen.isEmpty ? '' : '; in de bibliotheek klinkt zo: ${eigen.join(' | ')}'})';
  }
}

/// De lijn naar het toestel. Een klasse, zodat de toetsen hem kunnen nabootsen.
class InspraakPoort {
  const InspraakPoort();
  static const _kanaal = MethodChannel('debridmusic/inspraak');
  static const _hoort = EventChannel('debridmusic/inspraak_hoort');

  Future<bool> kan() async {
    try {
      return await _kanaal.invokeMethod<bool>('kan') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Kwam de app open via "Inspreken" op het icoon? Daarna weer nee.
  Future<bool> gevraagd() async {
    try {
      return await _kanaal.invokeMethod<bool>('gevraagd') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// [f] als je het kiest terwijl de app al loopt.
  void bijVraag(void Function()? f) => _kanaal.setMethodCallHandler(f == null
      ? null
      : (c) async {
          if (c.method == 'nu') f();
        });

  Stream<Map<Object?, Object?>> get hoort =>
      _hoort.receiveBroadcastStream().map((e) => e is Map ? e.cast<Object?, Object?>() : const {});

  /// Null als het luistert, anders waarom niet.
  Future<String?> begin({required List<String> talen, required List<String> woorden, required bool speelt}) =>
      _kanaal.invokeMethod<String>('begin',
          {'talen': talen, 'woorden': woorden, 'speelt': speelt, 'stilteMs': kInspraakStilte.inMilliseconds});
  Future<void> stop() => _kanaal.invokeMethod<void>('stop');
  Future<void> weg() => _kanaal.invokeMethod<void>('weg');
}

/// Kan je op dit toestel inspreken? Op de gsm, de iPad, de Mac en de Shield (Saber, 16-12-2026); de pc heeft geen
/// microfoon. Waar dit onwaar blijft, staat er nergens een microfoon.
final ValueNotifier<bool> inspraakKan = ValueNotifier(false);

/// Vraagt het, en bij nee opnieuw telkens als de app in beeld komt, tot het ja is.
///
/// **Waarom opnieuw (Saber, 17-12-2026: "ik zie niets, geen microfoon op shield").** Alleen MainActivity kan antwoorden.
/// Na een update of een herstart draait de app op de Shield zonder scherm (Ontvanger.kt), en een gsm begint zo via
/// Android Auto. De enige vraag kwam dan te vroeg, het antwoord was nee, en dat bleef zo tot de app herstartte.
/// [toestel] alleen voor een toets.
Future<void> zoekInspraakUit([InspraakPoort poort = const InspraakPoort(), bool? toestel]) async {
  if (!(toestel ?? (Platform.isAndroid || Platform.isIOS || Platform.isMacOS))) return;
  // Vóór de vraag: komt het scherm er terwijl het antwoord onderweg is, dan telt dat mee.
  _kanOpnieuw ??= AppLifecycleListener(onResume: () => unawaited(zoekInspraakUit(poort, toestel)));
  final kan = await poort.kan();
  if (!kan) return;
  inspraakKan.value = true;
  _kanOpnieuw?.dispose();
  _kanOpnieuw = null;
}

AppLifecycleListener? _kanOpnieuw;

/// Voor een toets: alsof de app net begint.
@visibleForTesting
void vergeetInspraak() {
  _kanOpnieuw?.dispose();
  _kanOpnieuw = null;
  inspraakKan.value = false;
}

/// "Inspreken" op het icoon van de app (Saber, 16-12-2026: ook "buiten de app"): [open] zodra je dat koos, ook als de
/// app daar pas door begon. Geeft terug hoe je ermee ophoudt.
VoidCallback volgInspraakVanBuiten(Future<void> Function() open, [InspraakPoort poort = const InspraakPoort()]) {
  if (isTv) return () {};
  var klaar = false;
  Future<void> kijk() async {
    if (!klaar && await poort.gevraagd() && !klaar) await open();
  }

  poort.bijVraag(() => unawaited(kijk()));
  unawaited(kijk());
  return () {
    klaar = true;
    poort.bijVraag(null);
  };
}

/// Luistert de app nu naar je stem? De herkenner van Android vraagt dan zelf het geluid op; de muziek gaat zachter en
/// stopt niet (now_playing.dart).
final ValueNotifier<bool> inspraakLuistert = ValueNotifier(false);

enum InspraakFase { stil, begint, luistert, rondtAf }

class Inspraak extends ChangeNotifier {
  Inspraak({this.poort = const InspraakPoort(), this.zachter, this.speelt});
  final InspraakPoort poort;

  /// De muziek zachter terwijl je praat, en daarna terug.
  final MuziekZachter? zachter;

  /// Speelt dit toestel zelf muziek? Dan blijft zijn geluidssessie open (Inspraak.swift).
  final bool Function()? speelt;

  /// Eén tegelijk: er is maar één microfoon.
  static Inspraak? _nu;

  InspraakFase _fase = InspraakFase.stil;
  InspraakFase get fase => _fase;
  bool get bezig => _fase != InspraakFase.stil;

  /// Wat er al verstaan is, terwijl je praat.
  String tekst = '';

  /// Hoe luid je praat, 0–1, voor het bolletje rond de microfoon.
  final ValueNotifier<double> niveau = ValueNotifier(0);

  /// Waarom het niet lukte, in gewone taal.
  String? fout;

  List<String> _ook = const [];
  Completer<Verstaan?>? _uit;
  StreamSubscription<Map<Object?, Object?>>? _oor;
  Timer? _stilte, _hoogstens;
  bool _gedempt = false, _dicht = false;

  /// Luister naar één zin. Null: niets gehoord, gestopt, of het lukte niet ([fout]).
  Future<Verstaan?> luister(InspraakTaal taal, {List<String> woorden = const []}) async {
    if (bezig) return null;
    _nu?.weg();
    _nu = this;
    inspraakLuistert.value = true;
    final uit = _uit = Completer<Verstaan?>();
    tekst = '';
    fout = null;
    _ook = const [];
    _zet(InspraakFase.begint);
    _oor = poort.hoort.listen(_hoor, onError: (Object _) => _klaar(null, 'fout'));
    try {
      final nee = await poort.begin(talen: taal.codes, woorden: woorden, speelt: speelt?.call() ?? false);
      if (nee != null) _klaar(null, nee);
    } catch (_) {
      _klaar(null, 'fout');
    }
    if (identical(_uit, uit) && !uit.isCompleted) {
      _hoogstens = Timer(kInspraakHoogstens, klaar);
      _stilte ??= Timer(kInspraakEerste, () => _klaar(null, 'niets'));
    }
    return uit.future;
  }

  void _hoor(Map<Object?, Object?> e) {
    if (!bezig) return;
    switch (e['soort']) {
      case 'luistert':
        if (_fase == InspraakFase.begint) _zet(InspraakFase.luistert);
        _demp(true);
      case 'niveau':
        niveau.value = ((e['waarde'] as num?)?.toDouble() ?? 0).clamp(0, 1);
      case 'woorden':
        final t = '${e['tekst'] ?? ''}'.trim();
        final ook = e['ook'];
        if (ook is List && ook.isNotEmpty) _ook = [for (final o in ook) '$o'];
        if (t.isNotEmpty && t != tekst) {
          tekst = t;
          if (_fase != InspraakFase.rondtAf) {
            _stilte?.cancel();
            _stilte = Timer(kInspraakStilte, klaar);
          }
          notifyListeners();
        }
        if (e['klaar'] == true) _klaar(tekst.isEmpty ? null : Verstaan(tekst, _ook), tekst.isEmpty ? 'niets' : null);
      case 'fout' when e['code'] == 'weg':
        // De app ging uit beeld.
        _klaar(null, null);
      case 'fout':
        // Er is al iets verstaan: dan telt dat, ook als het toestel het daarna opgaf.
        _klaar(tekst.isEmpty ? null : Verstaan(tekst, _ook), tekst.isEmpty ? '${e['code']}' : null);
    }
  }

  /// Klaar met praten: het toestel maakt er zijn beste versie van. Komt die niet, dan wat er al stond.
  void klaar() {
    if (!bezig || _fase == InspraakFase.rondtAf) return;
    _stilte?.cancel();
    _demp(false);
    if (tekst.isEmpty) return _klaar(null, 'niets');
    _zet(InspraakFase.rondtAf);
    unawaited(poort.stop().catchError((Object _) {}));
    _stilte = Timer(kInspraakAfronden, () => _klaar(Verstaan(tekst, _ook), null));
  }

  /// Toch niet.
  void weg() => _klaar(null, null);

  void _klaar(Verstaan? v, String? waarom) {
    final uit = _uit;
    if (uit == null) return;
    _uit = null;
    _stilte?.cancel();
    _hoogstens?.cancel();
    _stilte = _hoogstens = null;
    unawaited(_oor?.cancel());
    _oor = null;
    unawaited(poort.weg().catchError((Object _) {}));
    _demp(false);
    if (identical(_nu, this)) {
      _nu = null;
      inspraakLuistert.value = false;
    }
    niveau.value = 0;
    fout = waarom == null ? null : _inWoorden(waarom);
    _zet(InspraakFase.stil);
    uit.complete(v);
  }

  static String _inWoorden(String code) => switch (code) {
        'niets' => 'Ik hoorde niets. ${isTv ? 'Druk' : 'Tik'} op de microfoon en zeg het nog eens.',
        // Android vraagt het nog een keer; pas na een tweede nee is het iets voor de instellingen.
        'rechtnogeens' => 'De app mag je microfoon nog niet gebruiken. ${isTv ? 'Druk' : 'Tik'} nog eens op de microfoon en '
            'kies “Toestaan”.',
        'recht' => 'De app mag je microfoon niet gebruiken. Dat zet je aan in de instellingen van je toestel.',
        'herkenner' =>
          'De spraakherkenning van je toestel mag de microfoon niet gebruiken. Geef ze aan de Google-app, in de '
              'instellingen van je toestel.',
        'net' => 'Je toestel kon de spraakherkenning niet bereiken. Typen kan altijd.',
        'taal' => 'Je toestel kent deze taal niet voor spraak.',
        'microfoon' => 'De microfoon is nu niet vrij.',
        _ => 'Inspreken lukte niet ($code). Typen kan altijd.',
      };

  void _demp(bool aan) {
    if (_gedempt == aan) return;
    _gedempt = aan;
    aan ? zachter?.begin() : zachter?.terug();
  }

  void _zet(InspraakFase f) {
    _fase = f;
    if (!_dicht) notifyListeners();
  }

  @override
  void dispose() {
    _dicht = true;
    weg();
    niveau.dispose();
    super.dispose();
  }
}

/// Een speaker die nu zachter gaat: zijn id en zijn volume (0–100).
typedef ZachtLid = ({String id, int volume});

/// De muziek even zachter, zodat je toestel je stem hoort (Saber, 16-12-2026: "het volume van wat je bedient zakt even
/// en komt daarna terug zoals het stond").
///
/// Op dit toestel is dat de gewone demping. Bedien je een zone, dan gaat elke speaker daarvan naar [kZachterDeel] en
/// daarna naar precies zijn eigen stand: een groep naar verhouding terugrekenen schuift elke keer een streepje op.
class MuziekZachter {
  MuziekZachter({required this.hier, this.elders, this.stuur});
  final void Function(bool aan) hier;
  final List<ZachtLid> Function()? elders;

  /// Het volume van één speaker zetten; null als het aankwam.
  final Future<String?> Function(String id, int volume)? stuur;

  /// Waar elke speaker stond. Blijft na het terugzetten nog even staan: de speaker meldt zijn oude stand pas iets
  /// later, en "kantoor zachter" moet rekenen met wat je hoorde, niet met de demping.
  static final Map<String, ({int volume, DateTime? tot})> _stond = {};

  static int? stond(String id) {
    final s = _stond[id];
    if (s == null) return null;
    if (s.tot case final tot? when DateTime.now().isAfter(tot)) {
      _stond.remove(id);
      return null;
    }
    return s.volume;
  }

  @visibleForTesting
  static void vergeet() => _stond.clear();

  Map<String, int> _nu = const {};
  Future<void> _heen = Future.value();

  /// Klaar als elke speaker weer op zijn stand staat: pas dan een nieuw volume sturen.
  Future<void> klaar = Future.value();

  void begin() {
    hier(true);
    final stuur = this.stuur;
    if (stuur == null) return;
    // Heel zacht kan niet zachter, en een speaker zonder volume laten we met rust.
    _nu = {for (final l in elders?.call() ?? const <ZachtLid>[]) if (l.volume > 5) l.id: stond(l.id) ?? l.volume};
    for (final e in _nu.entries) {
      _stond[e.key] = (volume: e.value, tot: null);
    }
    _heen = Future.wait([for (final e in _nu.entries) _probeer(stuur, e.key, (e.value * kZachterDeel).round())]);
  }

  void terug() {
    hier(false);
    final stuur = this.stuur;
    final leden = _nu;
    _nu = const {};
    if (stuur == null || leden.isEmpty) return;
    klaar = () async {
      await _heen;
      await Future.wait([
        for (final e in leden.entries)
          () async {
            // Dit mag niet mislukken: anders blijft je kamer zacht.
            if (await _probeer(stuur, e.key, e.value) != null) {
              await Future<void>.delayed(const Duration(seconds: 1));
              await _probeer(stuur, e.key, e.value);
            }
            _stond[e.key] = (volume: e.value, tot: DateTime.now().add(const Duration(seconds: 4)));
          }()
      ]);
    }();
  }

  static Future<String?> _probeer(Future<String?> Function(String, int) stuur, String id, int v) async {
    try {
      return await stuur(id, v);
    } catch (e) {
      return '$e';
    }
  }
}

/// Zo zacht gaat een speaker terwijl je praat.
const double kZachterDeel = .4;

/// De namen die je toestel moet kennen: je kamers en lijsten eerst, dan je artiesten (de vaakst gespeelde vooraan), en
/// de woorden van een mix. Apple neemt er hoogstens honderd.
List<String> inspraakWoorden({
  required Iterable<String> zones,
  required Iterable<String> lijsten,
  required Iterable<String> artiesten,
  int hoogstens = 100,
}) {
  final uit = <String>{};
  void neem(Iterable<String> l, int n) {
    var i = 0;
    for (final x in l) {
      final t = x.trim();
      // Een heel lange naam helpt niet, en "Various Artists" zegt niemand.
      if (t.length < 2 || t.length > 40 || i >= n || uit.length >= hoogstens) continue;
      if (uit.add(t)) i++;
    }
  }

  neem(zones, 12);
  neem(const ['Radio edit', 'Extended mix', 'Club mix', 'Remix', 'Original mix', 'Instrumental', 'Live'], 7);
  neem(lijsten, 20);
  neem(artiesten, hoogstens);
  return uit.toList();
}
