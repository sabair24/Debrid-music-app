/// Zoekt het boekje bij een album en maakt er bladzijden van.
///
/// Is er een officieel digitaal boekje, dan dat: daar blijft elke letter leesbaar (Saber, 01-01-2027). Anders de scans van de cd.
/// Eerst je eigen persing. Heeft die geen heel boekje, dan de persing met de meeste bladzijden en dezelfde hoes. Bestaat hetzelfde
/// boekje ergens scherper, dan dat: van wie de cd helemaal inscande (ingescand.dart) of van een andere persing (Saber,
/// 02-01-2027: "altijd de beste kwaliteit die er bestaat"). Als laatste Discogs: daar is een scan hoogstens 600 punten breed.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../voorrang.dart';
import 'boekje.dart';
import 'knippen.dart';
import 'paren.dart';
import 'pdf.dart';

/// [groep]: het album waar ze een uitgave van is.
typedef Persing = ({String id, bool eigen, int aantal, String groep});

/// Eén scan op drie maten: een kleine om te kijken, 1200 punten, en zoals hij opgestuurd is.
typedef ScanAdres = ({String klein, String gewoon, String vol, ScanSoort soort});

/// Een digitaal boekje bij uitgave [id]. [voor] is de hoes van die uitgave, leeg als die er niet bij staat.
typedef DigitaalBoekje = ({String id, String pdf, String voor});

/// Een cd die iemand helemaal inscande. Niet [zeker]: de artiest heet er anders, en dan beslist de hoes.
typedef Inscan = ({String id, bool zeker});

/// En zo hoog om te zien wat het is.
const _kijkHoog = 500;

/// Waar de scans vandaan komen. Alles hier gooit [BoekjeStoring] als de bron niet antwoordde, en geeft leeg of null als het er
/// niet is.
abstract interface class BoekjeBron {
  /// De persingen op cd: die van jou eerst, dan die met de meeste scans.
  Future<List<Persing>> persingen(BoekjeVraag v);

  /// De digitale boekjes bij deze plaat.
  Future<List<DigitaalBoekje>> digitaal(BoekjeVraag v);
  Future<List<ScanAdres>> scans(String persing);

  /// De uitgave bij dit album. Niet [jouw]: de titel of de artiest is een andere, en dan beslist de hoes.
  Future<({String id, List<ScanAdres> scans, bool jouw})?> discogs(BoekjeVraag v);

  /// De andere cd's van dezelfde plaat bij Discogs, zonder [niet].
  Future<List<String>> discogsAndere(BoekjeVraag v, String? niet);
  Future<List<ScanAdres>> discogsScans(String id);

  /// Wie scande deze cd helemaal in?
  Future<List<Inscan>> inscans(BoekjeVraag v);
  Future<List<ScanAdres>> inscan(String id);
  Future<Uint8List?> haal(String url);

  /// Hoe groot die scan is, zonder hem op te halen. Null als dat niet te zien is.
  Future<({int w, int h})?> maat(String url);
}

/// Je eigen boekje is heel vanaf zoveel bladzijden: dan wordt er niet verder gekeken.
const _heelBoekje = 8;

/// Hoeveel andere persingen er hoogstens bekeken worden.
const _anderePersingen = 4;

/// En hoeveel om te zien of jouw hoes bij dat album hoort.
const _voorkantenNakijken = 8;

/// En bij Discogs: daar kost elke persing een vraag uit een budget van zestig per minuut.
const _andereBijDiscogs = 3;

/// En van de mappen met een ingescande cd.
const _anderInscans = 3;

/// Hoger is een scan bij Discogs nooit.
const _hoogsteBijDiscogs = 600;

/// Bij Discogs staat niet bij wat een scan is. Vanaf zoveel losse vierkante scans is het vrijwel zeker een boekje.
const _minstensBijDiscogs = 6;

/// Van zo lang geleden mag een lijst met scans zijn als er niets in stond.
const _oudeLijst = Duration(days: 30);

/// De voorkant van dezelfde plaat bij twee persingen.
const kZelfdeHoes = .75;

/// Hoe hard er op een boekje gewacht wordt. Kan onderweg alleen meer worden.
class Haast {
  Haast({this.kijkt = false, bool leest = false}) {
    if (leest) this.leest();
  }

  /// Er staat een knop in beeld: eerst alles in het klein, dan ligt er iets als je erop drukt.
  final bool kijkt;
  final _open = Completer<void>();

