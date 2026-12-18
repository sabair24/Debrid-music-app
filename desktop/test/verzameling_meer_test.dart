/// Een eigen smaak per verzameling en de verzameling op de gsm (21-11-2026). Saber koos voor de smaak "Alleen binnen de
/// verzameling", en voor de gsm "Alleen als ik het kies": een verzameling gaat niet vanzelf mee, wel met één tik.
library;

import 'dart:io';

import 'package:debridmusic/aanbevolen.dart';
import 'package:debridmusic/lan/state_store.dart';
import 'package:debridmusic/library.dart';
import 'package:debridmusic/main.dart'
    show VerzamelingPagina, meerVanVerzameling, verzamelZaden, verzamelingLijstId, verzamelingVanLijstId;
import 'package:debridmusic/models.dart';
import 'package:debridmusic/organize.dart' show artistKey;
import 'package:debridmusic/recommend.dart';
import 'package:debridmusic/verzamelingen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

String _bron(String pad) => File(pad).readAsStringSync().replaceAll('\r\n', '\n');

Track _t(String artiest, String titel, {String map = r'D:\m\DebridMusic Downloads\Verzamelingen\Vocal jazz\Singles'}) =>
    Track(path: '$map\\$titel.flac', title: titel, artist: artiest, album: '');

/// Een bibliotheek met vaste id's (zoals een toestel ze uit het stroomadres haalt).
class _Lib extends LibraryStore {
  @override
  String? gedeeldId(String path) => 'id:${path.split(r'\').last}';
}

/// Telt wat er gevraagd werd, en geeft wat de toets wil.
class _Rec extends RecommendService {
  _Rec(this.antwoord) : super(haal: (_) async => null);
  final List<RecTrack> antwoord;
  final vragen = <(List<String>, Set<String>)>[];
  Set<String>? binnen;

  @override
  Future<List<RecTrack>> ontdekVoorJou(List<({String naam, double gewicht})> zaden, Set<String> bezit,
      {int kandidaten = 150, int max = 200, int verder = 4, Set<String>? binnen}) async {
    this.binnen = binnen;
    vragen.add(([for (final z in zaden) z.naam], bezit));
    return antwoord;
  }
}

