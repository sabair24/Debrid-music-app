/// Een begrepen zin uitvoeren op de speler: pauze, volume, een andere zone, een nummer uit je eigen bibliotheek, een
/// lijst. Zonder scherm, zodat het te toetsen is; wat er gebeurde komt terug als tekst ([Antwoord]).
///
/// **Wat hier geldt (Saber, 16-12-2026):** noem je geen zone, dan daar waar nu muziek speelt, en anders waar je zelf
/// naar kijkt; speelt er op meer plaatsen iets, dan vraagt de app waar. Een nummer dat je niet hebt haalt de app
/// ([Antwoord.halen], `opdracht_werk.dart`). Antwoorden alleen in tekst. Wissen en instellingen kunnen hier niet.
library;

import 'catalog.dart' show CatalogTrackHit;
import 'eigen_zoeken.dart';
import 'lan/zones.dart' show ZoneStaat;
import 'models.dart';
import 'opdracht.dart';
import 'player.dart' show RepeatMode, Rijbediening, Speelbron;
import 'vaste_opdracht.dart';
import 'verbeter_naam.dart';

/// Wat een gehaald nummer moet doen zodra het er is.
enum HaalDoel {
  nu,
  hierna,
  achteraan,
  lijst,

  /// Alleen in je bibliotheek.
  bewaar,
}

/// Iets wat je niet hebt en dat er toch moet komen.
class Halen {
  const Halen(this.items, this.doel, {this.zone = '', this.lijst, this.daarna});
  final List<OpdrachtItem> items;
  final HaalDoel doel;

  /// De zone waar het moet spelen.
  final String zone;

  /// Zodra het in [zone] speelt: de andere zones die je noemde erbij. Geeft terug wat er niet lukte, of null.
  final Future<String?> Function()? daarna;

  /// Waar je het voor liet halen om te horen, staat op proef: hou je het niet, dan biedt het overzicht het aan om weg
  /// te doen (Saber, 16-12-2026). Wat je in een lijst wil of liet downloaden, is meteen van jou.
  bool get opProef => doel == HaalDoel.nu || doel == HaalDoel.hierna || doel == HaalDoel.achteraan;

  /// Bij [HaalDoel.lijst]: in welke.
  final EigenLijst? lijst;
}

class Keuze {
  const Keuze(this.naam, this.doe);
  final String naam;
  final Future<Antwoord> Function() doe;
}

class Antwoord {
  const Antwoord(this.tekst, {this.keuzes = const [], this.halen, this.gelukt = true, this.radioVan})
      : alsRadio = false;
  const Antwoord.nee(this.tekst, {this.keuzes = const [], this.alsRadio = false})
      : halen = null,
        radioVan = null,
        gelukt = false;
  final String tekst;
  final List<Keuze> keuzes;
  final Halen? halen;
  final bool gelukt;

  /// Van deze artiest heb je niets: een radio rond hem kan wel.
  final String? radioVan;

  /// "Iets uit mijn bib wat ik nog nooit hoorde": dat kan de app niet opzoeken, maar een radio uit die zin wel.
  final bool alsRadio;
}

/// Waar muziek kan spelen: een toestel, een speaker, of een lid van een groep.
class Plek {
  const Plek(this.zone, {this.lid});
  final ZoneStaat zone;

  /// Het id van het lid binnen de groep van [zone], of null als [zone] alleen staat.
  final String? lid;
  String get id => lid ?? zone.id;
  String get naam => lid == null ? zone.naam : zone.leden.where((l) => l.id == lid).firstOrNull?.naam ?? zone.naam;
}

/// Een afspeellijst of verzameling van jou.
class EigenLijst {
  const EigenLijst(this.naam, {required this.speel, required this.zetIn, this.ook = const []});
  final String naam;

  /// Hoe je ze ook noemt: "favorites", "liked songs".
  final List<String> ook;

  /// Geeft terug waarom het niet lukte, of null.
  final Future<String?> Function({required bool schud}) speel;
  final Future<String?> Function(List<Track> nummers) zetIn;
}

/// De speler van een zone, voor zolang de opdracht duurt.
class Uitgang {
  const Uitgang(this.bron, {this.volumeBekend = true, this.volumeVast = false, this.klaar});
  final Speelbron bron;
  final bool volumeBekend;

  /// Het volume van de app doet hier niets (bit-perfect).
  final bool volumeVast;
  final void Function()? klaar;
}

/// Wat de bediening van de app nodig heeft. Als functies, zodat een toets ze nabootst.
class BedieningDiensten {
  const BedieningDiensten({
    required this.zones,
    required this.hier,
    required this.gekozen,
    required this.kies,
    required this.uitgang,
    required this.rij,
    required this.stuur,
    required this.verplaats,
    required this.hart,
    required this.nummers,
    required this.albums,
    required this.lijsten,
    required this.maakLijst,
    this.speelbaar,
    this.stond,
    this.buiten = false,
    this.wacht = const Duration(milliseconds: 500),
    this.bedoeld,
  });

  /// Wat je bedoeld kunt hebben met een nummer dat je niet hebt en dat onder die naam niet bestaat. Null, of niets
  /// gevonden: gewoon halen wat je zei.
  final Future<Vermoeden> Function(OpdrachtItem item)? bedoeld;

  /// Alle zones die de pc kent; leeg zonder pc.
  final List<ZoneStaat> Function() zones;

  /// De zone van dit toestel, en de zone die je nu bedient.
  final String Function() hier, gekozen;
  final void Function(String zone) kies;

  /// De speler van [zone]; null: die van dit toestel.
  final Uitgang Function(String? zone) uitgang;

  /// De wachtrij van de gekozen zone.
  final Rijbediening Function() rij;
  final Future<String?> Function(String zone, Map<String, dynamic> opdracht) stuur;
  final Future<String?> Function(String van, String naar) verplaats;

  /// Vindt dit nummer leuk; geeft terug wat er gebeurde.
  final Future<String> Function(Track t) hart;
  final Iterable<Track> Function() nummers;
  final Iterable<Album> Function() albums;
  final List<EigenLijst> Function() lijsten;

  /// Een nieuwe afspeellijst met deze nummers; geeft terug waarom het niet lukte, of null.
  final Future<String?> Function(String naam, List<Track> nummers) maakLijst;

  /// Welke van deze nummers in [zone] nu kunnen spelen, en waarom niet als het er geen zijn: op mobiele data of zonder
  /// pc alleen wat op dit toestel staat. Null: alles kan.
  final ({List<Track> nu, String waarom}) Function(String zone, List<Track> nummers)? speelbaar;

  /// Hoe luid een speaker stond voor hij zachter ging omdat je sprak (inspraak.dart). Null: gewoon wat hij meldt.
  final int? Function(String zone)? stond;

  /// Dit toestel zit op mobiele data: zonder zone erbij gaat het over dit toestel, ook als er thuis iets speelt (Saber,
  /// 02-11-2026: "Buiten alleen gsm").
  final bool buiten;