  /// Iemand heeft het boekje open.
  bool get nu => _open.isCompleted;
  Future<void> get straks => _open.future;
  void leest() {
    if (!nu) _open.complete();
  }
}

class BoekjeMaker {
  BoekjeMaker({required this.bron, required this.knip, this.pdf, this.origineel = true, this.hoog = kBesteHoogte, this.log});

  final BoekjeBron bron;
  final Knipper knip;

  /// Null als dit toestel geen pdf kan lezen.
  final PdfLezer? pdf;

  /// De laatste pdf: eerst om te kijken, dan om te bewaren.
  ({String url, Uint8List data})? _pdf;

  /// Deze lukten op volle grootte niet. Tot de app opnieuw start is er dan geen digitaal boekje.
  final _kapot = <String>{};

  /// Uit het origineel, dat al gauw 3 MB is. Een toestel neemt de kopie van 1200, en neemt genoegen met wat te lezen is.
  final bool origineel;
  final int hoog;

  /// Zoveel scans tegelijk als je erop wacht, en zoveel op de achtergrond: dan blijft er lijn over voor je muziek.
  static const _snel = 6, _rustig = 2;
  final void Function(String)? log;

  /// Maakt het boekje in [map], of gaat verder waar een vorige keer ophield. [opStand] krijgt elke nieuwe stand: eerst hoeveel
  /// bladzijden het er worden, dan telkens als er een bij komt. Zonder [haast] wacht er niemand op.
  Future<Boekje> maak(BoekjeVraag v, Directory map, {void Function(Boekje)? opStand, Haast? haast}) async {
    var b = await Boekje.lees(map);
    if (b != null && b.klaar && !b.verlopen(DateTime.now())) return b;
    if (b == null || b.klaar) {
      b = await _kies(v, snel: haast != null && (haast.kijkt || haast.nu));
      if (b.bestaat) await _ruim(map);
      await b.schrijf(map);
      log?.call(
        '${v.artiest} – ${v.album}: ${b.bestaat ? '${b.bladen.length} bladzijden van ${b.bron}' : 'geen boekje'}',
      );
    }
    opStand?.call(b);
    return b.klaar ? b : _haal(b, v, map, opStand, haast ?? Haast());
  }

  /// Stelt het boekje opnieuw samen in [map], omdat [oud] van vóór een nieuwe regel is. Wat daar al van op schijf staat, wordt
  /// niet nog eens gehaald.
  /// [met]: wat [digitaal] of [kies] al vond. [vers]: wat er ligt is te klein, haal alles opnieuw.
  Future<Boekje> opnieuw(BoekjeVraag v, Directory map,
      {required Boekje oud, required Directory oudMap, Boekje? met, bool vers = false}) async {
    if (await map.exists()) await map.delete(recursive: true);
    var b = met ?? await _kies(v);
    if (!b.bestaat) return b;
    await map.create(recursive: true);
    final al = <int>{};
    for (final (i, h) in b.bladen.indexed) {
      final j = h == null ? -1 : oud.bladen.indexOf(h);
      if (vers || j < 0 || !oud.er.contains(j)) continue;
      await Boekje.blad(oudMap, j).copy(Boekje.blad(map, i).path);
      al.add(i);
    }
    b = b.met(er: al, scherp: al);
    await b.schrijf(map);
    log?.call('${v.artiest} – ${v.album}: opnieuw samengesteld, ${oud.bladen.length} bladzijden werden er ${b.bladen.length}');
    return _haal(b, v, map, null, Haast());
  }

  /// Het beste boekje dat er nu bestaat, nog zonder bladzijden op schijf. [Boekje.hoog] zegt hoe scherp het is.
  Future<Boekje> kies(BoekjeVraag v) => _kies(v);

  /// Zoekt met wat er al bewaard is. Vindt dat geen heel boekje en leunde het op een oud antwoord, dan één keer vers.
  /// [snel]: er wacht iemand. Is het te lezen, dan is dat nu goed genoeg, en zoekt de pc later het scherpste.
  Future<Boekje> _kies(BoekjeVraag v, {bool snel = false}) async {
    final eerst = Versheid(_oudeLijst);
    final b = await eerst.run(() => _zoek(v, snel: snel));
    if (!eerst.oud || b.bladen.length >= _heelBoekje) return b;
    try {
      final vers = await Versheid(_oudeLijst, vers: true).run(() => _zoek(v, snel: snel));
      return vers.bladen.length > b.bladen.length ? vers : b;
    } on BoekjeStoring {
      if (b.bestaat) return b;
      rethrow;
    }
  }

