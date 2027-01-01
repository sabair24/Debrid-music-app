/// "Liedje zoeken" op de artiestenpagina (Saber, 30-12-2026): op welk album, welke single en welke eigen verzamelaar staat
/// een liedje? De hele pagina op echte schermmaten, met de echte uitgaven van Angus & Julia Stone.
library;

import 'dart:convert';
import 'dart:io';

import 'package:debridmusic/artiest_liedjes_dienst.dart';
import 'package:debridmusic/catalog.dart';
import 'package:debridmusic/enrichment.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/main.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/musicbrainz.dart';
import 'package:debridmusic/online.dart';
import 'package:debridmusic/soulseek.dart' show SoulseekFile;
import 'package:debridmusic/organize.dart' show TrackTags;
import 'package:debridmusic/settings.dart';
import 'package:debridmusic/ui/liedje_zoeken.dart' show LiedTegel;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'hulp_nu_speelt.dart';

const artiest = 'Angus & Julia Stone';

class _Bib extends LibraryStore {
  _Bib(this._platen);
  final List<Album> _platen;
  @override
  List<Album> get albums => _platen;
  @override
  Track? eigenOpname(String artist, String title, {int? seconden}) =>
      [for (final a in _platen) ...a.tracks].where((t) => t.title == title).firstOrNull;
  @override
  Track? eigenVersie(String artist, String title, {int? seconden}) => eigenOpname(artist, title, seconden: seconden);
}

/// Onthoudt wat er gevraagd wordt te halen.
class _Dm extends ChangeNotifier implements DownloadManager {
  final gevraagd = <(String, TrackTags?)>[];
  final _jobs = <String, DownloadJob>{};
  @override
  DownloadJob? jobByKey(String? key) => _jobs[key];
  @override
  Future<ZoekUitkomst> zoekEnHaal({
    required String naam,
    required String key,
    required Future<List<SoulseekFile>> Function() zoek,
    TrackTags? authority,
  }) async {
    gevraagd.add((key, authority));
    _jobs[key] = DownloadJob(naam, key: key, status: 'downloading')..progress = .4;
    notifyListeners();
    return ZoekUitkomst.loopt;
  }

  @override
  dynamic noSuchMethod(Invocation i) => null;
}

/// Eén uitgave met deze nummers.
class _Mb extends MusicBrainzService {
  _Mb(this.nummers);
  final List<String> nummers;
  @override
  Future<MbRelease?> release(String mbid) async => MbRelease(
    mbid: mbid,
    title: 'Down the Way',
    tracks: [for (final (i, n) in nummers.indexed) MbTrack('${i + 1}', n, 200000)],
  );
}

/// Met login, zodat de knop mag. Alleen op de artiestenpagina: de albumpagina zou er echt mee gaan zoeken.
class _Slsk extends SoulseekService {
  _Slsk() : super(AppSettings());
  @override
  bool get available => true;
}