  /// Zo lang krijgt een zone om te zeggen dat iets niet kan.
  final Duration wacht;
}

/// Een gewone stap van het volume, en een "flinke".
const int kVolumeStap = 10, kVolumeFlink = 25;

/// Zoveel onbekende nummers in één zin zoekt de app na; meer is een lijst, en dat worden te veel vragen aan de winkels.
const int kVerbeterHoogstens = 3;

class Bediening {
  const Bediening(this.d);
  final BedieningDiensten d;

  /// De plaatsen waar muziek kan spelen; wie in een groep zit staat er apart bij.
  List<Plek> get plekken => [
        for (final z in d.zones())
          if (z.leden.length > 1) ...[for (final l in z.leden) Plek(z, lid: l.id)] else Plek(z),
      ];

  static String _soort(Plek p) => p.lid == null
      ? p.zone.soort.name
      : p.zone.leden.where((l) => l.id == p.lid).firstOrNull?.soort.name ?? '';

  /// De woorden van elke plek, voor [leesVasteOpdracht].
  List<Set<String>> get zoneNamen =>
      [for (final p in plekken) zoneWoorden(p.naam, soort: _soort(p), hier: p.id == d.hier())];

  /// Noemt deze zin een zone?
  bool noemtZone(String zin) => zonesInZin(zinWoorden(zin), zoneNamen).zones.isNotEmpty;

  /// Een korte opdracht zonder model, of null als de zin dat niet is.
  Future<Antwoord>? probeer(String zin) {
    final alle = plekken;
    final o = leesVasteOpdracht(zin, zones: zoneNamen);
    if (o == null) return null;
    return doe(o.actie,
        getal: o.getal,
        waar: [for (final i in o.zones) alle[i]],
        van: o.van == null ? null : alle[o.van!],
        overal: o.overal,
        flink: o.flink);
  }

  /// Wat het model begreep. Null: dit is geen werk voor hier (een download, een radio …).
  ///
  /// [zin]: wat je zei. Is dat enkel een naam ("usher"), dan kan het je eigen nummers of een radio zijn: vragen.
  Future<Antwoord?> voer(Opdracht o, {String zin = ''}) async {
    if (!kanDoen(o.actie)) return null;
    o = metErtussen(o, zin);
    final waar = <Plek>[];
    for (final w in [if (o.van.isNotEmpty) o.van, ...o.waar]) {
      final p = _plekVan(w);
      // "Speel ook in de keuken" als er geen keuken is: niets doen, en zeggen wat er wel is.
      if (p == null) return Antwoord.nee('Ik ken geen zone “$w”. ${_welkeZones()}');
      if (!waar.any((x) => x.id == p.id)) waar.add(p);
    }
    // Waar het moet spelen. "Van de tv" is waar het nu speelt: daar hoeft het niet ook.
    final genoemd = {for (final w in o.waar) _plekVan(w)?.id};
    final doel = genoemd.isEmpty ? waar : [for (final p in waar) if (genoemd.contains(p.id)) p];
    if (o.doe == VasteActie.verplaats) {
      return _verplaats(genoemd.isEmpty ? const [] : doel, van: o.van.isEmpty ? null : _plekVan(o.van));
    }
    if (o.actie == OpdrachtActie.bediening) return doe(o.doe!, getal: o.getal, waar: waar);
    if (o.actie == OpdrachtActie.lijst) return _inLijst(o);
    if (o.actie == OpdrachtActie.spelen && o.items.length == 1 && zin.isNotEmpty) {
      final i = o.items.single;
      if (i.wat == OpdrachtWat.alles && isGenoemdeArtiest(zin.trim(), i.artiest)) {
        final n = zoekEigenArtiest(d.nummers(), i.artiest).length;
        if (n > 0) {
          return Antwoord('Wat wil je van ${i.artiest} horen?',
              keuzes: [Keuze(n == 1 ? 'Het nummer dat ik heb' : 'De $n nummers die ik heb', () => _speel(o, doel))],
              radioVan: i.artiest);
        }
      }
    }
    return _speel(o, doel);
  }

  /// Is dit werk voor hier?
  static bool kanDoen(OpdrachtActie a) => switch (a) {
        OpdrachtActie.spelen ||
        OpdrachtActie.hierna ||
        OpdrachtActie.achteraan ||
        OpdrachtActie.lijst ||
        OpdrachtActie.bediening =>
          true,
        _ => false,
      };

  String _welkeZones() {
    final namen = [for (final p in plekken) p.naam];
    return namen.isEmpty ? 'Er is nu geen enkele zone te zien; is je pc bereikbaar?' : 'Wel: ${_en(namen)}.';
  }

  Plek? _plekVan(String woorden) {
    final alle = plekken;
    final raak = zonesInZin(zinWoorden(woorden), zoneNamen).zones;
    return raak.length == 1 ? alle[raak.single] : null;
  }

  // ── Waar? ────────────────────────────────────────────────────────────────

  /// De zone met dit id, of de groep waar ze in speelt.
  ZoneStaat? _zoneVan(String id) => d.zones().where((z) => z.id == id || z.leden.any((l) => l.id == id)).firstOrNull;

  bool _speelt(String id) {
    if (id == d.hier()) {
      final u = d.uitgang(null);
      final s = u.bron.playing;
      u.klaar?.call();
      if (s) return true;
    }
    return _zoneVan(id)?.playing ?? false;
  }

  /// Waar het over gaat als je geen zone noemt: waar je nu naar kijkt als daar iets speelt, anders de ene andere zone
  /// die speelt, en anders waar je nu naar kijkt. Meer dan één: [vraag].
  ({String? zone, List<ZoneStaat> vraag}) waarSpeeltHet() {
    final nu = d.gekozen();
    if (d.buiten || _speelt(nu)) return (zone: nu, vraag: const []);
    final elders = [for (final z in d.zones()) if (z.playing && z.id != nu) z];
    if (elders.length > 1) return (zone: null, vraag: elders);
    return (zone: elders.firstOrNull?.id ?? nu, vraag: const []);
  }

  String _naam(String id) =>
      plekken.where((p) => p.id == id).firstOrNull?.naam ?? _zoneVan(id)?.naam ?? 'die zone';

  /// "op dit toestel", "op Hal".
  String _in(String zone) => zone == d.hier() ? 'op dit toestel' : 'op ${_naam(zone)}';

  Antwoord _waar(List<ZoneStaat> zones, Future<Antwoord> Function(String zone) doe) => Antwoord(
        'Er speelt muziek op ${_en([for (final z in zones) z.naam])}. Waar bedoel je?',
        keuzes: [for (final z in zones) Keuze(z.naam, () => doe(z.id))],
      );

  // ── De knoppen ───────────────────────────────────────────────────────────

  static const _heleBibliotheek =
      Opdracht(OpdrachtActie.spelen, items: [OpdrachtItem(wat: OpdrachtWat.bibliotheek)], schud: true);