  /// Het digitale boekje van deze plaat, nog zonder bladzijden op schijf. Null als het er niet is, of een andere hoes heeft.
  Future<Boekje?> digitaal(BoekjeVraag v) async {
    if (pdf == null) return null;
    final mijn = v.hoes == null ? const <List<int>>[] : await hoesStukken(v.hoes!);
    for (final d in await bron.digitaal(v)) {
      final b = _kapot.contains(d.pdf) ? null : await _bekijkPdf(d, v, mijn);
      if (b != null) return b;
    }
    return null;
  }

  Future<Boekje?> _bekijkPdf(DigitaalBoekje d, BoekjeVraag v, List<List<int>> mijn) async {
    if (mijn.isNotEmpty && d.voor.isNotEmpty) {
      final voor = await bron.haal(d.voor);
      if (voor != null && lijktHoes(await hoesStukken(voor), mijn) < kZelfdeHoes) return null;
    }
    return _uitPdf(d.pdf, _kijkHoog, (platen) async {
      if (platen == null) return null;
      final beelden = [for (final f in platen) await f.readAsBytes()];
      final maten = [for (final k in await bekijkScans(beelden)) k == null || k.h == 0 ? 0.0 : k.w / k.h];
      final breedEerst = maten.first > _omslagVanaf;
      bool mijnHoes(List<List<int>> x) => mijn.isNotEmpty && lijktHoes(x, mijn) >= kZelfdeHoes;
      final omslag = breedEerst && mijnHoes(await hoesStukken(beelden.first, rechts: true));
      if (mijn.isNotEmpty && d.voor.isEmpty && !omslag && !mijnHoes(await hoesStukken(beelden.first))) return null;
      final l = digitaalSamen(maten, omslag: omslag, hoes: v.hoes != null);
      final breed = [for (final p in l) if (p != null && p.scan != kHoesScan) maten[p.scan] / (p.helft == Helft.heel ? 1 : 2)]..sort();
      if (breed.length < kMinsteBladzijden) return null;
      final nu = DateTime.now();
      return Boekje(
        bladen: [
          for (final p in l)
            if (p == null)
              null
            else if (p.scan == kHoesScan)
              (vol: '', gewoon: '', helft: Helft.heel)
            else
              (vol: '${d.pdf}#${p.scan}', gewoon: '${d.pdf}#${p.scan}', helft: p.helft),
        ],
        breed: breed[breed.length ~/ 2],
        bron: 'pdf:${d.id}',
        klaar: false,
        gekeken: nu,
        versie: nu.millisecondsSinceEpoch,
        hoog: kBesteHoogte,
      );
    });
  }

  /// Een eerste plaat die breder is dan dit kan de opengevouwen omslag zijn.
  static const _omslagVanaf = 1.3;

  /// Laat [werk] los op de platen van een pdf, en ruimt ze daarna op. Ze zijn er niet als hij niet te halen of te lezen is.
  Future<T> _uitPdf<T>(String url, int hoog, Future<T> Function(List<File>? platen) werk) async {
    if (_pdf?.url != url) {
      _pdf = null;
      final data = await bron.haal(url);
      if (data != null) _pdf = (url: url, data: data);
    }
    final data = _pdf?.data;
    if (data == null) return werk(null);
    final tijdelijk = await Directory.systemTemp.createTemp('boekje_pdf');
    try {
      return await werk(await pdf!(data, tijdelijk, hoog));
    } finally {
      try {
        await tijdelijk.delete(recursive: true);
      } on FileSystemException {
        // Windows houdt hem soms nog even vast; het is een tijdelijke map.
      }
    }
  }

  /// Zet de bladzijden van een digitaal boekje in [map].
  Future<Boekje> _haalPdf(Boekje b, BoekjeVraag v, Directory map, void Function(Boekje)? opStand) async {
    final url = b.bladen.nonNulls.map((h) => h.vol).firstWhere((u) => u.isNotEmpty).split('#').first;
    final klaar = pdf == null
        ? null
        : await _uitPdf(url, kBesteHoogte, (platen) async {
            if (platen == null) return null;
            final perPlaat = <String, List<int>>{};
            for (final (i, h) in b.bladen.indexed) {
              if (h != null && !b.er.contains(i)) (perPlaat[h.vol] ??= []).add(i);
            }
            var nu = b;
            for (final MapEntry(key: vol, value: nrs) in perPlaat.entries) {
              final nr = vol.isEmpty ? -1 : int.parse(vol.split('#').last);
              final data = nr < 0 ? v.hoes : await platen.elementAtOrNull(nr)?.readAsBytes();
              final naar = {for (final i in nrs) b.bladen[i]!.helft: Boekje.blad(map, i)};
              if (data == null || await knip(data, naar, kBesteHoogte) == null) return null;
              nu = nu.met(er: {...nu.er, ...nrs}, scherp: {...nu.scherp, ...nrs});
              opStand?.call(nu);
            }
            return nu.met(klaar: true);
          });
    _pdf = null;
    if (klaar == null) {
      _kapot.add(url);
      await _ruim(map);
      throw const BoekjeStoring('pdf');
    }
    await klaar.schrijf(map);
    opStand?.call(klaar);
    return klaar;
  }

