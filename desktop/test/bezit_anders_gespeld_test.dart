/// Wat je al hebt, telt ook als het anders gespeld is: met of zonder accent, met of zonder spatie of punt.
///
/// Saber, 29-12-2026: *"hier bij ontdek wordt maria van ricky martin voorgesteld, maar die heb ik al in men bibliotheek, de
/// app moet dit beter bekijken."* In de bibliotheek staat "Maria", Deezer schrijft "María". `recNorm` gooide elke letter met
/// een accent weg ("mara") in plaats van hem om te zetten. Diezelfde dag stonden er nog twee in de lijst die Saber al had:
/// "Groove Zone" (in de bibliotheek "GrooveZone") en "C.M." ("Cm"), en in de voorraad van Aanbevolen "Tom Petty And The
/// Heartbreakers" ("Tom Petty").
library;

import 'package:debridmusic/models.dart';
import 'package:debridmusic/ontdek.dart';
import 'package:debridmusic/recommend.dart';
import 'package:flutter_test/flutter_test.dart';

Track _eigen(String artiest, String titel) => Track(path: '/m/$titel.flac', title: titel, artist: artiest, album: 'A');

/// Houdt Ontdek (over `inBezit`) én Aanbevolen (over `nogNietInBezit`) dit tegen als je [eigen] hebt?
({bool ontdek, bool aanbevolen}) _tegen((String, String) eigen, (String, String) voorstel) => (
  ontdek: inBezit({...bezitSleutelsVan(eigen.$1, eigen.$2)}, voorstel.$1, voorstel.$2),
  aanbevolen: nogNietInBezit(
    [RecTrack(voorstel.$1, voorstel.$2, null, seconds: 200)],
    bezitSleutels([_eigen(eigen.$1, eigen.$2)]),
  ).isEmpty,
);

const _allebei = (ontdek: true, aanbevolen: true);
const _geen = (ontdek: false, aanbevolen: false);

void main() {
  test('DE KERN: "María" is "Maria", en andersom', () {
    expect(_tegen(('Ricky Martin', 'Maria'), ('Ricky Martin', 'María')), _allebei);
    expect(_tegen(('Ricky Martin', 'María'), ('Ricky Martin', 'Maria')), _allebei);
  });

  test('een accent in een andere taal of in de artiest', () {
    expect(_tegen(('Mylène Farmer', 'Désenchantée'), ('Mylene Farmer', 'Desenchantee')), _allebei);
    expect(_tegen(('Jason Derülo', 'Whatcha Say'), ('Jason Derulo', 'Whatcha Say')), _allebei);
    expect(_tegen(('Nena', 'Über Mich'), ('Nena', 'Uber Mich')), _allebei);
  });

  test('een artiest met of zonder spatie en punt', () {
    expect(_tegen(('GrooveZone', 'Eisbaer'), ('Groove Zone', 'Eisbaer')), _allebei);
    expect(_tegen(('Cm', 'Dream Universe'), ('C.M.', 'Dream Universe')), _allebei);
  });

  test('een artiest met zijn groep of gast erbij, aan beide kanten', () {
    const kerst = 'Christmas All Over Again';
    expect(_tegen(('Tom Petty', kerst), ('Tom Petty And The Heartbreakers', kerst)), _allebei);
    expect(_tegen(('Elton John, Tim Rice', 'Hakuna'), ('Elton John', 'Hakuna')), _allebei);
    expect(_tegen(('Dua Lipa', 'Houdini'), ('Elton John & Dua Lipa', 'Houdini')), _allebei);
  });

  test('een ander nummer of een andere artiest blijft gewoon een voorstel', () {
    expect(_tegen(('Ricky Martin', 'Maria'), ('Ricky Martin', 'Marcia Baila')), _geen);
    expect(_tegen(('Ricky Martin', 'Maria'), ('Blondie', 'Maria')), _geen);
    expect(_tegen(('Fire', 'September'), ('Water', 'September')), _geen);
  });

  test('wat al in de bewaarde lijst stond, blijft herkend: de sleutel van vroeger had spaties in de artiest', () {
    final weg = OntdekWeg.fromJson({
      'versie': 1,
      'weg': {
        'maroon 5|animals': {'ms': 5, 'a': 'maroon 5', 'n': 'Maroon 5 — Animals'},
      },
    });
    expect(weg.nummers, contains(ontdekSleutel('Maroon 5', 'Animals')));
    expect(getoondUitJson({'jeff buckley|loveryou': 7, 'fout': 'x'}), {'jeffbuckley|loveryou': 7});
  });
}