  Future<Antwoord> doe(VasteActie a,
      {int? getal, List<Plek> waar = const [], Plek? van, bool overal = false, bool flink = false}) async {
    switch (a) {
      case VasteActie.verplaats:
        return _verplaats(waar, van: van);
      case VasteActie.samen:
        return _samen(waar);
      case VasteActie.los:
        return _los(waar);
      case VasteActie.bibliotheek:
        return _speel(_heleBibliotheek, waar);
      default:
        break;
    }
    if (overal) {
      final speelt = [for (final z in d.zones()) if (z.playing && z.id != d.hier()) z.id];
      if (_speelt(d.hier())) speelt.insert(0, d.hier());
      if (speelt.isEmpty) return const Antwoord.nee('Er speelt nergens iets.');
      return _opElk(a, speelt, getal: getal, flink: flink);
    }
    if (waar.isNotEmpty) {
      // Het volume is van de speaker zelf; al de rest is van de groep waar hij in speelt.
      final volume = a == VasteActie.zachter || a == VasteActie.luider || a == VasteActie.volume;
      return _opElk(a, [...{for (final p in waar) volume ? p.id : p.zone.id}], getal: getal, flink: flink);
    }
    final w = waarSpeeltHet();
    if (w.zone == null) return _waar(w.vraag, (z) => _opElk(a, [z], getal: getal, flink: flink));
    return _opElk(a, [w.zone!], getal: getal, flink: flink, vanzelf: true);
  }

  /// [vanzelf]: je noemde zelf geen zone; waar je naar kijkt hoeft er dan niet bij te staan.
  Future<Antwoord> _opElk(VasteActie a, List<String> zones,
      {int? getal, bool flink = false, bool vanzelf = false}) async {
    final uit = <Antwoord>[];
    for (final z in zones) {
      uit.add(await _op(a, z, getal: getal, flink: flink, noem: !vanzelf || z != d.gekozen()));
    }
    return _bijeen(uit);
  }

  static Antwoord _bijeen(List<Antwoord> l) => l.length == 1
      ? l.single
      : Antwoord({for (final x in l) x.tekst}.join('\n'), gelukt: l.every((x) => x.gelukt));

  /// De speler van [zone]: die van dit toestel, of van de groep waar ze in speelt.
  Uitgang _uitgang(String zone) => d.uitgang(zone == d.hier() ? null : _zoneVan(zone)?.id ?? zone);

  /// [noem]: zeg erbij waar het gebeurde.
  Future<Antwoord> _op(VasteActie a, String zone, {int? getal, bool flink = false, bool noem = false}) async {
    final staat = _zoneVan(zone);
    final waar = noem ? ' ${_in(zone)}' : '';
    if (zone != d.hier()) {
      if (staat == null) return const Antwoord.nee('Die zone is er nu niet.');
      if (!staat.online && !staat.playing) return Antwoord.nee('${_naam(zone)} is nu niet bereikbaar.');
    }
    if (a == VasteActie.zachter || a == VasteActie.luider || a == VasteActie.volume) {
      return _volume(a, zone, getal: getal, flink: flink);
    }
    final u = _uitgang(zone);
    try {
      final p = u.bron;
      final t = p.current;
      final speelt = p.playing || p.speeltErgens;
      if (t == null) {
        if (a == VasteActie.pauze) return Antwoord.nee('Er speelt nu niets$waar.');
        return Antwoord.nee('Er staat niets klaar$waar. Zeg wat je wil horen.', keuzes: [
          if ((a == VasteActie.speel || a == VasteActie.shuffleAan) && d.nummers().isNotEmpty)
            Keuze('Shuffle mijn bibliotheek', () => _speelIn(_heleBibliotheek, zone)),
        ]);
      }
      final String tekst;
      switch (a) {
        case VasteActie.pauze:
          if (!speelt) return Antwoord.nee('Er speelt nu niets$waar.');
          p.pauzeer();
          tekst = 'Pauze$waar.';
        case VasteActie.speel:
          if (!speelt) p.speelAf();
          tekst = 'Speelt$waar: ${_nummer(t)}.';
        case VasteActie.volgende:
          if (!p.hasNext) return Antwoord.nee('Er komt niets meer na dit nummer$waar.');
          final v = p.volgendNummer;
          await p.next();
          tekst = v == null ? 'Volgende nummer$waar.' : 'Volgende$waar: ${_nummer(v)}.';
        case VasteActie.vorige:
          // Het vorige nummer, ook als dit al even speelt: de knop begint dan eerst opnieuw.
          if (p.position > const Duration(seconds: 3) && p.hasPrev) {
            p.seek(Duration.zero);
            await Future<void>.delayed(d.wacht);
          }
          await p.prev();
          tekst = 'Vorige nummer$waar.';
        case VasteActie.opnieuw:
          p.seek(Duration.zero);
          if (!speelt) p.speelAf();
          tekst = 'Van voren af aan$waar: ${_nummer(t)}.';
        case VasteActie.shuffleAan:
          p.zetShuffle(true);
          tekst = 'Shuffle staat aan$waar.';
        case VasteActie.shuffleUit:
          p.zetShuffle(false);
          tekst = 'Shuffle staat uit$waar.';
        case VasteActie.herhaalNummer:
          p.zetHerhaal(RepeatMode.one);
          tekst = 'Dit nummer wordt herhaald$waar: ${_nummer(t)}.';
        case VasteActie.herhaalAlles:
          p.zetHerhaal(RepeatMode.all);
          tekst = 'De hele rij wordt herhaald$waar.';
        case VasteActie.herhaalUit:
          p.zetHerhaal(RepeatMode.off);
          tekst = 'Herhalen staat uit$waar.';
        case VasteActie.hart:
          return Antwoord(await d.hart(t));
        case VasteActie.watSpeelt:
          final van = t.album.isEmpty ? '' : ', van ${t.album}';
          return Antwoord('${speelt ? 'Nu' : 'Op pauze'}$waar: ${_nummer(t)}$van.');
        case VasteActie.zachter || VasteActie.luider || VasteActie.volume:
        case VasteActie.verplaats || VasteActie.samen || VasteActie.los || VasteActie.bibliotheek:
          throw StateError('hierboven al gedaan');
      }
      return await _na(u, tekst);
    } finally {
      u.klaar?.call();
    }
  }

  /// Even wachten: een zone zegt pas na een paar tellen dat iets niet kan.
  Future<Antwoord> _na(Uitgang u, String tekst, {Halen? halen}) async {
    await Future<void>.delayed(d.wacht);
    final fout = u.bron.speelFout;
    return fout == null ? Antwoord(tekst, halen: halen) : Antwoord.nee(fout);
  }