void main() {
  final uitgaven = jsonDecode(File('test/data/angus_julia_stone_uitgaven.json').readAsStringSync()) as List<dynamic>;

  setUpAll(laadLetters);

  Future<void> even(WidgetTester t, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> open(
    WidgetTester t,
    Scherm s, {
    List<Album> eigen = const [],
    _Dm? dm,
    Future<Never> Function()? stuk,
    bool kent = true,
  }) async {
    CoverEnricher.vergeetArtiestGelezenVoorToets();
    zetArtiesten([artiest]);
    final map = Directory.systemTemp.createTempSync('liedje');
    addTearDown(() => map.deleteSync(recursive: true));
    addTearDown(() => ArtiestLiedjesDienst.vast = null);
    ArtiestLiedjesDienst.vast = ArtiestLiedjesDienst(
      blad: (_, vanaf) async => stuk != null ? await stuk() : (uitgaven: uitgaven, totaal: uitgaven.length),
      wie: (_) async => kent ? 'mbid' : null,
      map: () => map.path,
      wacht: (_) async {},
    );
    await toonOp(
      t,
      s,
      kind: MultiProvider(
        providers: [
          Provider<MusicBrainzService>(create: (_) => MusicBrainzService()),
          Provider<SoulseekService>(create: (_) => _Slsk()),
          ChangeNotifierProvider<LibraryStore>(create: (_) => _Bib(eigen)),
          ChangeNotifierProvider<DownloadManager>.value(value: dm ?? _Dm()),
        ],
        child: const ArtistBrowsePage(CatalogArtist(0, artiest, null, 0)),
      ),
    );
    await even(t);
  }

  Future<void> zoek(WidgetTester t, String q) async {
    await t.tap(find.byKey(const ValueKey('liedje-zoeken')));
    await even(t, 5);
    await t.enterText(find.byKey(const ValueKey('liedje-veld')), q);
    await even(t);
  }

  /// De tegels met een plaat, en die ene met deze titel. Zonder hoes staat de titel er twee keer op.
  Finder tegels() => find.byType(LiedTegel);
  Finder tegel(String titel) => find.byWidgetPredicate((w) => w is LiedTegel && w.titel == titel);

  testWidgets('alleen de platen waar het liedje op staat, met waar; het kruisje brengt alles terug', (t) async {
    await open(t, Scherm.pc);
    await zoek(t, 'paper aeroplane');
    expect(find.text('Staat op 7 platen · eerst in 2006 · 3:45'), findsOneWidget);
    expect(tegel('Down the Way'), findsOneWidget);
    expect(find.text('Cd 2, nummer 3'), findsOneWidget);
    expect(tegel('Snow'), findsNothing);
    await t.tap(find.byKey(const ValueKey('liedje-wis')));
    await even(t, 3);
    expect(find.byKey(const ValueKey('liedje-regel')), findsNothing);
    expect(tegel('Down the Way'), findsNothing);
    await ruimSchermOp(t);
  });

  testWidgets('live en remixen staan dicht tot je ze opent', (t) async {
    await open(t, Scherm.pc);
    await zoek(t, 'paper aeroplane');
    final dicht = tegels().evaluate().length;
    expect(find.text('Live en remixen tonen (1)'), findsOneWidget);
    await t.tap(find.text('Live en remixen tonen (1)'));
    await even(t, 3);
    expect(tegels(), findsNWidgets(dicht + 1));
    expect(find.text('Live en remixen verbergen'), findsOneWidget);
    await ruimSchermOp(t);
  });

  for (final s in [Scherm.gsm, Scherm.gsmSmal, Scherm.gsmLiggend, Scherm.ipadStaand, Scherm.ipadLiggend, Scherm.mac]) {
    testWidgets('${s.naam}: de knop brengt het zoekveld bovenaan, en alles past', (t) async {
      await open(t, s);
      await zoek(t, 'paper aeroplane');
      expect(t.takeException(), isNull);
      final veld = t.getRect(find.byKey(const ValueKey('liedje-veld')));
      expect(veld.top, greaterThanOrEqualTo(s.boven), reason: 'niet achter de statusbalk');
      expect(veld.top, lessThan(s.boven + 110));
      expect(veld.width, greaterThan(200), reason: 'je ziet wat je typt');
      await ruimSchermOp(t);
    });
  }

  testWidgets('wat je al hebt krijgt een vinkje, en geen knop om te downloaden', (t) async {
    final eigen = Track(
      path: 'x/pa.flac',
      title: 'Paper Aeroplane',
      artist: artiest,
      album: 'Chocolates and Cigarettes',
      trackNo: 4,
      duration: const Duration(seconds: 225),
      isFlac: true,
      sizeBytes: 1,
      sampleRate: 44100,
      bitsPerSample: 16,
    );
    await open(
      t,
      Scherm.pc,
      eigen: [
        Album('Chocolates and Cigarettes', artiest, [eigen]),
      ],
    );
    await zoek(t, 'paper aeroplane');
    expect(find.textContaining('in je bibliotheek'), findsOneWidget);
    expect(find.byKey(const ValueKey('liedje-heb')), findsOneWidget, reason: 'op die ene plaat, niet op alle zeven');
    expect(find.byIcon(Icons.download_rounded), findsNothing);
    await ruimSchermOp(t);
  });

  testWidgets('downloaden bij een plaat: haar titel, jaar en nummer gaan mee, en alleen daar draait de ring', (
    t,
  ) async {
    final dm = _Dm();
    await open(t, Scherm.pc, dm: dm);
    await zoek(t, 'paper aeroplane');
    final plaat = tegel('Chocolates and Cigarettes');
    await t.tap(find.descendant(of: plaat, matching: find.byIcon(Icons.download_rounded)));
    await even(t, 3);
    expect(dm.gevraagd, hasLength(1));
    final a = dm.gevraagd.single.$2!;
    expect((a.title, a.album, a.year, a.trackNo), ('Paper Aeroplane', 'Chocolates and Cigarettes', 2006, 4));
    expect(find.byType(CircularProgressIndicator), findsNWidgets(2), reason: 'bij het liedje en bij die ene plaat');
    await ruimSchermOp(t);
  });

  testWidgets('een plaat op een tweede cd: geen nummer meegeven, want de app telt daar door', (t) async {
    final dm = _Dm();
    await open(t, Scherm.pc, dm: dm);
    await zoek(t, 'paper aeroplane');
    final plaat = tegel('Down the Way');
    await t.tap(find.descendant(of: plaat, matching: find.byIcon(Icons.download_rounded)));
    await even(t, 3);
    final a = dm.gevraagd.single.$2!;
    expect((a.album, a.year, a.trackNo), ('Down the Way', 2010, 0));
    await ruimSchermOp(t);
  });

  testWidgets('een liedje dat er niet is: dat zeggen, en geen platen', (t) async {
    await open(t, Scherm.gsm);
    await zoek(t, 'bohemian rhapsody');
    expect(find.text('Geen liedje van $artiest dat op “bohemian rhapsody” lijkt.'), findsOneWidget);
    expect(find.byKey(const ValueKey('liedje-regel')), findsNothing);
    await ruimSchermOp(t);
  });

  testWidgets('MusicBrainz zwijgt: eerlijk zeggen, en opnieuw kunnen proberen', (t) async {
    var keer = 0;
    await open(
      t,
      Scherm.pc,
      stuk: () {
        keer++;
        throw const HttpException('503');
      },
    );
    await zoek(t, 'paper aeroplane');
    await even(t, 20);
    expect(find.textContaining('MusicBrainz antwoordt nu niet'), findsOneWidget);
    final eerder = keer;
    await t.tap(find.text('Opnieuw proberen'));
    await even(t);
    expect(keer, greaterThan(eerder));
    await ruimSchermOp(t);
  });

  testWidgets('Shield: een venster met het toetsenbord, en na het kiezen staat de selectie op het liedje', (t) async {
    await open(t, Scherm.shield);
    expect(find.byKey(const ValueKey('liedje-veld')), findsNothing, reason: 'geen tekstveld in de pagina op een tv');
    await zoek(t, 'paper');
    expect(find.text('Liedje van $artiest'), findsOneWidget);
    expect(find.byKey(const ValueKey('liedje-regel')), findsNothing, reason: 'de pagina erachter filtert nog niet mee');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await even(t, 3);
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await even(t, 14);
    expect(t.takeException(), isNull);
    expect(find.text('Liedje van $artiest'), findsNothing);
    expect(find.byKey(const ValueKey('liedje-regel')), findsOneWidget);
    final gekozen = FocusManager.instance.primaryFocus?.context;
    expect(gekozen, isNotNull);
    expect(
      find.ancestor(
        of: find.byElementPredicate((e) => e == gekozen),
        matching: find.byKey(const ValueKey('liedje-regel')),
      ),
      findsOneWidget,
    );
    expect(find.text('Alle platen tonen'), findsOneWidget);
    // Omlaag komt op de eerste plaat, niet op de derde (Saber, 17-12-2026, bij de albums).
    for (var i = 0; i < 2; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await even(t, 4);
    }
    final hier = FocusManager.instance.primaryFocus?.context;
    expect(
      find.ancestor(of: find.byElementPredicate((e) => e == hier), matching: tegel('A Book Like This')),
      findsOneWidget,
    );
    await ruimSchermOp(t);
  });

  group('de plaat gaat open op het liedje', () {
    final nummers = [for (var i = 1; i <= 26; i++) i == 21 ? 'Paper Aeroplane (demo)' : 'Nummer $i'];
    for (final s in [Scherm.gsm, Scherm.mac, Scherm.shield]) {
      testWidgets(s.naam, (t) async {
        CoverEnricher.vergeetArtiestGelezenVoorToets();
        zetArtiesten([artiest]);
        await toonOp(
          t,
          s,
          kind: MultiProvider(
            providers: [
              Provider<MusicBrainzService>(create: (_) => _Mb(nummers)),
              Provider<SoulseekService>(create: (_) => SoulseekService(AppSettings())),
            ],
            child: AlbumBrowsePage(
              artiest,
              CatalogAlbum(0, 'Down the Way', null, '2010-03-15', 0, 'album', origin: CatalogRef.musicbrainz('u1')),
              lied: 'Paper Aeroplane (demo)',
            ),
          ),
        );
        await even(t, 14);
        final rij = find.byKey(const ValueKey('gezocht-liedje'));
        expect(rij, findsOneWidget);
        expect(find.descendant(of: rij, matching: find.textContaining('Paper Aeroplane')), findsOneWidget);
        final vak = t.getRect(rij);
        expect(vak.top, greaterThan(0));
        expect(vak.bottom, lessThan(s.onderrand), reason: 'in beeld, zonder zelf te schuiven');
        await ruimSchermOp(t);
      });
    }

    testWidgets('zonder liedje blijft de lijst bovenaan en licht er niets op', (t) async {
      zetArtiesten([artiest]);
      await toonOp(
        t,
        Scherm.gsm,
        kind: MultiProvider(
          providers: [
            Provider<MusicBrainzService>(create: (_) => _Mb(nummers)),
            Provider<SoulseekService>(create: (_) => SoulseekService(AppSettings())),
          ],
          child: AlbumBrowsePage(
            artiest,
            CatalogAlbum(0, 'Down the Way', null, '2010-03-15', 0, 'album', origin: CatalogRef.musicbrainz('u1')),
          ),
        ),
      );
      await even(t);
      expect(find.byKey(const ValueKey('gezocht-liedje')), findsNothing);
      expect(find.text('Nummer 1'), findsOneWidget);
      await ruimSchermOp(t);
    });
  });
}
