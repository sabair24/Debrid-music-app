/// Welk nummer speelt, waar je ook naar luistert (Saber, 30-12-2026, "If Tomorrow Never Comes" op de KEF: "dit liedje is
/// effectief aan het afspelen, maar als ik naar de album navigeer, dan staat de cd stil, en zie ik geen indicatie dat dit
/// liedje aan het spelen is").
///
/// De albumpagina, de nummerrijen en Tracks vroegen het alleen aan de speler van dit toestel. Die had op dat moment nog
/// "Love in This Club" staan, op pauze; de spelerbalk eronder toonde wel wat de KEF speelde.
library;

import 'dart:io';

import 'package:debridmusic/afspeellijsten.dart';
import 'package:debridmusic/favorieten.dart';
import 'package:debridmusic/lan/zones.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/main.dart';
import 'package:debridmusic/models.dart';
import 'package:debridmusic/paths.dart';
import 'package:debridmusic/ui/typografie.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'hulp_nu_speelt.dart';

Track _t(String pad, String titel, String artiest, String album, int nr) => Track(
    path: pad,
    title: titel,
    artist: artiest,
    album: album,
    trackNo: nr,
    duration: const Duration(seconds: 213),
    isFlac: true,
    sizeBytes: 1,
    sampleRate: 44100,
    bitsPerSample: 16);

final _ronan = _t('d/ronan-3.flac', 'If Tomorrow Never Comes', 'Ronan Keating', 'Destination', 3);
final _ander = _t('d/ronan-4.flac', 'Come Be My Baby', 'Ronan Keating', 'Destination', 4);
final _usher = _t('d/usher.flac', 'Love in This Club', 'Usher', 'Here I Stand', 1);
final _plaat = Album('Destination', 'Ronan Keating', [_ronan, _ander]);

class _Bib extends LibraryStore {
  _Bib(this._nummers);
  final List<Track> _nummers;
  @override
  List<Track> get tracks => _nummers;
  @override
  List<Album> get albums => const [];
  @override
  String? gedeeldId(String path) => 'id-$path';
  @override
  Track? trackByPath(String path) => tracks.where((t) => t.path == path).firstOrNull;
}

