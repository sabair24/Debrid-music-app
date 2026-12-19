// De waas over de foto in de kop van een artiestpagina: één lijst voor de echte kop én voor "Kop aanpassen".
//
// Het voorbeeld tekende tot 19-12-2026 zijn eigen kopie van deze lagen. Die liep uit de pas: de balk erboven was er één
// grijze strook in plaats van een verloop, en een wijziging aan de kop kwam er alleen in als iemand eraan dacht.
import 'package:material_ui/material_ui.dart';

import '../tv.dart' show kTvOverscan;
import 'kleuren.dart';
import 'vlak.dart' show randAchterDeBalk;

/// Hoe ver de naam, de feiten en de knoppen van de rand staan in een venster van [breedte] breed.
///
/// Plus de zijmarge van de tv. De artiestpagina geeft die niet mee, zodat de foto tot
/// de rand loopt; de tekst hoort wel binnen wat een tv laat zien. Elders is hij nul.
double kopMarge(double breedte, {required bool tv}) =>
    (breedte < 600 ? 18.0 : (breedte < 1280 ? 28.0 : 56.0)) + (tv ? kTvOverscan.left : 0);

/// Hoe hoog het logo van een artiest in de kop staat.
double kopLogoHoogte(double breedte, {required bool tv}) => tv || breedte < 600 ? 64.0 : (breedte >= 1280 ? 104.0 : 88.0);

/// De lagen, van onder naar boven, voor in de `Stack` met de foto. [balk] is het stuk achter de zwevende balk, [zacht] de
/// lichte rand achter de statusbalk van een gsm, en [schaal] hoeveel kleiner het voorbeeld getekend wordt.
List<Widget> kopWaas({required bool smal, required bool tv, required double balk, bool zacht = false, double schaal = 1}) => [
      // Een strook onderaan, zodat de foto in de pagina overloopt. Op een tv smal: er staat niets op.
      //
      // Daar lag tot 19-12-2026 een verloop over de HELE kop, in procenten: 27 % aan de bovenrand en 86 % op iets over de
      // helft. Gemaakt voor de donkere pagina, waar het een schaduw is; op een lichte is het witte mist over de artiest (Saber:
      // "veel te veel witte waas … moet altijd subtiel blijven"). De tekst staat nu naast de foto, zie `tvKopPlek`.
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        height: (tv ? 44 : (smal ? 170 : 160)) * schaal,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [paginaWaas(0x00), paginaWaas(0xDB), kAchtergrond],
              stops: const [0, .6, 1],
            ),
          ),
        ),
      ),
      // Achter de zwevende balk: de donkere rand die de pillen, de tellingen en de
      // vensterknoppen leesbaar houdt — zie [randAchterDeBalk]. Op een tv de zachte: daar staan de pillen op hun eigen glas.
      if (balk > 0) randAchterDeBalk(balk * schaal, zacht: zacht || tv),
      // En van links, zodat de letters altijd op een rustige ondergrond staan — ook als de
      // foto daar toevallig licht is. Niet op een tv: daar komt de foto pas op waar de tekst ophoudt ([kopRanden]).
      if (!smal && !tv)
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [paginaWaas(0xF0), paginaWaas(0xB8), paginaWaas(0x00)],
                stops: const [0, .38, .60],
              ),
            ),
          ),
        ),
    ];
