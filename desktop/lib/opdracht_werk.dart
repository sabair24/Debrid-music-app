/// Een begrepen opdracht uitvoeren: opzoeken, kiezen of vragen, en halen. Zonder scherm, zodat het te toetsen is.
///
/// **Wat hier geldt (Saber, 16-12-2026):** meteen beginnen als het zeker is, met Stop; bij twijfel over naam of mix
/// eerst vragen; staat de gevraagde mix nergens, dan de andere versies tonen; is er alleen een mp3, dan vragen; boven
/// de honderd nummers vragen.
///
/// Het werk loopt door als het venster dicht gaat: de download staat dan al in Mijn downloads (zie
/// `DownloadManager.zoekEnHaal`).
library;

import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart';

import 'catalog.dart' show CatalogAlbum, CatalogAlbumHit, CatalogTrack, CatalogTrackHit;
import 'een_voor_een.dart';
import 'nummer_versies.dart';
import 'online.dart' show GeenBronOmdat, ZoekUitkomst;
import 'opdracht.dart';
import 'radioplan.dart' show kVraagBovenaantal;
import 'organize.dart' show TrackTags, artistKey, normKey;
import 'soulseek.dart' show SoulseekFile;
import 'versie_woorden.dart' show versieUitTitel;
import 'versie_zoeker.dart';

/// Een FLAC van vier minuten, in megabytes — voor de schatting bij een grote opdracht.
const int kMbPerNummer = 30;

enum RegelStand {
  zoekt,

  /// Een keuze van jou: zie [OpdrachtRegel.vondst].
  kiezen,
  albumKiezen,

  /// Meer dan [kVraagBovenaantal]: eerst ja.
  veel,

  /// Dit nummer heb je al.
  alInHuis,

  /// De download loopt (of is klaar): de stand staat bij [OpdrachtRegel.sleutels].
  loopt,

  /// "Speel …", en je had het nog niet: het klinkt zodra het begint binnen te komen ([OpdrachtWerk.speelDirect]).
  komtEraan,
  speelt,

  /// Alleen als mp3 gevonden.
  enkelMp3,
  geenBron,
  gestopt,
  niets,
  geenNet,

  /// "Alles van …": dat gaat via de artiestpagina.
  allesVan,
}

/// Eén regel van de opdracht: één nummer of één plaat.
class OpdrachtRegel {
  OpdrachtRegel(this.item);
  OpdrachtItem item;
  RegelStand stand = RegelStand.zoekt;
  VersieVondst? vondst;
  NummerVersie? keuze;

  /// De downloads van deze regel, voor de voortgang en Stop.
  final List<String> sleutels = [];

  /// Wat er alleen als mp3 was, voor "Toch nemen".
  List<SoulseekFile> mp3 = const [];
  String? reden;

  List<CatalogAlbumHit> albums = const [];
  CatalogAlbumHit? album;
  List<CatalogTrack> nummers = const [];
  int hadAl = 0;
  int? jaar;

  /// Een versie die je er met één tik bij haalde: de lijst met andere staat dan al bij de eerste regel.
  bool erbij = false;
  final Set<NummerVersie> _alErbij = {};

  /// De andere versies, om er nog een bij te halen.
  List<NummerVersie> get andere => erbij
      ? const []
      : [
          for (final v in vondst?.versies.alle ?? const <NummerVersie>[])
            if (!identical(v, keuze) && !_alErbij.contains(v)) v
        ];
}

/// Wat het werk van de app nodig heeft. Als functies, zodat een toets ze nabootst.
class OpdrachtDiensten {
  const OpdrachtDiensten({
    required this.vind,
    required this.zoekAlbums,
    required this.albumNummers,
    required this.heb,
    required this.zoekBron,
    required this.zoekAlbumBron,
    required this.lossless,
    required this.haal,
    required this.stop,
  });

  final Future<VersieVondst> Function(OpdrachtItem item) vind;
  final Future<List<CatalogAlbumHit>> Function(String vraag) zoekAlbums;
  final Future<(CatalogAlbum?, List<CatalogTrack>)> Function(int id) albumNummers;

  /// Staat dit nummer, in deze lengte, al in je bibliotheek?
  final bool Function(String artiest, String titel, int seconden) heb;

  /// De bestanden op Soulseek die precies deze versie zijn (`versie_zeef.dart`).
  final Future<List<SoulseekFile>> Function(NummerVersie v, NummerVersies alle) zoekBron;