  /// Scande iemand deze cd helemaal in? Kost niets: het staat op een lijst die de app een maand bewaart.
  Future<bool> opInscanLijst(BoekjeVraag v) async => (await _mappen(v)).isNotEmpty;

  /// Zonder hoes om te vergelijken telt alleen precies dezelfde artiest.
  Future<List<String>> _mappen(BoekjeVraag v) async =>
      [for (final i in await bron.inscans(v)) if (i.zeker || v.hoes != null) i.id].take(_anderInscans).toList();

  /// Het boekje van wie de cd inscande. Null als er geen is met jouw hoes en minstens [minstens] bladzijden.
  Future<_Keuze?> _vanInscan(BoekjeVraag v, Kijk? hoes, int minstens, void Function(BoekjeStoring) stoort) async {
    _Keuze? beste;
    try {
      final mijn = v.hoes == null ? const <List<int>>[] : await hoesStukken(v.hoes!);
      for (final id in await _mappen(v)) {
        try {
          final k = await _weeg('ia:$id', await bron.inscan(id), hoes, hoesBeeld: v.hoes);
          if (k == null || k.s.echt < minstens || mijn.isNotEmpty && lijktHoes(k.voor, mijn) < kZelfdeHoes) continue;
          if (k.s.echt > (beste?.s.echt ?? 0)) beste = k;
        } on BoekjeStoring catch (e) {
          stoort(e);
        }
      }
    } on BoekjeStoring catch (e) {
      stoort(e);
    }
    return beste;
  }

  String _adresVan(List<ScanAdres> scans, Bladzijde p) => origineel ? scans[p.scan].vol : scans[p.scan].gewoon;

  /// Hoe hoog de bladzijden worden, afgelezen aan de middelste. Null als dat niet te zien is. Wat je hebt geldt dan als scherp;
  /// wat ervoor in de plaats wil, moet het bewijzen.
  Future<int?> _hoogte(_Keuze k) async {
    final l = [for (final p in k.s.bladzijden) if (p != null && p.scan != kHoesScan) p];
    final m = await bron.maat(_adresVan(k.scans, l[l.length ~/ 2]));
    return m == null ? null : math.min(m.h, kBesteHoogte);
  }

  /// [nu] is heel, maar maar [hoogte] punten hoog. Is er een persing met hetzelfde boekje, maar scherper?
  /// Wat een andere voorkant heeft, komt in [andereHoes].
  Future<(_Keuze, int)> _scherper(BoekjeVraag v, _Keuze nu, int hoogte, List<Persing> persingen, Kijk? hoes, int genoeg,
      List<({_Keuze k, String groep})> andereHoes, void Function(BoekjeStoring) stoort) async {
    final maten = [nu.voor, if (v.hoes != null) await hoesStukken(v.hoes!)].where((m) => m.isNotEmpty).toList();
    final minstens = minstensBladzijden(nu.s.echt, hoogte);
    var beste = nu, hoogst = hoogte;
    Future<void> weeg(_Keuze? k, [String groep = '']) async {
      if (k == null || k.s.echt < minstens) return;
      if (maten.every((m) => lijktHoes(k.voor, m) < kZelfdeHoes)) {
        if (groep.isNotEmpty && k.voor.isNotEmpty && andereHoes.every((x) => x.k.naam != k.naam)) andereHoes.add((k: k, groep: groep));
        return;
      }
      final h = await _hoogte(k);
      if (h == null) stoort(const BoekjeStoring('maat'));
      if (h != null && h >= hoogst * kScheeltEcht) (beste, hoogst) = (k, h);
    }

    for (final p in persingen.where((p) => 'mb:${p.id}' != nu.naam && p.aantal >= 3).take(_anderePersingen)) {
      try {
        await weeg(await _weeg('mb:${p.id}', await bron.scans(p.id), hoes, hoesBeeld: v.hoes), p.groep);
      } on BoekjeStoring catch (e) {
        stoort(e);
      }
      if (hoogst >= genoeg) return (beste, hoogst);
    }
    if (hoogst * kScheeltEcht > _hoogsteBijDiscogs) return (beste, hoogst);
    try {
      final d = await _bijDiscogs(v, hoes, stoort);
      if (d != null && d.s.echt >= _minstensBijDiscogs) await weeg(d);
    } on BoekjeStoring catch (e) {
      stoort(e);
    }
    return (beste, hoogst);
  }