  Future<Antwoord> _volume(VasteActie a, String zone, {int? getal, bool flink = false}) async {
    final staat = _zoneVan(zone);
    final lid = staat?.leden.where((l) => l.id == zone).firstOrNull;
    final stap = (flink ? kVolumeFlink : kVolumeStap) * (a == VasteActie.zachter ? -1 : 1);
    int nieuw(num nu) => (a == VasteActie.volume ? getal! : nu.round() + stap).clamp(0, 100);
    final van = zone == d.hier() ? 'dit toestel' : _naam(zone);
    const onbekend = 'Hoe luid het daar staat, weet ik niet. Zeg een getal, bijvoorbeeld “volume 30”.';
    // Een lid van een groep: alleen dat lid, niet de hele groep.
    if (lid != null && zone != d.hier()) {
      if (lid.volume < 0 && a != VasteActie.volume) return const Antwoord.nee(onbekend);
      final v = nieuw(d.stond?.call(zone) ?? lid.volume);
      final fout = await d.stuur(zone, {'cmd': 'volume', 'waarde': v});
      return fout == null ? Antwoord('Volume van $van: $v.') : Antwoord.nee(fout);
    }
    final u = _uitgang(zone);
    try {
      if (u.volumeVast) {
        return const Antwoord.nee('Het volume staat hier vast op vol; regel het met de knoppen van je toestel.');
      }
      if (!u.volumeBekend && a != VasteActie.volume) return const Antwoord.nee(onbekend);
      final v = nieuw(d.stond?.call(zone) ?? u.bron.volume);
      u.bron.setVolume(v.toDouble());
      return await _na(u, 'Volume van $van: $v.');
    } finally {
      u.klaar?.call();
    }
  }

  // ── Zones ────────────────────────────────────────────────────────────────

  /// De muziek naar [waar], en nergens anders meer. [van]: waar ze vandaan komt, als je dat zei.
  Future<Antwoord> _verplaats(List<Plek> waar, {Plek? van}) async {
    if (waar.isEmpty) return Antwoord.nee('Naar waar? ${_welkeZones()}');
    if (van != null) return _naar(van.zone, waar);
    final doel = {for (final p in waar) p.zone.id};
    final nu = _zoneVan(d.gekozen());
    // Noem je er meer, dan kan het in een daarvan al spelen: dan komt de rest erbij.
    bool telt(ZoneStaat z) => doel.length > 1 || !doel.contains(z.id);
    final bronnen = [for (final z in d.zones()) if (z.playing && telt(z)) z];
    final speeltDaar = waar.any((p) => p.zone.playing);
    if (nu != null && telt(nu) && (nu.playing || (bronnen.isEmpty && !speeltDaar && nu.speeltIets))) {
      return _naar(nu, waar);
    }
    if (bronnen.isEmpty) {
      // Stond het daar op pauze, dan speelt het daar verder.
      final daar = [for (final p in waar) if (p.zone.speeltIets) p.zone].firstOrNull;
      return daar == null ? const Antwoord.nee('Er speelt nergens iets om te verplaatsen.') : _naar(daar, waar);
    }
    if (bronnen.length > 1) {
      final namen = doel.length > 1 ? _en([for (final p in waar) p.naam]) : waar.first.zone.naam;
      return Antwoord('Er speelt muziek op ${_en([for (final z in bronnen) z.naam])}. Welke moet naar $namen?',
          keuzes: [for (final z in bronnen) Keuze(z.naam, () => _naar(z, waar))]);
    }
    return _naar(bronnen.single, waar);
  }

  Future<Antwoord> _naar(ZoneStaat van, List<Plek> waar) async {
    final samen = waar.length > 1 ? [for (final p in waar) p.id] : const <String>[];
    final zones = {for (final p in waar) p.zone.id: p.zone}.values.toList();
    if (zones.any((z) => z.id == van.id)) {
      // Het speelt al in een van de zones: daar blijft het, en de andere komen erbij.
      if (!van.playing) {
        final a = await _opElk(VasteActie.speel, [van.id]);
        if (!a.gelukt || zones.length == 1) return a;
      } else if (zones.length == 1) {
        return Antwoord.nee('Het speelt al ${_meespelers(van.id, samen).waar}.');
      }
      final s = await _ookIn(van.id, samen);
      return Antwoord(['Speelt verder ${s.waar}.', ...s.mis].join('\n'));
    }
    final open = [for (final z in zones) if (z.online) z];
    if (open.isEmpty) return _onbereikbaar([for (final z in zones) z.naam]);
    if (!van.speeltIets) return Antwoord.nee('Op ${van.naam} speelt niets.');
    final naar = _begintIn(open).id;
    final volgt = d.gekozen() == van.id;
    final fout = await d.verplaats(van.id, naar);
    if (fout != null) return Antwoord.nee(fout);
    if (volgt) d.kies(naar);
    if (samen.isEmpty) return Antwoord('Speelt verder ${_in(naar)}; ${van.naam} stopt.');
    await Future<void>.delayed(d.wacht);
    final s = await _ookIn(naar, samen);
    return Antwoord(['Speelt verder ${s.waar}; ${van.naam} stopt.', ...s.mis].join('\n'));
  }

  static Antwoord _onbereikbaar(List<String> namen) =>
      Antwoord.nee('${_en(namen)} ${namen.length == 1 ? 'is' : 'zijn'} nu niet bereikbaar.');

  Future<Antwoord> _samen(List<Plek> waar) async {
    if (waar.isEmpty) return Antwoord.nee('Welke zones samen? ${_welkeZones()}');
    final zones = <String, ZoneStaat>{for (final p in waar) p.zone.id: p.zone};
    if (zones.length == 1) {
      // "Speel ook in de hal": de hal erbij waar het nu speelt.
      final z = zones.values.single;
      if (waar.length > 1) return const Antwoord.nee('Die spelen al samen.');
      final bronnen = [for (final x in d.zones()) if (x.playing && x.id != z.id) x];
      final nu = _zoneVan(d.gekozen());
      if (nu != null && nu.playing && nu.id != z.id) return _groepeer(nu, waar);
      if (bronnen.isEmpty) {
        return Antwoord.nee(z.playing
            ? 'Er speelt alleen iets ${_in(z.id)}. Zeg erbij waar het nog moet spelen.'
            : 'Er speelt nu nergens iets.');
      }
      if (bronnen.length == 1) return _groepeer(bronnen.single, waar);
      return Antwoord('Er speelt muziek op ${_en([for (final x in bronnen) x.naam])}. Met welke samen?',
          keuzes: [for (final x in bronnen) Keuze(x.naam, () => _groepeer(x, waar))]);
    }
    // Meer zones: wie al speelt, geeft de muziek.
    final speelt = zones.values.where((z) => z.playing).firstOrNull;
    if (speelt != null) return _groepeer(speelt, waar);
    final w = waarSpeeltHet();
    final bron = w.zone == null ? w.vraag.first : _zoneVan(w.zone!);
    if (bron == null || !bron.playing) return _groepeer(zones.values.first, waar);
    final namen = _en([for (final p in waar) p.naam]);
    return Antwoord('Op $namen speelt nu niets. Ook de muziek van ${bron.naam} daar laten spelen?', keuzes: [
      Keuze('Ja, samen met ${bron.naam}', () => _groepeer(bron, waar)),
      Keuze('Nee, alleen $namen', () => _groepeer(zones.values.first, waar)),
    ]);
  }

