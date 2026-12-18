/// Online zoeken: wat er van een Deezer-antwoord overblijft. Op opgenomen antwoorden, zie `hulp_deezer.dart`.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:debridmusic/catalog.dart';

import 'hulp_deezer.dart';

void main() {
  test('searchAlbums returns albums with artist + cover', () async {
    final deezer = DeezerOpname();
    final r = await CatalogService(haalVoorToets: deezer.haal).searchAlbums('daft punk');
    print('albums: ${r.length}; first=${r.isEmpty ? "-" : "${r.first.artist} — ${r.first.album.title} (cover=${r.first.album.cover != null})"}');
    expect(deezer.onbekend, isEmpty);
    expect([for (final h in r) h.album.title], ['Homework', 'Random Access Memories', 'Around the World', 'Da Funk']);
    expect({for (final h in r) h.artist}, {'Daft Punk'});
    expect([for (final h in r) h.album.recordType], ['album', 'album', 'ep', 'single']);
    expect(r.first.album.id, 301775);
    expect(r.first.album.trackCount, 16);
    expect(r.first.album.artiest, 'Daft Punk');
    expect(r.first.album.cover,
        'https://cdn-images.dzcdn.net/images/cover/b870579c8650cd59b1cce656dde2ef17/500x500-000000-80-0-0.jpg',
        reason: 'cover_big, niet de kleinere cover_medium');
  });

  test('searchTracks returns tracks with artist', () async {
    final deezer = DeezerOpname();
    final r = await CatalogService(haalVoorToets: deezer.haal).searchTracks('one more time daft punk');
    print('tracks: ${r.length}; first=${r.isEmpty ? "-" : "${r.first.artist} — ${r.first.title}"}');
    expect(deezer.onbekend, isEmpty);
    // De korte radioversie staat twee keer in het antwoord (single en "Musique, Vol. 1") en hier één keer.
    expect([for (final h in r) '${h.artist} — ${h.title}'], [
      'Daft Punk — One More Time',
      'Daft Punk — One More Time (Short Radio Edit)',
      'Daft Punk — One More Time (12 Mix)',
      'Daft Funk — One More Time (Radio Edit)',
    ]);
    final t = r.first;
    expect(t.query, 'Daft Punk One More Time');
    // De downloadknop in Online zoeken filtert op looptijd en album (20-10-2026).
    expect([for (final h in r) h.seconden], [320, 235, 480, 321]);
    expect([for (final h in r) h.album], ['Discovery', 'One More Time', 'One More Time', 'One More Time']);
    expect(t.cover,
        'https://cdn-images.dzcdn.net/images/cover/5718f7c81c27e0b2417e2a4c45224f8a/250x250-000000-80-0-0.jpg');
    expect(t.artistId, 27);
    expect(t.artistPicture, contains('/500x500-'));
    expect(t.preview, startsWith('https://cdnt-preview.dzcdn.net/'));
  });
}