  int get _streef => origineel ? kHoogGenoeg : kKleineBladzijde;

  Future<Boekje> _zoek(BoekjeVraag v, {bool snel = false}) async {
    BoekjeStoring? storing;
    try {
      if (await digitaal(v) case final d?) return snel ? d.met(regel: kSamenRegel) : await ofDeScan(v, d);
    } on BoekjeStoring catch (e) {
      storing = e;
    }
    return _zoekScan(v, snel: snel, storing: storing);
  }

  /// Het digitale boekje [d], of de scans van de cd als daar duidelijk meer in staat ([scanIsVoller]).
  Future<Boekje> ofDeScan(BoekjeVraag v, Boekje d) async {
    try {
      final s = await _zoekScan(v);
      return scanIsVoller(s.bladen.nonNulls.length, s.hoog, d) ? s : d.met(regel: s.regel);
    } on BoekjeStoring {
      return d.met(regel: kSamenRegel);
    }
  }

  /// Het beste boekje uit de scans. Eén bron die niet antwoordt houdt de andere niet tegen. Is er dan toch niets, dan is het geen
  /// "geen boekje". Met [storing] zweeg het archief al over een digitaal boekje.
  Future<Boekje> _zoekScan(BoekjeVraag v, {bool snel = false, BoekjeStoring? storing}) async {
    final nu = DateTime.now();
    // Zweeg er iemand die een beter boekje kan hebben, dan kijkt de pc dit later nog eens na.
    var regel = storing == null ? kBoekjeRegel : kSamenRegel;
    void stoort(BoekjeStoring e) {
      storing = e;
      regel = kSamenRegel;
    }

    final hoes = v.hoes == null ? null : (await bekijkScans([v.hoes])).single;
    // Zwijgt MusicBrainz, dan alleen wat iemand inscande: dat is hoe dan ook scherp en heel. De rest wacht.
    var persingen = const <Persing>[];
    BoekjeStoring? stil;
    try {
      persingen = await bron.persingen(v);
    } on BoekjeStoring catch (e) {
      stil = e;
      stoort(e);
    }
    _Keuze? beste;
    final andereHoes = <({_Keuze k, String groep})>[];
    Future<_Keuze?> weeg(Persing p) async {
      try {
        return await _weeg('mb:${p.id}', await bron.scans(p.id), hoes, hoesBeeld: v.hoes);
      } on BoekjeStoring catch (e) {
        storing = e;
        return null;
      }
    }

    for (final p in persingen.where((p) => p.eigen)) {
      final k = await weeg(p);
      if (k != null && (beste == null || k.s.echt > beste.s.echt)) beste = k;
    }
    if (beste == null || beste.s.echt < _heelBoekje) {
      // De voorkant bij je eigen persing kan een andere zijn dan je hoes: een sticker, een kartonnen huls.
      final maten = [?beste?.voor, if (v.hoes != null) await hoesStukken(v.hoes!)].where((m) => m.isNotEmpty).toList();
      for (final p in persingen.where((p) => !p.eigen && p.aantal >= 3).take(_anderePersingen)) {
        final k = await weeg(p);
        if (k == null) continue;
        // Zonder voorkant bij de scans is er niets te vergelijken.
        final anders = k.voor.isNotEmpty && maten.isNotEmpty && maten.every((m) => lijktHoes(k.voor, m) < kZelfdeHoes);
        if (anders) {
          if (p.groep.isNotEmpty && k.s.echt >= _heelBoekje) andereHoes.add((k: k, groep: p.groep));
          continue;
        }
        if (k.s.echt > (beste?.s.echt ?? 0)) beste = k;
      }
    }
    if (beste != null && beste.s.echt < kMinsteBladzijden) beste = null;
    var hoogte = beste == null ? 0 : await _hoogte(beste) ?? kBesteHoogte;
    final genoeg = snel ? kKleineBladzijde : _streef;
    if (hoogte < genoeg) {
      final minstens = math.max(kMinsteBladzijden, minstensBladzijden(beste?.s.echt ?? 0, hoogte));
      final k = await _vanInscan(v, hoes, minstens, stoort);
      if (k != null) {
        final h = await _hoogte(k);
        if (h == null) stoort(const BoekjeStoring('maat'));
        if (beste == null || (h ?? 0) >= hoogte * kScheeltEcht) (beste, hoogte) = (k, h ?? kBesteHoogte);
      }
      if (beste != null && hoogte < genoeg) {
        (beste, hoogte) = await _scherper(v, beste, hoogte, persingen, hoes, genoeg, andereHoes, stoort);
      }
    }
    if (snel && beste != null && hoogte < _streef) regel = kSamenRegel;
    if (beste == null && stil != null) throw stil;
    if (beste == null) {
      final k = await _bijDiscogs(v, hoes, (e) => storing = e);
      beste = k != null && k.s.echt >= _minstensBijDiscogs ? k : null;
      if (beste != null) hoogte = await _hoogte(beste) ?? kBesteHoogte;
    }
    if (beste == null || hoogte < kKleineBladzijde) {
      final k = await _metAndereHoes(v, andereHoes, persingen, beste?.s.echt ?? 0, hoogte, stoort);
      if (k != null) (beste, hoogte) = k;
    }
    if (beste == null && storing != null) throw storing!;
    if (beste == null) return Boekje.geen(nu);
    final scans = beste.scans;
    return Boekje(
      bladen: [
        for (final p in beste.s.bladzijden)
          if (p == null)
            null
          else if (p.scan == kHoesScan)
            (vol: '', gewoon: '', helft: Helft.heel)
          else
            (
              vol: _adresVan(scans, p),
              gewoon: scans[p.scan].gewoon,
              helft: p.helft,
            ),
      ],
      breed: beste.breed,
      bron: beste.naam,
      klaar: false,
      gekeken: nu,
      versie: nu.millisecondsSinceEpoch,
      regel: regel,
      hoog: hoogte,
    );
  }