  Future<Antwoord> _groepeer(ZoneStaat leider, List<Plek> erbij) async {
    final leden = [for (final id in leider.groep) if (id != leider.id) id];
    final nieuw = [for (final p in erbij) if (p.zone.id != leider.id) p];
    if (nieuw.isEmpty) return const Antwoord.nee('Die spelen al samen.');
    for (final p in nieuw) {
      if (!p.zone.online) return Antwoord.nee('${p.naam} is nu niet bereikbaar.');
      if (!p.zone.kanGroeperen) return Antwoord.nee('${p.naam} kan niet samen spelen met een andere zone.');
    }
    if (!leider.kanGroeperen) return Antwoord.nee('${leider.naam} kan niet samen spelen met een andere zone.');
    return _zetGroep(leider, [...leden, for (final p in nieuw) p.id],
        'Spelen nu samen: ${_en([leider.naam, for (final p in nieuw) p.naam])}.');
  }

  Future<Antwoord> _zetGroep(ZoneStaat leider, List<String> leden, String tekst) async {
    final fout = await d.stuur(leider.id, {'cmd': 'groepeer', 'leden': leden});
    if (fout != null) return Antwoord.nee(fout);
    // Een toestel met een speaker geeft de leiding aan die speaker: keek je naar een zone die nu volgt, dan kijk je
    // voortaan naar de leider.
    final nieuweLeider =
        leider.id.startsWith('spk:') ? leider.id : leden.where((id) => id.startsWith('spk:')).firstOrNull ?? leider.id;
    final nu = d.gekozen();
    if (nu != nieuweLeider && (nu == leider.id || leden.contains(nu))) d.kies(nieuweLeider);
    return Antwoord(tekst);
  }

  Future<Antwoord> _los(List<Plek> waar) async {
    if (waar.isEmpty) {
      final groepen = [for (final z in d.zones()) if (z.groep.length > 1) z];
      if (groepen.isEmpty) return const Antwoord.nee('Er spelen geen zones samen.');
      if (groepen.length == 1) return _heftOp(groepen.single);
      return Antwoord('Welke groep?', keuzes: [for (final z in groepen) Keuze(z.naam, () => _heftOp(z))]);
    }
    final uit = <Antwoord>[];
    for (final p in waar) {
      final z = _zoneVan(p.id);
      if (z == null || z.groep.length < 2) {
        uit.add(Antwoord.nee('${p.naam} speelt al alleen.'));
        continue;
      }
      if (p.id == z.id) {
        // "Haal de hal en het kantoor uit elkaar": het kantoor eruit, en dan staat de hal alleen.
        if (waar.any((q) => q.zone.id == z.id && q.id != p.id)) continue;
        return Antwoord(
            '${p.naam} geeft de muziek aan de rest door. De hele groep opheffen? Dan speelt alleen ${p.naam} verder.',
            keuzes: [Keuze('Groep opheffen', () => _heftOp(z))]);
      }
      final rest = [
        for (final id in z.groep)
          if (id != z.id && !waar.any((q) => q.id == id)) id
      ];
      uit.add(await _zetGroep(z, rest, '${p.naam} speelt niet meer mee.'));
    }
    return _bijeen(uit);
  }

  Future<Antwoord> _heftOp(ZoneStaat z) {
    final eigen = z.leden.where((l) => l.id == z.id).firstOrNull?.naam ?? z.naam;
    return _zetGroep(z, const [], 'De groep is opgeheven; $eigen speelt alleen verder.');
  }

  // ── Spelen ───────────────────────────────────────────────────────────────

  Future<Antwoord> _speel(Opdracht o, List<Plek> waar) async {
    if (waar.isEmpty) {
      final w = waarSpeeltHet();
      return w.zone == null ? _waar(w.vraag, (z) => _speelIn(o, z)) : _speelIn(o, w.zone!);
    }
    final open = [for (final p in waar) if (p.zone.id == d.hier() || p.zone.online || p.zone.slaapt) p];
    if (open.isEmpty) return _onbereikbaar([for (final p in waar) p.naam]);
    if (waar.length == 1) return _speelIn(o, open.single.zone.id);
    final zones = {for (final p in open) p.zone.id: p.zone}.values.toList();
    // Iets bij een rij zetten is geen reden om de muziek van een andere zone te stoppen.
    if (zones.length > 1 && (o.actie == OpdrachtActie.hierna || o.actie == OpdrachtActie.achteraan)) {
      return Antwoord('${_en([for (final z in zones) z.naam])} hebben elk hun eigen rij. Bij welke moet het?',
          keuzes: [for (final z in zones) Keuze(z.naam, () => _speelIn(o, z.id))]);
    }
    return _speelIn(o, _begintIn(zones).id, samen: [for (final p in waar) p.id]);
  }

  /// Waar het begint als je meer zones noemt: op een speaker als die erbij is, want die leidt een groep altijd, en
  /// anders op de eerste. Wie niet samen kan spelen, alleen als er niets anders is.
  static ZoneStaat _begintIn(List<ZoneStaat> zones) {
    int rang(ZoneStaat z) => !z.kanGroeperen
        ? 0
        : z.id.startsWith('spk:')
            ? 2
            : 1;
    return zones.reduce((a, b) => rang(b) > rang(a) ? b : a);
  }

  /// Wie van [samen] er nog bij moet in [zone], waar het dan speelt ("op Hal en Kantoor"), en wie niet mee kan.
  ({List<Plek> erbij, String waar, List<String> mis}) _meespelers(String zone, List<String> samen) {
    final leider = _zoneVan(zone);
    if (samen.isEmpty || leider == null) return (erbij: const [], waar: _in(zone), mis: const []);
    final erbij = <Plek>[];
    final spelen = <String>[], mis = <String>[];
    for (final id in samen) {
      final p = plekken.where((x) => x.id == id).firstOrNull;
      if (p == null) {
        mis.add('Een zone die je noemde, is er nu niet.');
      } else if (p.zone.id == leider.id) {
        spelen.add(id);
      } else if (!p.zone.online) {
        mis.add('${p.naam} is nu niet bereikbaar.');
      } else if (!p.zone.kanGroeperen) {
        mis.add('${p.naam} kan niet samen spelen met een andere zone.');
      } else {
        spelen.add(id);
        erbij.add(p);
      }
    }
    // Wie daar al meespeelde, blijft erbij.
    if (leider.leden.length > 1) {
      spelen.addAll([for (final l in leider.leden) if (!spelen.contains(l.id)) l.id]);
    }
    final namen = [for (final id in spelen) id == d.hier() ? 'dit toestel' : _naam(id)];
    return (erbij: erbij, waar: 'op ${_en(namen)}', mis: mis);
  }