class _Fav extends ChangeNotifier implements Favorieten {
  @override
  List<Album> albums(List<Album> alles) => const [];
  @override
  List<Track> nummers(List<Track> alles) => alles;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

ZoneStaat _kef({bool speelt = true, String radio = ''}) => ZoneStaat(
    id: 'spk:kef',
    soort: ZoneSoort.speaker,
    naam: 'LS50 Wireless II',
    online: true,
    playing: speelt,
    radio: radio,
    trackId: 'id-ronan');

Widget _rijen() => Scaffold(
        body: ListView(children: [
      for (final (i, t) in _plaat.tracks.indexed) TrackRow(track: t, queue: _plaat.tracks, index: i),
    ]));

/// Staat [t] in de kleur van "dit speelt nu"? De andere rij staat er als vergelijking bij.
bool _licht(WidgetTester w, Track t) {
  Color? kleur(Track x) => w.widget<Text>(find.text(x.title).first).style?.color;
  return kleur(t) != kTekstNormaal.color && kleur(t == _ronan ? _ander : _ronan) == kTekstNormaal.color;
}


bool _cdDraait(WidgetTester w) => w.widget<AlbumArt>(find.byType(AlbumArt).first).playing;

void main() {
  setUpAll(() async {
    setAppDirForTest(Directory.systemTemp.createTempSync('dm_speelt_nu_').path);
    await laadLetters();
    zetArtiesten(['Ronan Keating', 'Usher']);
  });

  group('een nummerrij', () {
    testWidgets('speelt dit toestel het zelf, dan licht de rij op', (t) async {
      await toonOp(t, Scherm.pc, kind: _rijen(), track: _ronan);
      expect(_licht(t, _ronan), isTrue);
    });

    for (final s in [Scherm.gsm, Scherm.pc, Scherm.shield]) {
      testWidgets('DE KERN (${s.naam}): de KEF speelt het, dit toestel had nog Usher staan', (t) async {
        await toonOp(t, s, kind: _rijen(), track: _ronan, hier: _usher, opZone: _kef());
        expect(_licht(t, _ronan), isTrue);
      });
    }

    testWidgets('DE GRENS: speelt de KEF iets anders, dan licht hier niets op, ook al had dit toestel het nog staan',
        (t) async {
      await toonOp(t, Scherm.pc, kind: _rijen(), track: _usher, hier: _ronan, opZone: _kef());
      expect(_licht(t, _ronan), isFalse);
      expect(_licht(t, _ander), isFalse);
    });
  });

  group('de cd op de albumpagina', () {
    testWidgets('DE KERN: hij draait als de KEF een nummer van deze plaat speelt', (t) async {
      await toonOp(t, Scherm.pc,
          kind: AlbumDetailPage(album: _plaat),
          track: _ronan,
          hier: _usher,
          speler: NepSpeler()..playing = false,
          opZone: _kef());
      expect(_cdDraait(t), isTrue);
      await ruimSchermOp(t);
    });

    testWidgets('op pauze staat hij stil, ook al speelt dit toestel zelf nog iets', (t) async {
      await toonOp(t, Scherm.pc,
          kind: AlbumDetailPage(album: _plaat), track: _ronan, hier: _ronan, opZone: _kef(speelt: false));
      expect(_cdDraait(t), isFalse);
      await ruimSchermOp(t);
    });

    testWidgets('DE GRENS: een andere plaat op de KEF, dan staat hij stil', (t) async {
      await toonOp(t, Scherm.pc,
          kind: AlbumDetailPage(album: _plaat), track: _usher, hier: _ronan, opZone: _kef());
      expect(_cdDraait(t), isFalse);
      await ruimSchermOp(t);
    });

    testWidgets('dit toestel cast zelf naar een speaker: het is dan stil, maar de plaat speelt', (t) async {
      await toonOp(t, Scherm.gsm,
          kind: AlbumDetailPage(album: _plaat),
          track: _ronan,
          speler: NepSpeler()..playing = false,
          doel: NepDoel(volumeVan: 20));
      expect(_cdDraait(t), isTrue);
      await ruimSchermOp(t);
    });

    testWidgets('en zonder zone zoals altijd: dit toestel speelt het', (t) async {
      await toonOp(t, Scherm.pc, kind: AlbumDetailPage(album: _plaat), track: _ronan);
      expect(_cdDraait(t), isTrue);
      await ruimSchermOp(t);
    });
  });

  group('de lijst Tracks', () {
    Widget lijst() => Scaffold(body: TracksView(lijst: [_ronan, _ander], kop: false));

    testWidgets('DE KERN: het luidsprekertje staat bij wat de KEF speelt', (t) async {
      await toonOp(t, Scherm.pc, kind: lijst(), track: _ronan, hier: _usher, opZone: _kef());
      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
    });

    testWidgets('op pauze een pijltje', (t) async {
      await toonOp(t, Scherm.pc, kind: lijst(), track: _ronan, hier: _usher, opZone: _kef(speelt: false));
      expect(find.byIcon(Icons.volume_up_rounded), findsNothing);
    });

    testWidgets('DE GRENS: speelt de KEF iets anders, dan staat het nergens', (t) async {
      await toonOp(t, Scherm.pc, kind: lijst(), track: _usher, hier: _ronan, opZone: _kef());
      expect(find.byIcon(Icons.volume_up_rounded), findsNothing);
    });

    testWidgets('in een radio blijft het hier leeg, ook op een speaker', (t) async {
      await toonOp(t, Scherm.pc, kind: lijst(), track: _ronan, hier: _usher, opZone: _kef(radio: 'Pop'));
      expect(find.byIcon(Icons.volume_up_rounded), findsNothing);
    });
  });

  group('Favorieten en Afspeellijsten', () {
    late _Bib bib;
    setUp(() => bib = _Bib([_ronan, _ander]));

    Widget met(Widget w) => MultiProvider(providers: [
          ChangeNotifierProvider<LibraryStore>.value(value: bib),
          ChangeNotifierProvider<Favorieten>(create: (_) => _Fav()),
          ChangeNotifierProvider<Afspeellijsten>(
              create: (_) => Afspeellijsten()
                ..vanServer([
                  {
                    'id': 'l1',
                    'name': 'Avond',
                    'trackIds': [for (final t in bib.tracks) bib.gedeeldId(t.path)],
                  },
                ])),
        ], child: w);

    for (final (naam, scherm) in [
      ('Favorieten', () => const Scaffold(body: FavorietenView())),
      ('een afspeellijst', () => const AfspeellijstPagina(id: 'l1')),
    ]) {
      for (final s in [Scherm.gsm, Scherm.pc, Scherm.shield]) {
        testWidgets('DE KERN ($naam, ${s.naam}): de titel van wat de KEF speelt is gekleurd', (t) async {
          await toonOp(t, s, kind: met(scherm()), track: _ronan, hier: _usher, opZone: _kef());
          Color? kleur(Track x) => t.widget<Text>(find.text(x.title).first).style?.color;
          expect(kleur(_ronan), isNotNull);
          expect(kleur(_ronan), isNot(kleur(_ander)));
          expect(t.takeException(), isNull);
        });
      }

      testWidgets('DE GRENS ($naam): speelt de KEF iets anders, dan is geen titel gekleurd', (t) async {
        await toonOp(t, Scherm.pc, kind: met(scherm()), track: _usher, hier: _ronan, opZone: _kef());
        Color? kleur(Track x) => t.widget<Text>(find.text(x.title).first).style?.color;
        expect(kleur(_ronan), kleur(_ander));
      });
    }
  });
}
