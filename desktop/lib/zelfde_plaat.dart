/// Is wat een bron teruggeeft wel de plaat die jij hebt?
///
/// Saber, 01-01-2027: *janet.* (1993) kreeg het boekje, het jaartal en de tracklijst van *Janet Jackson* (1982). Van 1634 albums
/// hingen er 76 aan een lijst zonder één nummer van Saber, en op een paar na was dat telkens een andere plaat.
library;

import 'album_facts.dart';
import 'album_facts_resolver.dart' show zoekTitelsVoorFeiten;
import 'completeness.dart';
import 'editions.dart';
import 'models.dart';
import 'mojibake.dart';
import 'organize.dart' show normKey;
import 'toewijzing.dart' show kernAfstand;

/// Noemen deze twee titels dezelfde plaat? Een andere uitgave mag, een ander deel van een reeks niet.
bool zelfdePlaatTitel(String mijn, String hunne) {
  final a = normKey(mijn), b = normKey(hunne);
  if (a.isEmpty || b.isEmpty) return mijn.trim().toLowerCase() == hunne.trim().toLowerCase();
  if (a == b) return true;
  final x = _delen(a), y = _delen(b);
  if (x.isNotEmpty && y.isNotEmpty && !(x.length == y.length && x.containsAll(y))) return false;
  return plaatVormen(mijn).intersection(plaatVormen(hunne)).isNotEmpty;
}

/// "Volume 2" telt, "2015 Remaster" niet.
Set<String> _delen(String s) => {for (final m in RegExp(r'\b\d{1,3}\b').allMatches(s)) m[0]!};

/// De titel met en zonder wat er achter staat. Twee platen op één cd heten "This Time I'm Swingin'! / Pretty Baby".
Set<String> plaatVormen(String titel) => {
      for (final t in {titel, ...titel.split(' / ')})
        for (final v in [t, ...zoekTitelsVoorFeiten(t)])
          if (normKey(v).isNotEmpty) normKey(v),
    };

/// Kan deze plaat van [artiest] zijn? "Het Beste Van" van Bart Kaëll is niet die van Isabelle A.
bool zelfdePlaatArtiest(String artiest, String album, String hunne) {
  final h = _woorden(hunne), m = {..._woorden(artiest), ..._woorden(album)};
  return h.isEmpty || m.isEmpty || isVerzamelArtiest(hunne) || h.any(m.contains);
}

bool isVerzamelArtiest(String artiest) => normKey(artiest).startsWith('various');

const _lidwoorden = {'the', 'de', 'het', 'een', 'les', 'le', 'la', 'and', 'en', 'et', 'of', 'van', 'feat', 'dj'};

Set<String> _woorden(String s) => {
      for (final w in normKey(s).split(' '))
        if (w.length > 1 && !_lidwoorden.contains(w)) w,
    };

/// Zo anders mag een titel gespeld zijn: "Scared of Yourself" staat bij MusicBrainz als "Scared Up Yourself".
const _spelling = .25;

final _haakjes = RegExp(r'[(\[][^)\]]*[)\]]');

/// Staat er minstens één nummer van [album] op deze lijst?
bool staatErop(List<ChoiceTrack> lijst, Album album) {
  // Bijna altijd is dit genoeg; de rest is zwaarder en gaat over het handjevol dat overblijft.
  String kaal(String s) => normKey(s.replaceAll(_haakjes, ' '));
  final titels = {for (final r in lijst) kaal(r.title)}..remove('');
  if (album.tracks.any((t) => titels.contains(kaal(t.title)))) return true;
  if (matchAlbumTracks(lijst, album.tracks, album.artist, album: album.title).matched > 0) return true;
  String gelijk(String s) => unmojibake(s).replaceAll('&', ' and ');
  return lijst.any((r) => album.tracks.any((t) => kernAfstand(gelijk(r.title), gelijk(t.title)) <= _spelling));
}

/// Gaan de bewaarde gegevens over een andere plaat? Wat jij vastzette blijft, en wat de app aan het geluid hoorde ook.
bool vanAnderePlaat(AlbumFacts? feiten, Album album, {String? pinnedMbid, int? pinned}) {
  if (feiten == null || feiten.isEmpty || feiten.source == 'AcoustID') return false;
  if ((pinnedMbid ?? '').isNotEmpty && feiten.mbid == pinnedMbid) return false;
  if (pinned != null && feiten.discogsRelease == pinned) return false;
  // De veeg vraagt dit bij elke wijziging voor al je albums.
  final titels = Object.hash(album.title, album.artist, Object.hashAll([for (final t in album.tracks) t.title]));
  final al = _geweten[feiten];
  if (al != null && al.$1 == titels) return al.$2;
  final ander = !staatErop(feiten.tracklist, album);
  _geweten[feiten] = (titels, ander);
  return ander;
}

final _geweten = Expando<(int, bool)>();

/// Een uitgave van Discogs met meer schijven, terwijl al jouw nummers op één ervan staan? Dan kan het een bundel van twee platen
/// zijn. Van de 474 albums die Discogs beschrijft zijn dat er zo'n dertig.
bool uitEenBundel(AlbumFacts feiten, Album album) {
  if (feiten.source != 'Discogs') return false;
  String schijf(ChoiceTrack t) => RegExp(r'^(\d+)-').firstMatch(t.position)?.group(1) ?? '${t.disc}';
  final per = <String, List<ChoiceTrack>>{};
  for (final t in feiten.tracklist) {
    (per[schijf(t)] ??= []).add(t);
  }
  return per.length > 1 && per.values.where((l) => staatErop(l, album)).length == 1;
}