  /// De bestanden voor een nummer van een plaat, zoals op de albumpagina.
  final Future<List<SoulseekFile>> Function(CatalogTrack t, TrackTags gezag, List<String> albumTitels) zoekAlbumBron;
  final bool Function(SoulseekFile f) lossless;

  /// `DownloadManager.zoekEnHaal`.
  final Future<ZoekUitkomst> Function(
      {required String naam,
      required String key,
      required Future<List<SoulseekFile>> Function() zoek,
      TrackTags? authority}) haal;
  final void Function(String sleutel) stop;
}

/// Hoe deze versie in je bibliotheek en op schijf heet. Een versie zonder naam in de catalogus krijgt zijn lengte
/// erbij, anders is hij niet van de gewone te onderscheiden.
String titelVanVersie(NummerVersie v) =>
    v.naamloos && v.seconden > 0 ? '${v.titel} (versie ${v.seconden ~/ 60}.${'${v.seconden % 60}'.padLeft(2, '0')})' : v.titel;

/// De sleutel van de download van deze versie: elke mix een eigen.
String versieSleutel(NummerVersie v) => 'mix:${artistKey(v.artiest)}|${normKey(titelVanVersie(v))}|${v.seconden}';

/// De tags waarmee deze versie landt.
TrackTags gezagVoorVersie(NummerVersie v) => TrackTags(
      title: titelVanVersie(v),
      artist: v.artiest,
      album: v.album ?? '',
      albumArtist: v.artiest,
      trackNo: 0,
      seconds: v.seconden > 0 ? v.seconden : null,
    );

class OpdrachtWerk extends ChangeNotifier {
  OpdrachtWerk(this.diensten, Opdracht opdracht, {this.bijVersie, this.speelDirect})
      : regels = [for (final i in opdracht.items) OpdrachtRegel(i)];

  final OpdrachtDiensten diensten;
  final List<OpdrachtRegel> regels;

  /// De app weet welke versie het wordt: ze staat er al ([inHuis]), of de download begint. Voor "speel …" en "zet … in
  /// mijn lijst": wie hier luistert, doet de rest zodra het nummer er is. Niet voor een versie die je er met één tik
  /// bij haalt ([OpdrachtRegel.erbij]): die wilde je gewoon hebben.
  final void Function(OpdrachtRegel r, NummerVersie v, {required bool inHuis})? bijVersie;

  /// Laat de gewone versie meteen klinken terwijl ze binnenkomt. Onwaar: nergens gevonden — dan zoekt het werk zelf
  /// verder, en zegt het als er alleen een mp3 is. Antwoordt het null, dan drukte je op Stop. Zelf null: gewoon
  /// downloaden.
  final Future<bool?> Function(NummerVersie v)? speelDirect;

  /// Eén zoekopdracht tegelijk op Soulseek: tien ineens is een zoekstorm, en daar wordt een account voor geblokkeerd.
  final EenVoorEen _beurt = EenVoorEen();
  bool _weg = false;

  @override
  void dispose() {
    _weg = true;
    super.dispose();
  }

  void _meld() {
    if (!_weg) notifyListeners();
  }

  /// Alle regels opzoeken, één voor één; wat zeker is begint meteen.
  Future<void> begin() async {
    for (final r in [...regels]) {
      await zoek(r);
    }
  }

  Future<void> zoek(OpdrachtRegel r) async {
    r
      ..stand = RegelStand.zoekt
      ..reden = null;
    _meld();
    switch (r.item.wat) {
      case OpdrachtWat.alles:
        r.stand = RegelStand.allesVan;
        _meld();
      case OpdrachtWat.album:
        await _zoekAlbum(r);
      case OpdrachtWat.nummer:
        await _zoekNummer(r);
      case OpdrachtWat.dit || OpdrachtWat.bibliotheek:
        // Wat nu speelt of in je bibliotheek staat, heb je al.
        r.stand = RegelStand.niets;
        _meld();
    }
  }

  Future<void> _zoekNummer(OpdrachtRegel r) async {
    final v = await diensten.vind(r.item);
    r.vondst = v;
    switch (v.soort) {
      case VondstSoort.zeker:
        _neem(r, v.keuze!);
      case VondstSoort.kiesVersie || VondstSoort.mixOnbekend || VondstSoort.vanWie || VondstSoort.bedoelJe:
        r.stand = RegelStand.kiezen;
      case VondstSoort.niets:
        r.stand = RegelStand.niets;
      case VondstSoort.geenNet:
        r.stand = RegelStand.geenNet;
    }
    _meld();
  }

