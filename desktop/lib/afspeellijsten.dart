import 'dart:math';

import 'gedeelde_ops.dart';
import 'lan/state_store.dart';
import 'models.dart';

/// Je eigen lijsten — op elk toestel dezelfde.
///
/// Het model lag er al in [LanStateStore], compleet met tombstones: een afspeellijst die je wist
/// verdwijnt niet uit de lijst maar krijgt een `deletedAt`, want een toestel dat uit stond moet te
/// hóren krijgen dat hij weg is. Een regel die simpelweg verdween zou daar gelezen worden als "die
/// heb ik nog niet" en meteen worden teruggeduwd.
///
/// Alles gaat via [GedeeldeOps], dus op de pc rechtstreeks en op een iPad over de lijn — dezelfde
/// ops, één waarheid.
///
/// **Nummers zitten erin als id, niet als pad.** Een afspeellijst wordt gelezen door toestellen waar
/// jouw `D:\Flac music 2024\...` niet bestaat.
class Afspeellijsten extends GedeeldeOps {
  Afspeellijsten();

  /// Wat een client van de pc kreeg. Op de pc blijft dit leeg en wordt [winkel] gelezen.
  final Map<String, Playlist> _vanPc = {};

  final _random = Random();

  /// Heeft de pc al een keer gezegd welke lijsten er zijn? Zie `Favorieten.gehoord`.
  bool gehoord = false;

  /// Op een client: de staat opnieuw van de pc halen (main.dart). Eindigt in [vanServer].
  Future<void> Function()? haalVers;

  /// Eerst de laatste stand van de pc, voor een lijst waar een ander toestel mee aankomt (24-12-2026): hier staat ze soms
  /// nog niet, want een toestel haalt de lijsten pas op bij verbinden, terugkomen of iets nieuws in de bibliotheek.
  /// Antwoordt de pc niet binnen [geduld], dan met wat er is.
  Future<void> vers({Duration geduld = const Duration(seconds: 4)}) async {
    if (!isClient) return;
    try {
      await haalVers?.call().timeout(geduld);
    } catch (_) {/* dan met wat er is */}
  }

  void vanServer(Iterable<dynamic> ruw) {
    gehoord = true;
    _vanPc
      ..clear()
      ..addEntries([
        for (final m in ruw)
          if (m is Map<String, dynamic>) MapEntry(m['id'] as String, Playlist.fromJson(m)),
      ]);
    notifyListeners();
  }

  Map<String, Playlist> get _alle => winkel?.playlists ?? _vanPc;

  /// Alles wat nog bestaat, nieuwste bovenaan. Gewiste lijsten blijven als tombstone in de winkel
  /// staan maar horen nergens getoond te worden.
  List<Playlist> get lijsten {
    final uit = [for (final p in _alle.values) if (!p.deleted) p];
    uit.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return uit;
  }

  Playlist? byId(String id) {
    final p = _alle[id];
    return p == null || p.deleted ? null : p;
  }

  bool get leeg => lijsten.isEmpty;

  /// Een id dat op geen enkel toestel botst.
  ///
  /// Twee toestellen kunnen tegelijk een lijst maken zonder elkaar te kennen; `playlist.create`
  /// negeert een id dat al bestaat (zie [LanStateStore.applyOps]), dus een botsing zou de tweede
  /// lijst stilletjes laten verdwijnen. Tijd plus toeval maakt dat onwaarschijnlijk genoeg.
  String _nieuwId() =>
      'pl${nu.toRadixString(36)}${_random.nextInt(0x100000).toRadixString(36).padLeft(4, '0')}';

  /// Een AI-lijst (ai_lijst.dart) bewaren of bijwerken: het voorstel [ai] (`AiLijstVoorstel.toJson`), de naam en de
  /// nummers die je al hebt ([eigen], gedeelde id's, in de volgorde van de lijst). Eén op, zodat een toestel nooit een
  /// half bijgewerkte lijst ziet.
  Future<void> zetAi(String id, {required Map<String, dynamic> ai, required String naam, required List<String> eigen}) async {
    final at = nu;
    final oud = _vanPc[id];
    await pasToe(
      [
        {'type': 'playlist.ai', 'id': id, 'ai': ai, 'name': naam, 'trackIds': eigen, 'at': at}
      ],
      vooruit: () {
        final p = _vanPc[id];
        if (p == null) return;
        p
          ..ai = ai
          ..name = naam
          ..trackIds = List.of(eigen)
          ..updatedAt = at;
      },
      terug: () {
        if (oud != null) _vanPc[id] = oud;
      },
    );
  }

  /// Maak een lijst en geef zijn id terug.
  Future<String> maak(String naam, {List<String> nummers = const []}) async {
    final id = _nieuwId();
    final at = nu;
    await pasToe(
      [
        {'type': 'playlist.create', 'id': id, 'name': naam, 'trackIds': nummers, 'at': at}
      ],
      vooruit: () => _vanPc[id] =
          Playlist(id: id, name: naam, trackIds: List.of(nummers), updatedAt: at),
      terug: () => _vanPc.remove(id),
    );
    return id;
  }