  /// Het boekje van een andere uitgave van hetzelfde album, met jouw hoes voorop.
  ///
  /// MAYHEM van Lady Gaga (02-01-2027): van de gekleurde hoes is één bladzijde gescand, van de gewone het hele boekje. Dat het
  /// hetzelfde album is, moet je hoes bewijzen: ze staat bij een uitgave ervan.
  Future<(_Keuze, int)?> _metAndereHoes(BoekjeVraag v, List<({_Keuze k, String groep})> kans, List<Persing> persingen, int nu,
      int hoogte, void Function(BoekjeStoring) stoort) async {
    if (kans.isEmpty || v.hoes == null) return null;
    final mijn = await hoesStukken(v.hoes!), bewezen = <String, bool>{};
    for (final (:k, :groep) in kans..sort((a, b) => b.k.s.echt.compareTo(a.k.s.echt))) {
      if (k.s.echt < minstensBladzijden(nu, hoogte)) return null;
      if (!(bewezen[groep] ??= await _jouwHoesErbij(mijn, persingen.where((p) => p.groep == groep), stoort))) continue;
      final h = await _hoogte(k) ?? (nu == 0 ? kBesteHoogte : 0);
      if (nu > 0 && (h < kKleineBladzijde || h < hoogte * kScheeltEcht)) continue;
      final s = Samenstelling([(scan: kHoesScan, helft: Helft.heel), ...k.s.bladzijden.skip(1)], k.s.weg, k.s.gaten);
      return ((naam: k.naam, scans: k.scans, s: s, voor: k.voor, breed: k.breed), h);
    }
    return null;
  }

  Future<bool> _jouwHoesErbij(List<List<int>> mijn, Iterable<Persing> persingen, void Function(BoekjeStoring) stoort) async {
    for (final p in persingen.where((p) => p.aantal > 0).take(_voorkantenNakijken)) {
      try {
        final voor = (await bron.scans(p.id)).where((s) => s.soort == ScanSoort.voor).firstOrNull;
        final beeld = voor == null ? null : await bron.haal(voor.klein);
        if (beeld != null && lijktHoes(await hoesStukken(beeld), mijn) >= kZelfdeHoes) return true;
      } on BoekjeStoring catch (e) {
        stoort(e);
      }
    }
    return false;
  }