  /// Wat nu in [zone] speelt, ook in de rest van [samen]. Tot 18-12-2026 speelde "speel dit in de hal en het kantoor"
  /// alleen in het kantoor.
  ///
  /// Eerst spelen en dan pas samen, niet andersom: zo begint het meteen, hoor je de oude muziek niet nog even in de
  /// andere zone, en speelt het ook als de andere niet mee wil.
  Future<({String waar, List<String> mis})> _ookIn(String zone, List<String> samen) async {
    final m = _meespelers(zone, samen);
    if (m.erbij.isEmpty) return (waar: m.waar, mis: m.mis);
    final a = await _groepeer(_zoneVan(zone)!, m.erbij);
    if (a.gelukt) return (waar: m.waar, mis: m.mis);
    final zonder = [for (final id in samen) if (!m.erbij.any((p) => p.id == id)) id];
    return (
      waar: _meespelers(zone, zonder).waar,
      mis: [...m.mis, 'Samen met ${_en([for (final p in m.erbij) p.naam])} lukte niet: ${a.tekst}'],
    );
  }

  /// Alles wat je laat spelen gaat naar de gekozen zone, zoals een tik in de app: dan kijk je ook naar waar het speelt.
  ///
  /// [samen]: alle plekken die je noemde, als het er meer zijn. Het begint in [zone], de andere komen erbij ([_ookIn]).
  ///
  /// [verbeter]: klopt een naam niet, kijk dan wat je bedoelde (`verbeter_naam.dart`).
  Future<Antwoord> _speelIn(Opdracht o, String zone, {List<String> samen = const [], bool verbeter = true}) async {
    void kies() {
      if (d.gekozen() != zone) d.kies(zone);
    }

    if (o.lijst.isNotEmpty && o.items.isEmpty) {
      return _metLijst(o.lijst, (l) async {
        kies();
        final fout = await l.speel(schud: o.schud);
        if (fout != null) return Antwoord.nee(fout);
        var s = (waar: _in(zone), mis: const <String>[]);
        if (samen.isNotEmpty) {
          // [EigenLijst.speel] wacht niet tot de zone de opdracht heeft.
          await Future<void>.delayed(d.wacht);
          s = await _ookIn(zone, samen);
        }
        return Antwoord(['Speelt ${s.waar}: ${l.naam}${o.schud ? ', door elkaar' : ''}.', ...s.mis].join('\n'));
      });
    }

    final alles = <Track>[];
    final mist = <OpdrachtItem>[];
    var plaat = false, artiest = false;
    OpdrachtItem? bib;
    // Je nieuwste muziek: die staat op volgorde, de rest van je bibliotheek gaat door elkaar.
    var opDag = false;
    for (final i in o.items) {
      switch (i.wat) {
        case OpdrachtWat.dit:
          if (_huidig() case final t?) alles.add(t);
        case OpdrachtWat.bibliotheek:
          bib = i;
          final nieuwste = zoekNieuwste(d.nummers(), d.albums(), i.titel);
          opDag = nieuwste != null;
          final van = nieuwste ?? zoekEigenDeel(d.nummers(), i.titel);
          if (van == null || van.isEmpty) return _geenDeel(i.titel);
          alles.addAll(van);
        case OpdrachtWat.alles:
          artiest = true;
          final van = zoekEigenArtiest(d.nummers(), i.artiest);
          van.isEmpty ? mist.add(i) : alles.addAll(van);
        case OpdrachtWat.album:
          plaat = true;
          final van = zoekEigenPlaat(d.albums(), i);
          van.isEmpty ? mist.add(i) : alles.addAll(van);
        case OpdrachtWat.nummer:
          final v = zoekEigenNummer(d.nummers(), i);
          if (v.mogelijk.isNotEmpty) return _vanWie(v.mogelijk, (t) => _speelIn(_vervang(o, i, t), zone, samen: samen));
          if (v.keuze case final t?) {
            alles.add(t);
            continue;
          }
          // "Speel kerstmuziek", "speel feest": zo heet een lijst van jou.
          if (o.items.length == 1 && i.artiest.isEmpty) {
            if (_lijstDieZoHeet(i.titel) case final l?) {
              return _speelIn(Opdracht(o.actie, lijst: l.naam, schud: o.schud), zone, samen: samen);
            }
          }
          mist.add(i);
      }
    }

    // Een naam die niet klopt (Saber, 31-12-2026: "dan moet de app me kunnen corrigeren"): heb je wat je bedoelde, dan is
    // dat het, met erbij wat er verbeterd is.
    final verbeterd = <String>[];
    final naamVan = <String, String>{};
    var bedoelJe = false;
    final zoekNa = [for (final i in mist) if (i.wat == OpdrachtWat.nummer && i.artiest.isNotEmpty) i];
    if (d.bedoeld case final f? when verbeter && zoekNa.length <= kVerbeterHoogstens) {
      final vermoedens = await Future.wait([for (final i in zoekNa) f(i)]);
      for (final (n, i) in zoekNa.indexed) {
        final v = vermoedens[n];
        ({Track t, String artiest})? eigen(List<CatalogTrackHit> l) {
          for (final h in l) {
            final t = zoekEigenNummer(d.nummers(), OpdrachtItem(artiest: h.artist, titel: h.title, versie: i.versie)).keuze;
            if (t != null) return (t: t, artiest: h.artist);
          }
          return null;
        }

        if (eigen(v.zeker) case final e?) {
          mist.remove(i);
          alles.add(e.t);
          naamVan[e.t.path] = e.artiest;
          verbeterd.add('Je vroeg “${i.titel}” van ${i.artiest}; ik denk dat je dit bedoelt.');
        } else if (v.zeker.isNotEmpty) {
          bedoelJe = o.items.length == 1;
        } else if (o.items.length == 1) {
          if (eigen(v.misschien) case final e?) {
            return Antwoord(
                'De gewone “${i.titel}” vind ik niet bij ${i.artiest}. Bedoel je die van ${e.artiest}? Die heb je.',
                keuzes: [
                  Keuze('Ja, die van ${e.artiest}', () => _speelIn(_vervang(o, i, e.t), zone, samen: samen, verbeter: false)),
                  Keuze('Nee, zoek bij ${i.artiest}', () => _speelIn(o, zone, samen: samen, verbeter: false)),
                ]);
          }
        }
      }
    }

    final halen = [for (final i in mist) if (i.wat == OpdrachtWat.nummer) i];
    final platen = [for (final i in mist) if (i.wat == OpdrachtWat.album) i];
    if (alles.isEmpty) {
      if (halen.isNotEmpty) {
        kies();
        final m = _meespelers(zone, samen);
        // Pas samen als het er is: tot dan speelt elke zone door wat ze speelde.
        Future<String?> daarna() async {
          await Future<void>.delayed(d.wacht);
          final s = await _ookIn(zone, samen);
          return s.mis.isEmpty ? null : s.mis.join(' ');
        }

        final wat = bedoelJe
            ? _bedoelTekst(halen.single, _doel(o.actie), ' ${m.waar}')
            : _haalTekst(halen, _doel(o.actie), ' ${m.waar}');
        return Antwoord([wat, ...m.mis].join('\n'),
            halen: Halen(halen, _doel(o.actie), zone: zone, daarna: m.erbij.isEmpty ? null : daarna),
            keuzes: _haalPlaten(platen));
      }
      if (platen.isNotEmpty) return _platenNiet(platen);
      final wie = mist.firstOrNull?.artiest ?? '';
      if (wie.isEmpty) return const Antwoord.nee('Daar heb je niets van.');
      return Antwoord('Van $wie heb je nog niets. Wil je een radio rond $wie?', gelukt: false, radioVan: wie);
    }
    final gevraagd = alles.length;
    if (d.speelbaar case final kan?) {
      final k = kan(zone, alles);
      if (k.nu.isEmpty) return Antwoord.nee(k.waarom);
      // Eerst kopiëren: [k] kan dezelfde lijst teruggeven.
      final nu = List.of(k.nu);
      alles
        ..clear()
        ..addAll(nu);
    }

    kies();
    final rij = d.rij();
    final erbij = halen.isEmpty
        ? null
        : Halen(halen, o.actie == OpdrachtActie.achteraan ? HaalDoel.achteraan : HaalDoel.hierna, zone: zone);
    final wat = bib == null
        ? _wat(alles, plaat: plaat, artiest: artiest, o: o, naamVan: naamVan)
        : opDag
            ? 'je ${alles.length == 1 ? 'nieuwste nummer' : '${alles.length} nieuwste nummers'}'
            : _watUitBib(alles.length, bib.titel, heel: alles.length == gevraagd);
    final String Function(String waar) tekst;
    if (o.actie == OpdrachtActie.hierna) {
      rij.speelHierna(alles);
      tekst = (waar) => 'Hierna $waar: $wat.';
    } else if (o.actie == OpdrachtActie.achteraan) {
      rij.zetAchteraan(alles);
      tekst = (waar) => 'Achteraan gezet $waar: $wat.';
    } else if ((artiest || (bib != null && !opDag) || o.schud) && alles.length > 1) {
      await rij.shuffleAll(alles);
      tekst = (waar) => 'Speelt $waar: $wat, door elkaar.';
    } else if (plaat || opDag) {
      await rij.playQueue(alles, 0);
      tekst = (waar) => 'Speelt $waar: $wat.';
    } else {
      // Losse nummers: het eerste nu, en de rest van je rij blijft staan.
      await rij.speelNuMetRest(alles.first);
      if (alles.length > 1) rij.speelHierna(alles.sublist(1));
      tekst = (waar) => 'Speelt $waar: $wat.';
    }
    final u = _uitgang(zone);
    try {
      final a = await _na(u, '');
      if (!a.gelukt) return a;
      final s = await _ookIn(zone, samen);
      return Antwoord(
          [
            tekst(s.waar),
            ...verbeterd,
            if (erbij != null) _haalTekst(erbij.items, erbij.doel, ' ${s.waar}'),
            for (final i in platen) '${_plaatNaam(i)} heb je niet.',
            ...s.mis,
          ].join('\n'),
          halen: erbij,
          keuzes: _haalPlaten(platen));
    } finally {
      u.klaar?.call();
    }
  }

