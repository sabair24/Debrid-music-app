// Verifies the Deezer catalog flow: search artist → albums → album tracks.
// Op opgenomen antwoorden, zie `hulp_deezer.dart`.
import 'package:flutter_test/flutter_test.dart';
import 'package:debridmusic/catalog.dart';

import 'hulp_deezer.dart';

void main() {
  test('artist -> albums -> tracks', () async {
    final deezer = DeezerOpname();
    final c = CatalogService(haalVoorToets: deezer.haal);

    final artists = await c.searchArtists('michael jackson');
    // De naamgenoot (248 fans) staat bij Deezer als laatste van de vier; een exacte naam gaat voor, dan de fans.
    expect([for (final a in artists) a.id], [259, 373427811, 166, 75332]);
    expect(artists.first.name, 'Michael Jackson');
    expect(artists.first.albumCount, 39);
    expect(artists.first.picture,
        'https://cdn-images.dzcdn.net/images/artist/97fae13b2b30e4aec2e8c9e0c7839d92/500x500-000000-80-0-0.jpg');

    final albums = await c.artistAlbums(artists.first.id);
    expect([for (final a in albums) '${a.title} [${a.year}]'], [
      'Michael: Songs From The Motion Picture [2026]',
      'Love Never Felt So Good (Fedde Le Grand Remix Radio Edit) [2025]',
      'Thriller 40 [2022]',
      'Scream [2017]',
      'Thriller [1983]',
    ], reason: 'nieuwste eerst');
    expect([for (final a in albums) a.isSingle], [false, true, false, false, false]);

    final (album, tracks) = await c.albumTracks(albums.first.id);
    expect(album?.title, 'Michael: Songs From The Motion Picture');
    expect(album?.cover, contains('/500x500-'));
    expect(album?.artiest, 'Michael Jackson');
    expect(album?.trackCount, 13);
    expect(tracks, hasLength(13));
    expect(tracks.first.id, 3967022511);
    expect(tracks.first.title, "I'll Be There");
    expect(tracks.first.artist, 'Jackson 5', reason: 'de artiest van het nummer, niet die van de plaat');
    expect(tracks.first.durationSec, 236);
    expect(tracks.first.durationLabel, '3:56');
    expect(tracks.last.title, 'Bad (2012 Remaster)');
    // `/album/{id}` geeft geen `track_position` mee; de albumpagina telt dan zelf (`_numberOf` in main.dart).
    expect({for (final t in tracks) t.position}, {0});

    expect(deezer.onbekend, isEmpty);
  });
}