  /// Discogs: eerst de uitgave bij je album, en heeft die geen heel boekje, dan de andere cd's van dezelfde plaat.
  ///
  /// "20 Ans De Carrière" van Dave (01-01-2027) hing aan de doos met drie cd's, en daar staan vijf losse bladzijden bij. Het
  /// hele boekje stond bij de losse cd uit hetzelfde jaar.
  Future<_Keuze?> _bijDiscogs(BoekjeVraag v, Kijk? hoes, void Function(BoekjeStoring) stoort) async {
    final d = await bron.discogs(v);
    var beste = d == null ? null : await _weeg('discogs:${d.id}', d.scans, hoes, hoesBeeld: v.hoes, alleenLos: true);
    if (d != null && !d.jouw && beste != null) {
      final mijn = v.hoes == null ? const <List<int>>[] : await hoesStukken(v.hoes!);
      if (lijktHoes(beste.voor, mijn) < kZelfdeHoes) beste = null;
    }
    if (beste != null && beste.s.echt >= _heelBoekje) return beste;
    final maten = [?beste?.voor, if (v.hoes != null) await hoesStukken(v.hoes!)].where((m) => m.isNotEmpty).toList();
    if (maten.isEmpty) return beste;
    try {
      for (final id in (await bron.discogsAndere(v, d?.id)).take(_andereBijDiscogs)) {
        try {
          final k = await _weeg('discogs:$id', await bron.discogsScans(id), hoes, hoesBeeld: v.hoes, alleenLos: true);
          if (k == null || maten.every((m) => lijktHoes(k.voor, m) < kZelfdeHoes)) continue;
          if (k.s.echt > (beste?.s.echt ?? 0)) beste = k;
        } on BoekjeStoring catch (e) {
          stoort(e);
        }
      }
    } on BoekjeStoring catch (e) {
      stoort(e);
    }
    return beste;
  }

  /// Hoeveel bladzijden er in deze scans zitten. Null zonder scans die op een boekje lijken.
  Future<_Keuze?> _weeg(String naam, List<ScanAdres> scans, Kijk? hoes, {Uint8List? hoesBeeld, bool alleenLos = false}) async {
    if (!scans.any((s) => s.soort == ScanSoort.boekje || s.soort == ScanSoort.voor)) return null;
    final kijken = [
      for (final (i, s) in scans.indexed)
        if (s.soort == ScanSoort.boekje || s.soort == ScanSoort.voor) i,
    ];
    final kopieen = List<Uint8List?>.filled(scans.length, null);
    await _samen(_snel, [for (final i in kijken) () async => kopieen[i] = await bron.haal(scans[i].klein)]);
    final gezien = await bekijkScans([for (final i in kijken) kopieen[i]]);
    final lijst = <Scan>[
      for (final (n, i) in kijken.indexed)
        if (gezien[n] case final g?)
          Scan(
              nr: i,
              soort: g.cd && scans[i].soort == ScanSoort.boekje ? ScanSoort.cd : scans[i].soort,
              w: g.w,
              h: g.h,
              heel: g.heel,
              links: g.links,
              rechts: g.rechts,
              fijn: g.fijn,
              net: g.net),
    ];
    if (alleenLos) lijst.removeWhere((s) => s.dubbel);
    final voor = lijst.where((x) => x.soort == ScanSoort.voor).firstOrNull, eerste = eersteLosse(lijst);
    final maatVoor = voor == null ? const <List<int>>[] : await hoesStukken(kopieen[voor.nr]!, rechts: voor.dubbel);
    final maat = voor == null && hoesBeeld != null ? await hoesStukken(hoesBeeld) : maatVoor;
    final s = stelSamen(lijst,
        hoes: hoes?.heel ?? const [],
        eersteIsVoorkant:
            eerste != null && lijktHoes(maat, await hoesStukken(kopieen[eerste.nr]!)) > kEersteIsVoorkant);
    if (s.echt == 0) return null;
    final maten = [
      for (final p in s.bladzijden)
        if (p != null && p.scan != kHoesScan)
          () {
            final x = lijst.firstWhere((x) => x.nr == p.scan);
            return p.helft == Helft.heel ? x.verhouding : x.verhouding / 2;
          }(),
    ]..sort();
    return (
      naam: naam,
      scans: scans,
      s: s,
      voor: maatVoor,
      breed: maten.isEmpty ? 1.0 : maten[maten.length ~/ 2],
    );
  }