void main() {
  test('DE KERN: de smaak van een verzameling zijn haar artiesten, gewogen naar hoeveel je van elk hebt', () {
    final z = verzamelZaden([
      for (var i = 0; i < 4; i++) _t('Nancy Wilson', 'n$i'),
      _t('Nancy Wilson feat. Cannonball Adderley', 'save'),
      for (var i = 0; i < 2; i++) _t('Sarah Vaughan', 's$i'),
      _t('Ella Fitzgerald', 'e'),
    ]);
    expect([for (final x in z) (x.naam, x.gewicht)],
        [('Nancy Wilson', 1.0), ('Sarah Vaughan', .4), ('Ella Fitzgerald', .2)],
        reason: 'een gast maakt het geen andere artiest');
    expect(verzamelZaden([for (var i = 0; i < 12; i++) _t('A$i', 't$i')]), hasLength(8));
    expect(verzamelZaden(const []), isEmpty);
  });

  test('DE KERN: "Meer …" vraagt met alleen de verzameling als smaak, en weert wat je al hebt — ook buiten haar', () async {
    final rec = _Rec([const RecTrack('Diana Krall', 'The Look of Love', null)]);
    final lijst = await meerVanVerzameling('Vocal jazz (toets 1)', [_t('Nancy Wilson', 'a'), _t('Sarah Vaughan', 'b')],
        {'sade', 'nancy wilson'},
        rec: rec);
    expect(lijst.single.artist, 'Diana Krall');
    expect(rec.vragen.single.$1, ['Nancy Wilson', 'Sarah Vaughan']);
    expect(rec.vragen.single.$2, {'sade', 'nancy wilson'});
    expect(rec.binnen, {artistKey('Nancy Wilson'), artistKey('Sarah Vaughan')}, reason: 'wie er in de verzameling zit');
  });

  // Gemeten op 18-12-2026 over zijn zeventien verzamelingen: bij "Hardcore & gabber" gaf Deezer voor Dominion (522
  // luisteraars) twintig Zuid-Afrikaanse gospelartiesten als verwanten, en dus stonden die in "Meer Hardcore & gabber".
  group('een zaad waarvan Deezer de verwanten verkeerd heeft', () {
    List<({int id, String naam})> rij(int vanaf, List<String> namen) =>
        [for (var i = 0; i < namen.length; i++) (id: vanaf + i, naam: namen[i])];
    final verwant = {
      'Predator': rij(10, ['Neophyte', 'Promo', 'Lenny Dee']),
      'Diss Reaction': rij(20, ['DJ Ruffneck', 'Neophyte', 'Predator']),
      'Dominion': rij(30, ['Joyous Celebration', 'Ntokozo Mbambo', 'Xolly Mncwango']),
      'Alpha Blondy': rij(40, ['Tiken Jah Fakoly', 'Steel Pulse']),
    };
    final binnen = {for (final n in verwant.keys) artistKey(n)};

    test('DE KERN: los van de rest én haast geen luisteraars: overslaan', () {
      expect(losseZaden(verwant, fans: {'Predator': 1448, 'Diss Reaction': 186, 'Dominion': 522}, binnen: binnen),
          {'Dominion'});
    });

    test('DE GRENS: genoeg luisteraars, dan klopt Deezer ook als hij de enige in zijn hoek is', () {
      final f = {'Predator': 1448, 'Diss Reaction': 186, 'Dominion': 522, 'Alpha Blondy': 745078};
      expect(losseZaden(verwant, fans: f, binnen: binnen), isNot(contains('Alpha Blondy')));
      expect(losseZaden(verwant, fans: {...f, 'Dominion': kVerwantenVanafFans}, binnen: binnen), isEmpty);
      expect(losseZaden(verwant, fans: {...f}..remove('Dominion'), binnen: binnen), isEmpty,
          reason: 'niet geteld is geen nul');
    });

    test('DE GRENS: een verwant die in de verzameling zit, is ook een band', () {
      expect(
          losseZaden({...verwant, 'Dominion': rij(30, ['Joyous Celebration', 'Evil Activities'])},
              fans: {'Dominion': 522}, binnen: {...binnen, artistKey('Evil Activities')}),
          isEmpty);
    });

    test('DE GRENS: niets over dan losse zaden, dan blijven ze: een lege pagina helpt niemand', () {
      expect(losseZaden({'Dominion': verwant['Dominion']!, 'Chucky': const []}, fans: {'Dominion': 522}, binnen: const {}),
          isEmpty);
    });

    test('DE KERN: en zo loopt het, met de antwoorden van Deezer', () async {
      Map<String, dynamic> artiest(int id, String naam, [int fans = 1000]) => {'id': id, 'name': naam, 'nb_fan': fans};
      final zoek = {
        'Predator': artiest(1, 'Predator', 1448),
        'Diss Reaction': artiest(2, 'Diss Reaction', 186),
        'Dominion': artiest(3, 'Dominion', 522),
      };
      final rel = {1: verwant['Predator']!, 2: verwant['Diss Reaction']!, 3: verwant['Dominion']!};
      final namen = {for (final l in rel.values) for (final a in l) a.id: a.naam};
      RecommendService dienst() => RecommendService(
            adem: Duration.zero,
            haal: (url) async {
              final u = Uri.parse(url);
              if (u.path == '/search/artist') return {'data': [?zoek[u.queryParameters['q']]]};
              final id = int.parse(RegExp(r'^/artist/(\d+)/').firstMatch(u.path)![1]!);
              if (u.path.endsWith('/related')) return {'data': [for (final a in rel[id] ?? const []) artiest(a.id, a.naam)]};
              return {
                'data': [
                  {'title': 'Lied $id', 'artist': {'name': namen[id], 'id': id}, 'duration': 200, 'rank': 1000 - id},
                ],
              };
            },
          );
      final zaden = [for (final n in zoek.keys) (naam: n, gewicht: 1.0)];
      Future<Set<String>> wie({Set<String>? binnen}) async =>
          {for (final t in await dienst().ontdekVoorJou(zaden, const {}, kandidaten: 30, binnen: binnen)) t.artist};
      final uit = await wie(binnen: binnen);
      expect(uit, containsAll(['Neophyte', 'DJ Ruffneck']));
      expect(uit, isNot(contains('Joyous Celebration')));
      expect(await wie(), contains('Joyous Celebration'),
          reason: 'Aanbevolen voor jou is je hele smaak: daar mag een hoek op zichzelf staan');
    });
  });

  test('DE GRENS: een uur lang hetzelfde antwoord, daarna opnieuw', () async {
    final rec = _Rec(const []);
    var nu = 1000000;
    Future<void> vraag() =>
        meerVanVerzameling('Vocal jazz (toets 2)', [_t('Nancy Wilson', 'a')], const {}, rec: rec, nuMs: () => nu);
    await vraag();
    nu += const Duration(minutes: 59).inMilliseconds;
    await vraag();
    expect(rec.vragen, hasLength(1));
    nu += const Duration(minutes: 2).inMilliseconds;
    await vraag();
    expect(rec.vragen, hasLength(2));
  });

  test('een lege verzameling vraagt niets', () async {
    final rec = _Rec(const []);
    expect(await meerVanVerzameling('Leeg (toets)', const [], const {}, rec: rec), isEmpty);
    expect(rec.vragen, isEmpty);
  });

  test('op dit toestel: een eigen id naast de afspeellijsten, en terug naar de naam', () {
    expect(verzamelingLijstId('Vocal jazz'), 'verz:vocal jazz');
    expect(verzamelingVanLijstId('verz:vocal jazz', ['Crooners & standards', 'Vocal jazz']), 'Vocal jazz');
    expect(verzamelingVanLijstId('verz:kerst', ['Vocal jazz']), isNull, reason: 'opgeheven: dan gaat ze eraf');
    expect(verzamelingVanLijstId('a1b2c3', ['Vocal jazz']), isNull, reason: 'een afspeellijst');
    expect(verzamelingVanLijstId('vocal jazz', ['Vocal jazz']), isNull, reason: 'zonder voorvoegsel: een afspeellijst');
  });

  testWidgets('DE KERN: de tab "Meer …" toont wat erbij past', (tester) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lib = _Lib()
      ..tracks.addAll([_t('Nancy Wilson', 'Guess Who I Saw Today', map: r'D:\m\DebridMusic Downloads\Singles')])
      ..rebuildAlbums();
    final verz = Verzamelingen()
      ..winkel = LanStateStore(File('${Directory.systemTemp.createTempSync('dm_meer_').path}${Platform.pathSeparator}s.json'));
    await tester.runAsync(() => verz.koppel('Jazzzangers', ['id:Guess Who I Saw Today.flac']));
    // Wat Deezer zou zeggen, alvast in de voorraad van de pagina.
    await tester.runAsync(() => meerVanVerzameling('Jazzzangers', [lib.tracks.single], const {},
        rec: _Rec([const RecTrack('Diana Krall', 'The Look of Love', null), const RecTrack('Stacey Kent', 'Ces Petits Riens', null)])));
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<LibraryStore>.value(value: lib),
        ChangeNotifierProvider<Verzamelingen>.value(value: verz),
      ],
      child: const MaterialApp(home: VerzamelingPagina(naam: 'Jazzzangers')),
    ));
    await tester.pump();
    expect(find.text('Meer Jazzzangers'), findsOneWidget);
    await tester.tap(find.text('Meer Jazzzangers'));
    await tester.pump();
    // De voorraad kwam uit de echte wereld (runAsync): daar komt ook het antwoord binnen.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(find.text('The Look of Love'), findsOneWidget);
    expect(find.text('Stacey Kent'), findsOneWidget);
    expect(find.textContaining('Een tik start een radio erbinnen'), findsOneWidget);
    // De hoezen (zonder adres) en de knoppen laten uitlopen.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  test('aangesloten: de gsm houdt een verzameling bij zoals een afspeellijst, en hernoemen en opheffen gaan mee', () {
    final m = _bron('lib/main.dart');
    expect(m, contains("            if (id.startsWith('verz:'))\n"
        '              redenLijst(id): switch (verzamelingVanLijstId(id, alleVerzamelingNamen(library, verzamelingen))) {'));
    expect(m, contains('    verzamelingen.addListener(houdBij);'));
    expect(m, contains('            if (lib.isRemote && !isTv) _VerzamelingOpToestel(naam: _naam, nummers: nummers),'));
    expect(m, contains('      await toestelRedenen.zetLijst(verzamelingLijstId(schoon), true);'));
    expect(m, contains('    await toestelRedenen.zetLijst(verzamelingLijstId(_naam), false);\n    if (mounted) nav.pop();'));
    expect(m, contains("                if (nummers.isNotEmpty) (_VerzamelingTab.meer, 'Meer \$_naam'),"));
    expect(m, contains('                        onTap: () => unawaited(startRadio(context, t.artist,\n'
        '                            titel: t.title, seconden: t.seconds > 0 ? t.seconds : null, verzameling: widget.naam)),'));
  });
}