  Future<void> hernoem(String id, String naam) async {
    final oud = byId(id)?.name;
    await pasToe(
      [
        {'type': 'playlist.rename', 'id': id, 'name': naam, 'at': nu}
      ],
      vooruit: () => _vanPc[id]?.name = naam,
      terug: () => oud == null ? null : _vanPc[id]?.name = oud,
    );
  }

  /// Nummers erbij. Twee keer hetzelfde nummer in één lijst mag — dat is een echte wens, en de
  /// winkel ontdubbelt daarom ook niet.
  Future<void> voegToe(String id, List<String> nummers) async {
    if (nummers.isEmpty) return;
    await pasToe(
      [
        {'type': 'playlist.add', 'id': id, 'trackIds': nummers, 'at': nu}
      ],
      vooruit: () {
        final p = _vanPc[id];
        if (p != null) p.trackIds = [...p.trackIds, ...nummers];
      },
      terug: () {
        final p = _vanPc[id];
        if (p != null) {
          p.trackIds = [...p.trackIds]..removeRange(p.trackIds.length - nummers.length, p.trackIds.length);
        }
      },
    );
  }

  /// De hele inhoud vervangen — wat een herschikking of een verwijdering uit de lijst oplevert.
  ///
  /// `setTracks` en niet `remove`, want `remove` gooit ELKE kopie van dat id eruit; staat een nummer
  /// twee keer in je lijst en haal je er één weg, dan zouden ze allebei verdwijnen.
  Future<void> zetNummers(String id, List<String> nummers) async {
    final oud = byId(id)?.trackIds;
    await pasToe(
      [
        {'type': 'playlist.setTracks', 'id': id, 'trackIds': nummers, 'at': nu}
      ],
      vooruit: () => _vanPc[id]?.trackIds = List.of(nummers),
      terug: () => oud == null ? null : _vanPc[id]?.trackIds = List.of(oud),
    );
  }

  Future<void> wis(String id) async {
    final at = nu;
    await pasToe(
      [
        {'type': 'playlist.delete', 'id': id, 'at': at}
      ],
      vooruit: () => _vanPc[id]?.deletedAt = at,
      terug: () => _vanPc[id]?.deletedAt = null,
    );
  }

  /// De nummers van een lijst, opgezocht in de bibliotheek.
  ///
  /// Wat niet gevonden wordt valt weg in plaats van als gat te blijven staan: dat is een nummer dat
  /// je verwijderd hebt, en een lege regel in een afspeellijst kun je nergens mee.
  List<Track> nummersVan(Playlist p, Track? Function(String id) zoek) =>
      [for (final id in p.trackIds) if (zoek(id) case final t?) t];
}

/// Waar elke regel van [Afspeellijsten.nummersVan] in [ids] staat: regel i van het scherm is `ids[plekken[i]]`.
///
/// Het scherm slaat over wat niet gevonden wordt, dus regel en plek lopen uiteen zodra er een nummer verdwenen is. ✕ en
/// slepen rekenden met de regel als plek en raakten dan het verkeerde nummer (controle 06-12-2026).
List<int> plekkenVan(List<String> ids, Object? Function(String id) zoek) =>
    [for (var i = 0; i < ids.length; i++) if (zoek(ids[i]) != null) i];

/// [ids] zonder de regel [regel] van het scherm. Alleen die ene kopie: hetzelfde nummer twee keer is een echte wens.
List<String> idsZonderRegel(List<String> ids, List<int> plekken, int regel) {
  if (regel < 0 || regel >= plekken.length) return ids;
  return [...ids]..removeAt(plekken[regel]);
}

/// [ids] met regel [van] van het scherm naar [naar] gesleept (zoals `ReorderableListView.onReorder` ze geeft). Een
/// verdwenen nummer blijft waar het stond: herschikken mag zo'n regel niet stilletjes wegpoetsen.
List<String> idsVerschoven(List<String> ids, List<int> plekken, int van, int naar) {
  if (van < 0 || van >= plekken.length) return ids;
  final weg = plekken[van];
  final uit = [...ids];
  final x = uit.removeAt(weg);
  // De andere regels, met hun plek in [uit].
  final rest = [for (var k = 0; k < plekken.length; k++) if (k != van) plekken[k] > weg ? plekken[k] - 1 : plekken[k]];
  final doel = van < naar ? naar - 1 : naar;
  final waar = doel < 0
      ? (rest.isEmpty ? 0 : rest.first)
      : doel < rest.length
          ? rest[doel]
          : (rest.isEmpty ? uit.length : rest.last + 1);
  return uit..insert(waar, x);
}