  /// Haalt wat er nog niet is. Wacht er iemand, dan eerst van alles de kopie van 1200, zodat je kunt bladeren, en dan de
  /// originelen. Gaat het boekje pas onderweg open, dan komen die kopieën er alsnog tussendoor: een origineel is soms 23 MB, en
  /// het archief deed daar meer dan een minuut over.
  Future<Boekje> _haal(Boekje begin, BoekjeVraag v, Directory map, void Function(Boekje)? opStand, Haast haast) async {
    if (begin.digitaal) return _haalPdf(begin, v, map, opStand);
    var b = begin;
    final leeg = <int>{};
    BoekjeStoring? storing;

    // Per bladzijde: het knippen dat er nu aan schrijft. De kopie en het origineel komen allebei in hetzelfde bestand.
    final schrijft = <int, Future<void>>{};

    Future<bool> uit(String url, List<int> nrs, {required bool kopie}) async {
      final data = url.isEmpty ? v.hoes : await bron.haal(url);
      if (data == null) return false;
      final voor = [for (final i in nrs) ?schrijft[i]], af = Completer<void>();
      for (final i in nrs) {
        schrijft[i] = af.future;
      }
      try {
        await Future.wait(voor);
        // Het origineel was er eerder dan de kopie.
        if (kopie && nrs.every(b.scherp.contains)) return true;
        // Twee keer dezelfde helft van één scan bestaat niet; een scan geeft hoogstens links en rechts.
        if (await knip(data, {for (final i in nrs) b.bladen[i]!.helft: Boekje.blad(map, i)}, hoog) == null) return false;
        // Meteen, vóór een wachtende kopie aan de beurt is.
        b = b.met(er: {...b.er, ...nrs}, scherp: kopie ? null : {...b.scherp, ...nrs});
        return true;
      } finally {
        af.complete();
      }
    }

    Future<void> ronde({required bool vol, required int tegelijk, required bool Function(int nr) nodig}) async {
      final perScan = <String, List<int>>{};
      for (final (i, h) in b.bladen.indexed) {
        if (h != null && nodig(i)) (perScan[vol ? h.vol : h.gewoon] ??= []).add(i);
      }
      await _samen(tegelijk, [
        for (final MapEntry(key: url, value: nrs) in perScan.entries)
          () async {
            final h = b.bladen[nrs.first]!;
            try {
              final kopie = !vol && h.vol != h.gewoon;
              var gelukt = await uit(url, nrs, kopie: kopie);
              if (!gelukt && !b.er.contains(nrs.first) && url != h.gewoon) gelukt = await uit(h.gewoon, nrs, kopie: kopie);
              if (gelukt) {
                leeg.removeAll(nrs);
              } else if (b.er.contains(nrs.first)) {
                b = b.met(scherp: {...b.scherp, ...nrs});
              } else {
                leeg.addAll(nrs);
                return;
              }
              opStand?.call(b);
            } on BoekjeStoring catch (e) {
              storing = e;
            }
          },
      ]);
    }

    Future<void> kopieen() => ronde(vol: false, tegelijk: _snel, nodig: (i) => !b.er.contains(i));
    if (haast.kijkt || haast.nu) await kopieen();
    if (storing == null) {
      var af = false;
      Future<void>? alsnog;
      if (!haast.kijkt && !haast.nu) {
        unawaited(haast.straks.then((_) {
          if (!af) alsnog = kopieen();
        }));
      }
      await ronde(vol: true, tegelijk: haast.nu ? _snel : _rustig, nodig: (i) => !b.scherp.contains(i) && !leeg.contains(i));
      af = true;
      await alsnog;
    }
    if (storing != null) {
      await b.schrijf(map);
      throw storing!;
    }
    b = b.met(klaar: true, bladen: [for (final (i, h) in b.bladen.indexed) leeg.contains(i) ? null : h]);
    if (b.er.length < kMinsteBladzijden) b = Boekje.geen(DateTime.now());
    await b.schrijf(map);
    opStand?.call(b);
    return b;
  }

  /// Alle [taken], hoogstens [tegelijk] naast elkaar, op volgorde begonnen: de eerste bladzijden zijn er het eerst.
  Future<void> _samen(int tegelijk, List<Future<void> Function()> taken) async {
    var volgende = 0;
    Object? fout;
    Future<void> werker() async {
      while (volgende < taken.length && fout == null) {
        try {
          await taken[volgende++]();
        } catch (e) {
          fout ??= e;
        }
      }
    }

    await Future.wait([for (var i = 0; i < tegelijk; i++) werker()]);
    if (fout != null) throw fout!;
  }

  Future<void> _ruim(Directory map) async {
    if (!await map.exists()) return;
    await for (final f in map.list()) {
      if (f is File) await f.delete();
    }
  }
}

typedef _Keuze = ({String naam, List<ScanAdres> scans, Samenstelling s, List<List<int>> voor, double breed});