  /// Zoals [haalVersie], maar wat je al hebt haalt hij niet nog eens.
  void _neem(OpdrachtRegel r, NummerVersie v) {
    r.keuze = v;
    final inHuis = diensten.heb(v.artiest, titelVanVersie(v), v.seconden);
    if (!r.erbij) bijVersie?.call(r, v, inHuis: inHuis);
    if (inHuis) {
      r.stand = RegelStand.alInHuis;
      _meld();
      return;
    }
    // Alleen het eerste: twee nummers tegelijk laten klinken kan niet.
    if (speelDirect != null && v.gewoon && !r.erbij && identical(r, regels.first)) {
      unawaited(_speelDirect(r, v));
      return;
    }
    haalVersie(r, v);
  }

  Future<void> _speelDirect(OpdrachtRegel r, NummerVersie v) async {
    r.stand = RegelStand.komtEraan;
    _meld();
    bool? gelukt = false;
    try {
      gelukt = await speelDirect!(v);
    } catch (_) {/* dan langs de gewone weg */}
    if (r.stand != RegelStand.komtEraan) return;
    if (gelukt == null) {
      r.stand = RegelStand.gestopt;
      return _meld();
    }
    if (!gelukt) return haalVersie(r, v);
    r.stand = RegelStand.speelt;
    _meld();
  }

  /// Je koos deze versie: op een open vraag is dat het antwoord, en anders komt hij er als eigen regel bij.
  void kies(OpdrachtRegel r, NummerVersie v) {
    if (r.stand == RegelStand.kiezen) {
      _neem(r, v);
      return;
    }
    r._alErbij.add(v);
    final extra = OpdrachtRegel(r.item)
      ..vondst = r.vondst
      ..erbij = true;
    regels.insert(regels.indexOf(r) + 1, extra);
    _neem(extra, v);
  }

  /// "Laat maar".
  void laat(OpdrachtRegel r) {
    r.stand = RegelStand.gestopt;
    _meld();
  }

  /// Je koos dit nummer bij "Van wie?" of "Bedoel je …?": daarmee opnieuw, met de mix die je al noemde.
  Future<void> kiesNummer(OpdrachtRegel r, CatalogTrackHit t) {
    // Tikte je op een bepaalde mix ("Insomnia 2.0 (Avicii Remix)") en noemde je er zelf geen, dan is het die.
    final kaal = t.title.replaceAll(RegExp(r'\s*[\(\[].*$'), '').trim();
    r.item = OpdrachtItem(
        wat: r.item.wat,
        artiest: t.artist,
        titel: kaal.isEmpty ? t.title : kaal,
        versie: r.item.versie.isEmpty ? versieUitTitel(t.title).merk : r.item.versie);
    return zoek(r);
  }

  /// Haal deze versie. Alleen lossless: is er niets dan mp3, dan vraagt de app het ([RegelStand.enkelMp3]).
  Future<void> haalVersie(OpdrachtRegel r, NummerVersie v) async {
    final sleutel = versieSleutel(v);
    r
      ..keuze = v
      ..stand = RegelStand.loopt
      ..reden = null
      ..mp3 = const [];
    if (!r.sleutels.contains(sleutel)) r.sleutels.add(sleutel);
    _meld();
    var fout = '';
    final uit = await _beurt.zet<ZoekUitkomst, List<SoulseekFile>>((inBeurt) => diensten.haal(
        naam: titelVanVersie(v),
        key: sleutel,
        authority: gezagVoorVersie(v),
        zoek: () => inBeurt(() async {
              final List<SoulseekFile> alle;
              try {
                alle = await diensten.zoekBron(v, r.vondst?.versies ?? NummerVersies([v]));
              } catch (e) {
                fout = '$e';
                throw GeenBronOmdat(fout);
              }
              final goed = [for (final f in alle) if (diensten.lossless(f)) f];
              r.mp3 = [for (final f in alle) if (!diensten.lossless(f)) f];
              if (goed.isEmpty && r.mp3.isNotEmpty) throw const GeenBronOmdat('alleen als mp3 gevonden');
              return goed;
            })));
    _na(r, uit, fout);
  }

