// Wie een artiest is (lib/artiestwie.dart). De namen en nummers zijn echt, gemeten op 20-12-2026 bij Deezer en MusicBrainz.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:debridmusic/artiestwie.dart';
import 'package:debridmusic/musicbrainz.dart';
import 'package:debridmusic/organize.dart' show artistKey;
import 'package:flutter_test/flutter_test.dart';

const _frans = 'bfb15dc3-d38f-4837-9aa5-d252502f65ed';
const _braziliaans = '66c2552b-026a-4481-8735-e202a6987644';
const _clara = '5de24a23-cc62-4ab8-bf8e-f4be8cbe3207';
const _daveFrans = 'c7740223-0000-0000-0000-000000000000';
const _daveBrits = 'f93bac9e-0000-0000-0000-000000000000';

Map<String, dynamic> _artiest(int id, String naam, int fans) => {'id': id, 'name': naam, 'nb_fan': fans};
Map<String, dynamic> _treffer(String titel, int id, String naam) => {
      'title': titel,
      'artist': {'id': id, 'name': naam},
    };

class _Nep implements WieBronnen {
  /// Zoekvraag (kleine letters) → wat Deezer teruggeeft.
  final artiesten = <String, List<Map<String, dynamic>>>{};
  final nummers = <String, List<Map<String, dynamic>>>{};
  final albums = <String, List<Map<String, dynamic>>>{};
  final deezerAlbums = <int, List<String>>{};
  final fans = <int, int>{};
  final koppeling = <int, List<MbArtist>>{};
  final namen = <String, List<MbArtist>>{};
  final verwijzing = <String, WieVerwijzingen>{};
  final mbPlaten = <String, List<String>>{};
  final vroeger = <String, String>{};
  bool deezerZwijgt = false, mbZwijgt = false;
  Completer<void>? wacht;
  final gevraagd = <String>[];

  @override
  Future<Map<String, dynamic>?> deezer(String pad) async {
    gevraagd.add(pad);
    await wacht?.future;
    if (deezerZwijgt) throw Exception('Deezer zwijgt');
    final u = Uri.parse(pad);
    final q = (u.queryParameters['q'] ?? '').toLowerCase();
    if (u.path == '/search/artist') return {'data': artiesten[q] ?? const []};
    if (u.path == '/search') return {'data': nummers[q] ?? const []};
    if (u.path == '/search/album') return {'data': albums[q] ?? const []};
    final id = int.parse(u.pathSegments[1]);
    if (u.pathSegments.length == 2) return {'id': id, 'nb_fan': fans[id] ?? 0};
    return {
      'data': [for (final t in deezerAlbums[id] ?? const <String>[]) {'title': t}],
    };
  }

  @override
  Future<Map<int, List<MbArtist>>?> koppelingen(List<int> deezerIds) async {
    gevraagd.add('koppelingen ${deezerIds.length}');
    if (mbZwijgt) return null;
    return {for (final id in deezerIds) if (koppeling[id] != null) id: koppeling[id]!};
  }

  @override
  Future<List<MbArtist>?> opNaam(String naam) async {
    gevraagd.add('opNaam $naam');
    return mbZwijgt ? null : namen[naam.toLowerCase()] ?? const [];
  }

  @override
  Future<WieVerwijzingen?> verwijzingen(String mbid) async {
    gevraagd.add('verwijzingen $mbid');
    return mbZwijgt ? null : verwijzing[mbid] ?? (discogs: const <int>[], deezer: const <int>[], wikidata: null);
  }

  @override
  Future<List<String>?> platen(String mbid) async {
    gevraagd.add('platen $mbid');
    return mbZwijgt ? null : mbPlaten[mbid] ?? const [];
  }

  @override
  Future<String?> vroegerOpNaam(String naam) async => vroeger[naam.toLowerCase()];
}