  /// Wat er gebeurt met nummers die je niet hebt.
  static String _haalTekst(List<OpdrachtItem> l, HaalDoel doel, String waar, {String lijst = ''}) {
    final een = l.length == 1;
    final het = een ? 'het' : 'ze';
    final begin = een ? 'Dat nummer heb je nog niet: ik haal het.' : '${l.length} nummers heb je nog niet: ik haal ze.';
    final is_ = een ? 'het er is' : 'ze er zijn';
    return switch (doel) {
      HaalDoel.nu => '$begin ${een ? 'Het speelt' : 'Ze spelen'}$waar zodra $is_, en ${een ? 'staat' : 'staan'} op '
          'proef: met “Houden” ${een ? 'blijft het' : 'blijven ze'}.',
      HaalDoel.hierna => '$begin ${een ? 'Het komt' : 'Ze komen'} hierna$waar, op proef.',
      HaalDoel.achteraan => '$begin Daarna ${een ? 'komt' : 'komen'} $het achteraan$waar, op proef.',
      HaalDoel.lijst => '$begin Daarna ${een ? 'komt' : 'komen'} $het in $lijst.',
      HaalDoel.bewaar => begin,
    };
  }

  /// Wat je zei vindt de app niet, maar iets wat erop lijkt wel: de keuzes staan eronder (`OpdrachtWerk`).
  static String _bedoelTekst(OpdrachtItem i, HaalDoel doel, String waar) =>
      '“${i.titel}” van ${i.artiest} vind ik niet. Bedoel je een van deze? '
      '${switch (doel) {
        HaalDoel.hierna => 'Dat nummer komt dan hierna$waar.',
        HaalDoel.achteraan => 'Dat nummer komt dan achteraan$waar.',
        _ => 'Dat nummer speelt dan$waar zodra het er is.',
      }}';

  static String _plaatNaam(OpdrachtItem i) => [
        i.titel.isEmpty ? 'De nieuwste plaat' : '“${i.titel}”',
        if (i.artiest.isNotEmpty) 'van ${i.artiest}',
      ].join(' ');

  /// Een hele plaat haalt de app pas als je ja zegt: dat zijn al gauw twaalf downloads.
  static List<Keuze> _haalPlaten(List<OpdrachtItem> platen) => [
        for (final i in platen)
          if (i.titel.isNotEmpty)
            Keuze('Haal “${i.titel}”', () async => Antwoord('', halen: Halen([i], HaalDoel.bewaar)))
      ];

  static Antwoord _platenNiet(List<OpdrachtItem> platen) {
    final kan = _haalPlaten(platen);
    final vraag = kan.isEmpty ? '' : ' Zal ik ${platen.length == 1 ? 'die plaat' : 'ze'} halen?';
    return Antwoord.nee('${[for (final i in platen) _plaatNaam(i)].join(' en ')} heb je niet.$vraag', keuzes: kan);
  }

  static HaalDoel _doel(OpdrachtActie a) => switch (a) {
        OpdrachtActie.hierna => HaalDoel.hierna,
        OpdrachtActie.achteraan => HaalDoel.achteraan,
        OpdrachtActie.lijst => HaalDoel.lijst,
        _ => HaalDoel.nu,
      };

  static Antwoord _vanWie(List<Track> l, Future<Antwoord> Function(Track t) doe) => Antwoord('Van wie?',
      keuzes: [for (final t in l.take(6)) Keuze('${t.artist} — ${t.title}', () => doe(t))]);

  /// Je koos [t] bij "Van wie?": dezelfde opdracht, met die artiest.
  static Opdracht _vervang(Opdracht o, OpdrachtItem i, Track t) => Opdracht(o.actie,
      items: [
        for (final x in o.items)
          identical(x, i) ? OpdrachtItem(wat: i.wat, artiest: t.artist, titel: i.titel, versie: i.versie) : x
      ],
      lijst: o.lijst,
      schud: o.schud);

  static String _wat(List<Track> l,
      {required bool plaat, required bool artiest, required Opdracht o, Map<String, String> naamVan = const {}}) {
    if (o.items.length == 1 && plaat) return '${l.first.album} van ${l.first.artist}';
    if (o.items.length == 1 && artiest) {
      return '${l.length} ${l.length == 1 ? 'nummer' : 'nummers'} van ${o.items.single.artiest}';
    }
    return l.length <= 3
        ? _en([for (final t in l) naamVan[t.path] == null ? _nummer(t) : '${t.title} van ${naamVan[t.path]}'])
        : '${l.length} nummers';
  }

  /// "Je hele bibliotheek", "41 nummers jazz uit je bibliotheek".
  static String _watUitBib(int n, String deel, {required bool heel}) => deel.isEmpty && heel
      ? 'je hele bibliotheek'
      : '$n ${n == 1 ? 'nummer' : 'nummers'}${deel.isEmpty ? '' : ' $deel'} uit je bibliotheek';

  static Antwoord _geenDeel(String deel) => deel.isEmpty
      ? const Antwoord.nee('Er staat nog niets in je bibliotheek.')
      : Antwoord.nee('Bij “$deel” vind ik niets in je bibliotheek. Zoeken kan op een genre, een jaar of een tijdvak.',
          alsRadio: true);

  // ── Lijsten ──────────────────────────────────────────────────────────────

  /// Het nummer dat nu speelt, waar dat ook is. Speelt er op meer plaatsen iets, dan waar je naar kijkt.
  ({Track track, String zone})? nuSpeelt() {
    final zone = waarSpeeltHet().zone ?? d.gekozen();
    final u = _uitgang(zone);
    final t = u.bron.current;
    u.klaar?.call();
    return t == null ? null : (track: t, zone: zone);
  }

  Track? _huidig() => nuSpeelt()?.track;

  /// De lijsten die je met [naam] kan bedoelen: op hun eigen naam, en anders zoals je ze ook noemt.
  List<EigenLijst> _lijsten(String naam) {
    final l = d.lijsten();
    final raak = zoekLijst(naam, [for (final x in l) x.naam]);
    if (raak.isNotEmpty) return [for (final i in raak) l[i]];
    return [for (final x in l) if (zoekLijst(naam, x.ook).isNotEmpty) x];
  }

  EigenLijst? _lijstDieZoHeet(String naam) {
    final raak = _lijsten(naam);
    return raak.length == 1 ? raak.single : null;
  }

  Future<Antwoord> _metLijst(String naam, Future<Antwoord> Function(EigenLijst l) doe, {Keuze? nieuw}) async {
    final raak = _lijsten(naam);
    if (raak.length == 1) return doe(raak.single);
    if (raak.isEmpty) return Antwoord.nee('Je hebt geen lijst of verzameling “$naam”.', keuzes: [?nieuw]);
    return Antwoord('Welke bedoel je?', keuzes: [for (final l in raak.take(6)) Keuze(l.naam, () => doe(l))]);
  }

  Future<Antwoord> _inLijst(Opdracht o) async {
    final nummers = <Track>[];
    final mist = <OpdrachtItem>[];
    for (final i in o.items) {
      switch (i.wat) {
        case OpdrachtWat.dit:
          final t = _huidig();
          if (t == null) return const Antwoord.nee('Er speelt nu niets om in een lijst te zetten.');
          nummers.add(t);
        case OpdrachtWat.alles:
          nummers.addAll(zoekEigenArtiest(d.nummers(), i.artiest));
        case OpdrachtWat.bibliotheek:
          // Duizenden nummers in een lijst krijg je er niet zomaar weer uit.
          if (i.titel.isEmpty) return const Antwoord.nee('Je hele bibliotheek in een lijst zetten doe ik niet.');
          final van = zoekNieuwste(d.nummers(), d.albums(), i.titel) ?? zoekEigenDeel(d.nummers(), i.titel);
          if (van == null || van.isEmpty) return Antwoord.nee(_geenDeel(i.titel).tekst);
          nummers.addAll(van);
        case OpdrachtWat.album:
          final l = zoekEigenPlaat(d.albums(), i);
          l.isEmpty ? mist.add(i) : nummers.addAll(l);
        case OpdrachtWat.nummer:
          final v = zoekEigenNummer(d.nummers(), i);
          if (v.mogelijk.isNotEmpty) return _vanWie(v.mogelijk, (t) => _inLijst(_vervang(o, i, t)));
          v.keuze == null ? mist.add(i) : nummers.add(v.keuze!);
      }
    }
    if (nummers.isEmpty && mist.isEmpty) return const Antwoord.nee('Daar heb je niets van.');
    final halen = [for (final i in mist) if (i.wat == OpdrachtWat.nummer) i];
    final platen = [for (final i in mist) if (i.wat == OpdrachtWat.album) i];
    if (nummers.isEmpty && halen.isEmpty) return _platenNiet(platen);
    final wat = nummers.length <= 3 ? _en([for (final t in nummers) _nummer(t)]) : '${nummers.length} nummers';
    return _metLijst(o.lijst, (l) async {
      if (nummers.isNotEmpty) {
        final fout = await l.zetIn(nummers);
        if (fout != null) return Antwoord.nee(fout);
      }
      return Antwoord(
          [
            if (nummers.isNotEmpty) '$wat ${nummers.length == 1 ? 'staat' : 'staan'} nu in ${l.naam}.',
            if (halen.isNotEmpty) _haalTekst(halen, HaalDoel.lijst, '', lijst: l.naam),
            for (final i in platen) '${_plaatNaam(i)} heb je niet.',
          ].join('\n'),
          halen: halen.isEmpty ? null : Halen(halen, HaalDoel.lijst, lijst: l),
          keuzes: _haalPlaten(platen));
    },
        nieuw: nummers.isEmpty
            ? null
            : Keuze('Maak de lijst “${o.lijst}”', () async {
                final fout = await d.maakLijst(o.lijst, nummers);
                return fout == null ? Antwoord('Gemaakt: ${o.lijst}, met $wat.') : Antwoord.nee(fout);
              }));
  }

  // ── Tekst ────────────────────────────────────────────────────────────────

  static String _nummer(Track t) => '${t.title} van ${t.artist}';

  static String _en(List<String> l) =>
      l.length < 2 ? l.join() : '${l.sublist(0, l.length - 1).join(', ')} en ${l.last}';
}
