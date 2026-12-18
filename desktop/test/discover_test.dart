/// Ontdek vanaf drie artiesten uit de bibliotheek. Op opgenomen antwoorden, zie `hulp_deezer.dart`.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:debridmusic/recommend.dart';

import 'hulp_deezer.dart';

void main() {
  test('discover from library seeds', () async {
    final deezer = DeezerOpname();
    final r = await RecommendService(haal: deezer.haal).discover(['Adele', 'Michael Jackson', 'Daft Punk']);
    expect(deezer.onbekend, isEmpty);

    // Vier buren per zaad, twee nummers per buur: 24. Daft Punk heeft vijf buren in de opname (het toeval kiest er vier),
    // en "Die With A Smile" staat bij Lady Gaga én bij Bruno Mars: 23.
    final namen = [for (final t in r) '${t.artist} — ${t.title}'];
    expect(namen, hasLength(23));
    expect(namen.toSet(), hasLength(23), reason: 'geen nummer twee keer');
    expect(
        namen,
        containsAll([
          'Sam Smith — Stay With Me', // een buur van Adele
          'Stevie Wonder — Part-Time Lover', // van Michael Jackson
        ]));
    expect({for (final t in r) t.artist}.intersection({'Justice', 'Cassius', 'Fatboy Slim', 'The Chemical Brothers', 'Moby'}),
        hasLength(4), reason: 'vier van de vijf buren van Daft Punk');

    final perfect = r.singleWhere((t) => t.title == 'Perfect');
    expect(perfect.artist, 'Ed Sheeran');
    expect(perfect.artistId, 384236);
    expect(perfect.deezerId, 142986206);
    expect(perfect.seconds, 263);
    expect(perfect.album, '÷ (Deluxe)');
    expect(perfect.albumId, 15478674);
    expect(perfect.hasAlbum, isTrue);
    expect(perfect.rank, 930170);
    expect(perfect.cover, contains('/250x250-'));
    expect(perfect.preview, startsWith('https://cdnt-preview.dzcdn.net/'));
    expect(perfect.query, 'Ed Sheeran Perfect');
  });
}