/// Wat er op 20-12-2026 echt uit Deezer en MusicBrainz kwam.
_Nep _echt() => _Nep()
  ..artiesten['priscilla'] = [
    _artiest(4089983, 'PRISCILLA', 737171),
    _artiest(8153, 'Priscilla', 11511),
    _artiest(5318662, 'Priscilla Betti', 9000),
  ]
  ..nummers["priscilla toujours pas d'amour"] = [_treffer("Toujours pas d'amour", 8153, 'Priscilla')]
  ..koppeling[8153] = [const MbArtist(_frans, 'Priscilla')]
  ..koppeling[4089983] = const []
  ..namen['priscilla'] = const [
    MbArtist(_frans, 'Priscilla'),
    MbArtist(_braziliaans, 'PRISCILLA'),
    MbArtist(_clara, 'Priscilla'),
  ]
  ..verwijzing[_frans] = (discogs: const [448651], deezer: const [8153], wikidata: 'Q437124')
  ..deezerAlbums[4089983] = const ['Você Aprendeu A Amar?', 'PRISCILLA', 'ECO']
  ..deezerAlbums[8153] = const ['Une Fille Comme Moi', 'Bric à brac']
  ..mbPlaten[_frans] = const ['Cette vie nouvelle', 'Priscilla', 'Une fille comme moi', 'Bric à brac']
  ..mbPlaten[_braziliaans] = const ['Você Aprendeu a Amar?', 'PRISCILLA']
  ..artiesten['dave'] = [_artiest(11256100, 'Dave', 547761), _artiest(15418, 'Dave', 31433)]
  ..nummers['dave vanina'] = [_treffer('Vanina', 15418, 'Dave')]
  ..nummers['dave du côté de chez swann'] = [_treffer('Du côté de chez Swann', 15418, 'Dave')]
  ..deezerAlbums[15418] = const ['Du côté de chez Swann', 'Dave (Best Of)']
  ..deezerAlbums[11256100] = const ['PSYCHODRAMA', 'We’re All Alone in This Together']
  // Allebei hangen ze aan de pagina van de Brit; aan die van de Fransman hangt niemand.
  ..koppeling[11256100] = const [MbArtist(_daveFrans, 'Dave'), MbArtist(_daveBrits, 'Dave')]
  ..namen['dave'] = const [MbArtist(_daveBrits, 'Dave'), MbArtist(_daveFrans, 'Dave')]
  ..mbPlaten[_daveFrans] = const ['Vanina', 'Du côté de chez Swann']
  ..mbPlaten[_daveBrits] = const ['Psychodrama', 'We’re All Alone in This Together']
  ..verwijzing[_daveFrans] = (discogs: const [328412], deezer: const [11256100], wikidata: 'Q1174097')
  ..artiesten[r'ke$ha'] = [_artiest(99, 'Kesha Tribute', 12)]
  ..nummers[r'ke$ha tik tok'] = [_treffer('TiK ToK', 280627, r'Ke$ha')];

const _bib = <String, List<WieNummer>>{
  'Priscilla': [(titel: "Toujours pas d'amour", album: 'Une Fille Comme Moi')],
  'Dave': [(titel: 'Vanina', album: 'Vanina'), (titel: 'Du côté de chez Swann', album: 'Du côté de chez Swann')],
  r'Ke$ha': [(titel: 'TiK ToK', album: 'Animal')],
};

ArtiestWijzer _wijzer(_Nep nep,
        {Map<String, List<WieNummer>> bib = _bib,
        List<String>? vergeten,
        File? bestand,
        DateTime Function()? nu,
        Future<bool?> Function(String naam)? bewaardAnders}) =>
    ArtiestWijzer(nep,
        eigen: (n) => [for (final e in bib.entries) if (artistKey(e.key) == artistKey(n)) ...e.value],
        bestand: bestand,
        nu: nu,
        bewaardAnders: bewaardAnders,
        vergeetNaam: (n, {required alles}) async => vergeten?.add('$n${alles ? '' : ' (foto)'}'));