  void _na(OpdrachtRegel r, ZoekUitkomst uit, String fout) {
    switch (uit) {
      case ZoekUitkomst.gestart:
        r.stand = RegelStand.loopt;
      case ZoekUitkomst.loopt:
        // Hetzelfde nummer komt al binnen langs een andere weg (een albumpagina, een lijst): dan is er geen eigen taak.
        r
          ..stand = RegelStand.loopt
          ..reden = 'Wordt al gehaald — zie Mijn downloads.';
      case ZoekUitkomst.geannuleerd:
        r.stand = RegelStand.gestopt;
      case ZoekUitkomst.geenBron:
        r
          ..stand = r.mp3.isNotEmpty ? RegelStand.enkelMp3 : RegelStand.geenBron
          ..reden = fout.isEmpty ? null : fout;
    }
    _meld();
  }

  /// "Toch nemen": de mp3's die er wel waren.
  Future<void> neemMp3(OpdrachtRegel r) async {
    final v = r.keuze;
    final mp3 = r.mp3;
    if (v == null || mp3.isEmpty) return;
    r
      ..mp3 = const []
      ..stand = RegelStand.loopt;
    _meld();
    final uit = await diensten.haal(
        naam: titelVanVersie(v), key: versieSleutel(v), authority: gezagVoorVersie(v), zoek: () async => mp3);
    _na(r, uit, '');
  }

  void stop(OpdrachtRegel r) {
    for (final s in r.sleutels) {
      diensten.stop(s);
    }
    r.stand = RegelStand.gestopt;
    _meld();
  }

  // ── Een hele plaat ───────────────────────────────────────────────────────

  Future<void> _zoekAlbum(OpdrachtRegel r) async {
    List<CatalogAlbumHit> hits;
    try {
      hits = await diensten.zoekAlbums([r.item.artiest, r.item.titel].where((s) => s.isNotEmpty).join(' '));
    } catch (_) {
      r.stand = RegelStand.geenNet;
      _meld();
      return;
    }
    final k = kiesAlbum(hits, r.item);
    r.albums = k.mogelijk;
    if (k.keuze case final h?) {
      await kiesPlaat(r, h);
      return;
    }
    r.stand = k.mogelijk.isEmpty ? RegelStand.niets : RegelStand.albumKiezen;
    _meld();
  }

  Future<void> kiesPlaat(OpdrachtRegel r, CatalogAlbumHit h) async {
    r
      ..album = h
      ..stand = RegelStand.zoekt;
    _meld();
    final (plaat, nummers) = await diensten.albumNummers(h.album.id);
    if (r.stand == RegelStand.gestopt) return; // intussen op Stop gedrukt
    if (nummers.isEmpty) {
      r.stand = RegelStand.geenNet;
      _meld();
      return;
    }
    r
      ..nummers = nummers
      ..jaar = int.tryParse(plaat?.year ?? h.album.year ?? '')
      ..hadAl = nummers.where((t) => diensten.heb(h.artist, t.title, t.durationSec)).length;
    if (r.hadAl == nummers.length) {
      r.stand = RegelStand.alInHuis;
      _meld();
      return;
    }
    if (nummers.length - r.hadAl > kVraagBovenaantal) {
      r.stand = RegelStand.veel;
      _meld();
      return;
    }
    haalPlaat(r);
  }

  /// Elk nummer dat nog ontbreekt, één voor één gezocht. Hier wel een mp3 als er niets beters is, zoals op de
  /// albumpagina.
  Future<void> haalPlaat(OpdrachtRegel r) async {
    final h = r.album;
    if (h == null) return;
    r.stand = RegelStand.loopt;
    final titels = [for (final t in r.nummers) t.title];
    final taken = <Future<ZoekUitkomst>>[];
    for (var i = 0; i < r.nummers.length; i++) {
      final t = r.nummers[i];
      if (diensten.heb(h.artist, t.title, t.durationSec)) continue;
      final gezag = TrackTags(
        title: t.title,
        artist: h.artist,
        album: h.album.title,
        albumArtist: h.artist,
        trackNo: t.position > 0 ? t.position : i + 1,
        trackTotal: r.nummers.length,
        year: r.jaar,
        seconds: t.durationSec,
      );
      // Dezelfde sleutel als op de albumpagina: daar loopt dan dezelfde voortgang.
      final sleutel = 'alb:${h.album.ref.keyPart}:$i';
      r.sleutels.add(sleutel);
      taken.add(_beurt
          .zet<ZoekUitkomst, List<SoulseekFile>>((inBeurt) => diensten.haal(
              naam: t.title,
              key: sleutel,
              authority: gezag,
              zoek: () => inBeurt(() => diensten.zoekAlbumBron(t, gezag, titels))))
          .catchError((_) => ZoekUitkomst.geenBron));
    }
    _meld();
    await Future.wait(taken);
    _meld();
  }
}