void main() {
  group('Priscilla', () {
    test('je eigen nummer beslist, niet wie de meeste fans heeft', () async {
      final vergeten = <String>[];
      final w = await _wijzer(_echt(), vergeten: vergeten).wie('Priscilla');
      expect(w.deezer, 8153);
      expect(w.mbid, _frans);
      expect(w.discogs, [448651], reason: 'niet Clara Moroni, die Discogs op naam gaf');
      expect(w.wikidata, 'Q437124');
      expect(w.bewezen, isTrue);
      expect(w.naamgenoten, isTrue);
      expect(w.opNaamMag, isFalse);
      expect(w.cacheNaam, 'Priscilla');
      expect(vergeten, ['Priscilla'], reason: 'wat er van de Braziliaanse bewaard was, moet weg');
    });

    test('zwijgt MusicBrainz, dan blijft Deezer juist en kiest niemand op naam', () async {
      final nep = _echt()..mbZwijgt = true;
      final wijzer = _wijzer(nep);
      final w = await wijzer.wie('Priscilla');
      expect(w.deezer, 8153);
      expect(w.mbid, isNull);
      expect(w.mbKlaar, isFalse);
      expect(w.opNaamMag, isFalse);
      expect(wijzer.bekend('Priscilla'), isNull, reason: 'zwijgen wordt niet onthouden');

      nep.mbZwijgt = false;
      expect((await wijzer.wie('Priscilla')).mbid, _frans);
      expect(wijzer.bekend('Priscilla')?.discogs, [448651]);
    });

    test('de Braziliaanse uit Online zoeken is een ander, met een eigen plek', () async {
      final w = await _wijzer(_echt()).wie('PRISCILLA', deezerId: 4089983);
      expect(w.deezer, 4089983);
      expect(w.mbid, _braziliaans);
      expect(w.thuis, isFalse);
      expect(w.cacheNaam, 'PRISCILLA ⟦4089983⟧');
      expect(ArtiestWijzer.kaal(w.cacheNaam), 'PRISCILLA');
    });

    test('een tweede keer kost geen enkele vraag', () async {
      final nep = _echt();
      final wijzer = _wijzer(nep);
      await wijzer.wie('Priscilla');
      nep.gevraagd.clear();
      await wijzer.wie('Priscilla');
      expect(await wijzer.deezerVoor('Priscilla'), 8153);
      expect(nep.gevraagd, isEmpty);
    });

    test('twee vragen tegelijk zijn één zoektocht', () async {
      final nep = _echt();
      final wijzer = _wijzer(nep);
      await Future.wait<Object?>([wijzer.wie('Priscilla'), wijzer.wie('Priscilla'), wijzer.deezerVoor('Priscilla')]);
      expect(nep.gevraagd.where((g) => g.startsWith('/search/artist')), hasLength(1));
      expect(nep.gevraagd.where((g) => g.startsWith('koppelingen')), hasLength(1));
    });
  });

  group('Dave', () {
    test('zonder koppeling bij MusicBrainz beslissen de platen', () async {
      final w = await _wijzer(_echt()).wie('Dave');
      expect(w.deezer, 15418);
      expect(w.mbid, _daveFrans);
    });

    test('twee artiesten aan één Deezer-pagina: de platen beslissen', () async {
      final w = await _wijzer(_echt()).wie('Dave', deezerId: 11256100);
      expect(w.mbid, _daveBrits);
      expect(w.thuis, isFalse);
    });

    test('deelt geen enkele kandidaat een plaat, dan liever niemand', () async {
      final nep = _echt()
        ..mbPlaten[_daveFrans] = const ['Iets anders']
        ..mbPlaten[_daveBrits] = const ['Psychodrama'];
      final w = await _wijzer(nep).wie('Dave');
      expect(w.deezer, 15418);
      expect(w.mbid, isNull);
      expect(w.mbKlaar, isTrue);
      expect(w.opNaamMag, isFalse);
    });

    test('geopend met een nummer van MusicBrainz: dat staat vast, ook al wijst hij naar de verkeerde Deezer-pagina', () async {
      final w = await _wijzer(_echt()).wie('Dave', mbid: _daveFrans);
      expect(w.mbid, _daveFrans);
      expect(w.thuis, isTrue, reason: 'dezelfde die je in je bibliotheek hebt');
      expect(w.deezer, 15418);
      final brit = await _wijzer(_echt()).wie('Dave', mbid: _daveBrits);
      expect(brit.thuis, isFalse);
      expect(brit.deezer, isNot(15418));
    });
  });

  test(r'Ke$ha: staat niet bij de gezochte artiesten, wel bij haar eigen nummer', () async {
    expect((await _wijzer(_echt()).wie(r'Ke$ha')).deezer, 280627);
  });

  test('zwijgt Deezer, dan wordt er niets verzonnen en niets onthouden', () async {
    final nep = _echt()..deezerZwijgt = true;
    final wijzer = _wijzer(nep);
    final w = await wijzer.wie('Priscilla');
    expect(w.deezer, isNull);
    expect(w.opNaamMag, isFalse);
    expect(wijzer.aantal, 0);
    nep.deezerZwijgt = false;
    expect((await wijzer.wie('Priscilla')).deezer, 8153);
  });

  test('staat je nummer niet bij Deezer, dan zegt de plaat het', () async {
    final nep = _echt()..nummers.clear();
    final w = await _wijzer(nep).wie('Priscilla');
    expect(w.deezer, 8153);
    expect(w.bewezen, isTrue);
  });

  test('zonder eigen muziek de bekendste, en opnieuw bekeken zodra je iets van hem hebt', () async {
    final bib = <String, List<WieNummer>>{};
    final wijzer = _wijzer(_echt(), bib: bib);
    final eerst = await wijzer.wie('Priscilla');
    expect(eerst.deezer, 4089983);
    expect(eerst.bewezen, isFalse);
    expect(await wijzer.deezerVoor('Priscilla'), isNull, reason: 'een gok is geen bewijs');
    bib.addAll(_bib);
    final dan = await wijzer.wie('Priscilla');
    expect(dan.deezer, 8153);
    expect(dan.bewezen, isTrue);
  });

  test('niet in je bibliotheek: het nummer waar je op tikte zegt wie het is', () async {
    final w = await _wijzer(_echt(), bib: const {})
        .wie('Priscilla', plek: (titel: "Toujours pas d'amour", album: 'Une Fille Comme Moi'));
    expect(w.deezer, 8153);
    expect(w.mbid, _frans);
  });

  test('maar één met die naam: op naam zoeken mag', () async {
    final nep = _Nep()
      ..artiesten['lara fabian'] = [_artiest(5, 'Lara Fabian', 1000)]
      ..koppeling[5] = const [MbArtist('lf', 'Lara Fabian')];
    final w = await _wijzer(nep).wie('Lara Fabian');
    expect(w.naamgenoten, isFalse);
    expect(w.opNaamMag, isTrue);
    expect(w.mbid, 'lf');
  });

  group('bewaren en delen', () {
    test('na een herstart nog bekend, en een toestel neemt het over', () async {
      final map = await Directory.systemTemp.createTemp('artiestwie');
      addTearDown(() => map.delete(recursive: true));
      final f = File('${map.path}/artiestwie.json');
      final pc = _wijzer(_echt(), bestand: f);
      await pc.wie('Priscilla');
      await pc.bewaar();

      final nep = _Nep()..deezerZwijgt = true;
      final weer = _wijzer(nep, bestand: f);
      await weer.laad();
      expect(weer.bekend('Priscilla')?.mbid, _frans);

      final vergeten = <String>[];
      final gsm = _wijzer(nep, vergeten: vergeten);
      final n = await gsm.neemOver(jsonDecode(jsonEncode(pc.naarJson())) as Map<String, dynamic>);
      expect(n, 1);
      expect(vergeten, ['Priscilla']);
      expect(gsm.bekend('Priscilla')?.deezer, 8153);
      expect(nep.gevraagd, isEmpty);
      // Nog eens dezelfde lijst: niets te vergeten.
      vergeten.clear();
      expect(await gsm.neemOver(pc.naarJson()), 0);
      expect(vergeten, isEmpty);
    });

    test('wat de gsm op naam koos, wijkt voor wat de pc bewees', () async {
      final pc = _wijzer(_echt());
      await pc.wie('Priscilla');
      final gsm = _wijzer(_echt(), bib: const {});
      expect((await gsm.wie('Priscilla')).deezer, 4089983);
      expect(await gsm.neemOver(pc.naarJson()), 1);
      expect((await gsm.wie('Priscilla')).deezer, 8153);
    });

    test('een gok van de pc verdringt geen bewijs', () async {
      final pc = _wijzer(_echt(), bib: const {});
      await pc.wie('Priscilla');
      final gsm = _wijzer(_echt());
      await gsm.wie('Priscilla');
      expect(await gsm.neemOver(pc.naarJson()), 0);
      expect(gsm.bekend('Priscilla')?.deezer, 8153);
    });
  });

  group('een toestel vraagt het de pc', () {
    ArtiestWijzer gsmBij(ArtiestWijzer pc, _Nep nep, {List<String>? vergeten, List<String>? gevraagd}) => ArtiestWijzer(nep,
        eigen: (_) => const [],
        vergeetNaam: (n, {required alles}) async => vergeten?.add('$n${alles ? '' : ' (foto)'}'),
        vraagPc: (naam, id) async {
          gevraagd?.add('$naam $id');
          return jsonDecode(jsonEncode(await pc.voorToestel(naam, deezerId: id))) as Map<String, dynamic>;
        });

    test('de pc weet het: geen enkele vraag aan Deezer of MusicBrainz', () async {
      final nep = _echt();
      final vergeten = <String>[], gevraagd = <String>[];
      final gsm = gsmBij(_wijzer(_echt()), nep, vergeten: vergeten, gevraagd: gevraagd);
      final w = await gsm.wie('Priscilla');
      expect((w.deezer, w.mbid), (8153, _frans));
      expect(vergeten, ['Priscilla'], reason: 'op de gsm stond nog de Braziliaanse');
      final brit = await gsm.wie('Dave', deezerId: 11256100);
      expect((brit.mbid, brit.thuis), (_daveBrits, false));
      expect(nep.gevraagd, isEmpty);
      gevraagd.clear();
      await gsm.wie('Priscilla');
      expect(gevraagd, isEmpty, reason: 'één keer vragen is genoeg');
    });

    test('antwoordt de pc niet, dan zoekt het toestel het zelf uit', () async {
      final gsm = ArtiestWijzer(_echt(),
          eigen: (n) => _bib[n] ?? const [], vraagPc: (_, _) async => throw const SocketException('weg'));
      expect((await gsm.wie('Priscilla')).mbid, _frans);
    });

    test('wie vroeger verkeerd stond, gaat in één kleine lijst mee', () async {
      final nep = _echt()
        ..artiesten['lara fabian'] = [_artiest(5, 'Lara Fabian', 1000)]
        ..koppeling[5] = const [MbArtist('lf', 'Lara Fabian')];
      final pc = _wijzer(nep);
      await pc.wie('Priscilla');
      await pc.wie('Lara Fabian');
      final lijst = pc.vroegerVerkeerd();
      expect((lijst['thuis'] as Map).keys, ['priscilla']);
      final vergeten = <String>[];
      final gsm = gsmBij(pc, _echt(), vergeten: vergeten);
      await gsm.neemOver(lijst);
      await gsm.neemOver(lijst);
      expect(vergeten, ['Priscilla']);
    });
  });

  group('de sleutel van een pagina', () {
    test('op naam geopend is het wie je kent, zonder vraag', () async {
      final nep = _echt();
      expect(await _wijzer(nep).sleutelVoor('Dave'), 'Dave');
      expect(nep.gevraagd, isEmpty);
    });

    test('een andere met dezelfde naam krijgt zijn nummer erin, en is daarmee op te zoeken', () async {
      final wijzer = _wijzer(_echt());
      expect(await wijzer.sleutelVoor('Dave', deezerId: 15418), 'Dave');
      final brit = await wijzer.sleutelVoor('Dave', deezerId: 11256100);
      expect(brit, 'Dave ⟦11256100⟧');
      final w = await wijzer.wie(brit);
      expect((w.naam, w.deezer, w.mbid, w.thuis), ('Dave', 11256100, _daveBrits, false));
      expect(await wijzer.deezerVoor(brit), 11256100);
      expect(wijzer.bekend(brit)?.mbid, _daveBrits);
      expect(artistKey(brit), isNot(artistKey('Dave')), reason: 'anders delen ze één bestand');
      expect(await wijzer.sleutelVoor('Dave', mbid: _daveBrits), 'Dave ⟦$_daveBrits⟧');
      expect((await wijzer.wie('Dave ⟦$_daveBrits⟧')).mbid, _daveBrits);
    });
  });

  group('meer dan één heeft jouw nummer', () {
    _Nep secada() => _Nep()
      ..artiesten['jon secada'] = [_artiest(1467, 'Jon Secada', 84227), _artiest(359451082, 'Jon Secada', 22)]
      ..nummers['jon secada just another day'] = [
        _treffer('Just Another Day', 1467, 'Jon Secada'),
        _treffer('Just Another Day', 283471891, 'Jon Secada'),
      ]
      ..deezerAlbums[1467] = ['Jon Secada', 'Expressions']
      ..deezerAlbums[283471891] = ['Just Another Day']
      ..fans[283471891] = 26;

    test('dan de bekendste, en niet een dubbele pagina met een single die zo heet', () async {
      final w = await _wijzer(secada(), bib: const {
        'Jon Secada': [(titel: 'Just Another Day', album: 'Jon Secada')]
      }).wie('Jon Secada');
      expect(w.deezer, 1467);
      expect(w.bewezen, isTrue);
      final los = await _wijzer(secada(), bib: const {
        'Jon Secada': [(titel: 'Just Another Day', album: 'Just Another Day')]
      }).wie('Jon Secada');
      expect(los.deezer, 1467, reason: 'een losse single met die titel bewijst niets over de plaat');
    });

    test('maar wie jouw album heeft, wint van de bekendste', () async {
      final nep = secada()..deezerAlbums[283471891] = ['Playa Azul'];
      final w = await _wijzer(nep, bib: const {
        'Jon Secada': [(titel: 'Just Another Day', album: 'Playa Azul')]
      }).wie('Jon Secada');
      expect(w.deezer, 283471891);
    });
  });

  group('wie je niet in je bibliotheek hebt', () {
    test('is wie je opende, en de volgende met die naam krijgt zijn eigen plek', () async {
      final nep = _echt();
      final wijzer = _wijzer(nep, bib: const {});
      expect(await wijzer.sleutelVoor('Dave', deezerId: 15418), 'Dave');
      expect(nep.gevraagd, hasLength(1), reason: 'één vraag, en de pagina begint');
      expect((await wijzer.wie('Dave')).mbid, _daveFrans);
      expect(await wijzer.sleutelVoor('Dave', deezerId: 11256100), 'Dave ⟦11256100⟧');
      expect(await wijzer.deezerVoor('Dave'), isNull, reason: 'openen is geen bewijs');
    });

    test('het nummer waar je op tikte beslist, en je eigen nummer kost geen vraag', () async {
      final nep = _echt();
      expect(await _wijzer(nep, bib: const {}).sleutelVoor('Priscilla', plek: (titel: "Toujours pas d'amour", album: '')),
          'Priscilla');
      final wijzer = _wijzer(nep);
      await wijzer.wie('Priscilla');
      nep.gevraagd.clear();
      expect(await wijzer.sleutelVoor('Priscilla', plek: (titel: "Toujours pas d'amour", album: '')), 'Priscilla');
      expect(nep.gevraagd, isEmpty);
      nep.nummers['priscilla eco'] = [_treffer('ECO', 4089983, 'PRISCILLA')];
      expect(await wijzer.sleutelVoor('Priscilla', plek: (titel: 'ECO', album: '')), 'Priscilla ⟦4089983⟧');
      // Je tikte op een plaat, en die heeft geen nummer dat zo heet.
      nep.albums['priscilla tem dias'] = [_treffer('Tem Dias (Expansão)', 4089983, 'PRISCILLA')];
      expect(await wijzer.sleutelVoor('Priscilla', plek: (titel: '', album: 'Tem Dias')), 'Priscilla ⟦4089983⟧');
      expect(await wijzer.sleutelVoor('Priscilla', plek: (titel: '', album: 'Une fille comme moi')), 'Priscilla');
    });
  });

  test('antwoordt Deezer niet op tijd, dan staat er nooit stil iemand anders', () async {
    final nep = _echt()..deezerZwijgt = true;
    final wijzer = _wijzer(nep);
    expect(await wijzer.sleutelVoor('Nooit Gehoord', deezerId: 7), 'Nooit Gehoord ⟦7⟧');
    expect(await wijzer.sleutelVoor('Nooit Gehoord', plek: (titel: 'Iets', album: '')), 'Nooit Gehoord');
    expect(await wijzer.sleutelVoor('Priscilla', deezerId: 8153), 'Priscilla', reason: 'daar heb je nummers van');
    final traag = _echt()..wacht = Completer<void>();
    expect(
        await _wijzer(traag, bib: const {})
            .sleutelVoor('Dave', deezerId: 15418, geduld: const Duration(milliseconds: 20)),
        'Dave ⟦15418⟧');
    traag.wacht!.complete();
  });

  test('de ronde ruimt ook op wat TheAudioDB onder de naam van een ander bewaarde', () async {
    final vergeten = <String>[], bekeken = <String>[];
    final nep = _Nep()
      ..artiesten['natalia'] = [_artiest(1, 'Natalia', 500), _artiest(2, 'Natalia', 10)]
      ..nummers['natalia alleen met jou'] = [_treffer('Alleen Met Jou', 1, 'Natalia')]
      ..koppeling[1] = const [MbArtist('belg', 'Natalia')]
      ..artiesten['lara fabian'] = [_artiest(5, 'Lara Fabian', 1000)]
      ..koppeling[5] = const [MbArtist('lf', 'Lara Fabian')];
    bool? zegt;
    final wijzer = _wijzer(nep,
        bib: const {
          'Natalia': [(titel: 'Alleen Met Jou', album: 'Alleen Met Jou')]
        },
        vergeten: vergeten,
        bewaardAnders: (n) async {
          bekeken.add(n);
          return zegt;
        });
    await wijzer.veeg(const ['Natalia', 'Lara Fabian'], adem: Duration.zero);
    expect(bekeken, ['Natalia'], reason: 'Lara Fabian heeft geen naamgenoot');
    expect(vergeten, isEmpty, reason: 'TheAudioDB zweeg: straks opnieuw');
    zegt = true;
    await wijzer.veeg(const ['Natalia', 'Lara Fabian'], adem: Duration.zero);
    expect(vergeten, ['Natalia']);
    // Daarna nooit meer, ook niet als de pagina opengaat.
    await wijzer.kijkNa('Natalia');
    expect(bekeken, ['Natalia', 'Natalia']);
    expect(vergeten, ['Natalia']);
    expect((wijzer.vroegerVerkeerd()['thuis'] as Map).keys, ['natalia']);
  });

  test('Various Artists is niemand', () async {
    final nep = _echt();
    final w = await _wijzer(nep).wie('Various Artists');
    expect((w.deezer, w.mbid), (null, null));
    expect(nep.gevraagd, isEmpty);
  });

  test('de ronde vraagt MusicBrainz met vijftig tegelijk, en ruimt op wat hij vroeger verkeerd koos', () async {
    final nep = _echt()..vroeger['priscilla'] = _clara;
    final bib = {..._bib};
    for (var i = 0; i < 60; i++) {
      nep
        ..artiesten['artiest $i'] = [_artiest(1000 + i, 'Artiest $i', 10)]
        ..koppeling[1000 + i] = [MbArtist('mb$i', 'Artiest $i')];
      bib['Artiest $i'] = const [];
    }
    final vergeten = <String>[];
    final wijzer = _wijzer(nep, bib: bib, vergeten: vergeten);
    final uit = await wijzer.veeg(bib.keys, adem: Duration.zero);
    expect(uit.klaar, bib.length);
    expect(uit.zweeg, 0);
    expect(nep.gevraagd.where((g) => g.startsWith('koppelingen')), ['koppelingen 50', 'koppelingen 13']);
    expect(vergeten, containsAll(['Priscilla', 'Dave']));
    expect(wijzer.bekend('Artiest 59')?.mbid, 'mb59');
    nep.gevraagd.clear();
    await wijzer.veeg(bib.keys, adem: Duration.zero);
    expect(nep.gevraagd, isEmpty);
  });

  test('koos alleen MusicBrainz vroeger verkeerd, dan gaan de buffers ook leeg, één keer', () async {
    final nep = _Nep()
      ..artiesten['eve'] = [_artiest(1, 'Eve', 500), _artiest(2, 'Eve', 10)]
      ..nummers['eve tambourine'] = [_treffer('Tambourine', 1, 'Eve')]
      ..koppeling[1] = const [MbArtist('goed', 'Eve')]
      ..vroeger['eve'] = 'fout';
    final vergeten = <String>[];
    final wijzer = _wijzer(nep,
        bib: const {
          'Eve': [(titel: 'Tambourine', album: 'Lip Lock')]
        },
        vergeten: vergeten);
    await wijzer.veeg(const ['Eve'], adem: Duration.zero);
    await wijzer.veeg(const ['Eve'], adem: Duration.zero);
    expect(vergeten, ['Eve']);
  });

  group('onderdelen', () {
    test('stemmers komen van verschillende platen', () {
      final uit = stemNummers(const [
        (titel: 'A', album: 'X'),
        (titel: 'B', album: 'X'),
        (titel: 'A (Live)', album: 'Y'),
        (titel: 'C', album: 'Y'),
      ], max: 3);
      expect([for (final n in uit) n.titel], ['A', 'C', 'B']);
    });

    test('platen die iedereen kan hebben, bewijzen niets', () {
      expect(
          herkenbarePlaten('Priscilla', const [
            'Priscilla',
            'PRISCILLA',
            'Greatest Hits',
            'The Best Of',
            'Best of Priscilla',
            'Live',
            'Bric à brac (Deluxe Edition)',
            'ECO - Single',
          ]),
          herkenbarePlaten('Priscilla', const ['Bric à Brac', 'Eco']));
      expect(herkenbarePlaten('Priscilla', const ['Eco']), isNotEmpty);
    });

    test('een titel telt alleen bij wie zo heet', () {
      final van = artiestenVanNummer([
        _treffer('Vanina', 1, 'Dave'),
        _treffer('Vanina (Remastered)', 2, 'DAVE'),
        _treffer('Vanina', 3, 'Dave Stewart'),
        _treffer('Vanina Vanini', 4, 'Dave'),
      ], 'Dave', 'Vanina');
      expect(van, {1, 2});
    });

    test('een aanspreking wint alleen met veel meer fans', () {
      final lauryn = deezerNaamgenoten(
          [_artiest(1, 'Lauryn Hill', 100), _artiest(2, 'Ms. Lauryn Hill', 31400)], 'Lauryn Hill');
      expect(lauryn.first.id, 2);
      final gewoon = deezerNaamgenoten([_artiest(1, 'Lynn', 100), _artiest(2, 'Miss Lynn', 500)], 'Lynn');
      expect(gewoon.first.id, 1);
    });
  });

  group('MusicBrainz lezen', () {
    test('het nummer uit een adres van Deezer', () {
      expect(deezerIdUitAdres('https://www.deezer.com/artist/8153'), 8153);
      expect(deezerIdUitAdres('https://www.deezer.com/fr/artist/8153'), 8153);
      expect(deezerIdUitAdres('https://www.deezer.com/album/8153'), isNull);
      expect(deezerIdUitAdres('https://open.spotify.com/artist/8153'), isNull);
    });

    test('meer adressen in één antwoord, en één adres los', () {
      Map<String, dynamic> url(int id, List<String> wie) => {
            'resource': 'https://www.deezer.com/artist/$id',
            'relations': [
              for (final w in wie)
                {
                  'type': 'free streaming',
                  'artist': {'id': w, 'name': 'Dave'},
                },
            ],
          };
      final veel = deezerKoppelingenUit({
        'urls': [
          url(8153, [_frans]),
          url(11256100, [_daveFrans, _daveBrits, _daveBrits]),
        ],
      });
      expect(veel[8153]!.single.mbid, _frans);
      expect([for (final a in veel[11256100]!) a.mbid], [_daveFrans, _daveBrits]);
      expect(deezerKoppelingenUit(url(8153, [_frans]))[8153]!.single.mbid, _frans);
      expect(deezerKoppelingenUit(null), isEmpty);
    });

    test('alle verwijzingen van een artiest', () {
      final rels = [
        {
          'type': 'free streaming',
          'url': {'resource': 'https://www.deezer.com/artist/8153'}
        },
        {
          'type': 'wikidata',
          'url': {'resource': 'https://www.wikidata.org/wiki/Q437124'}
        },
      ];
      expect(deezerIdsUitRelaties(rels), [8153]);
      expect(wikidataUitRelaties(rels), 'Q437124');
    });
  });
}
