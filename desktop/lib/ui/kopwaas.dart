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
      // Het verloop hieronder begint ONDER de balk, niet bovenaan het vak. Het is afgesteld op
      // waar de naam en de knoppen staan, en die schuiven met [balk] mee omlaag — dus
      // zakt het verloop mee, en is alles onder de balk precies wat het was.
      //
      // Dat verloop rekent in PROCENTEN van de kop, en dat was de lege ruimte uit Sabers schermafdruk: een
      // hogere kop kreeg evenveel meer vervaagd niets. Het blijft alleen op een tv, waar de kop vast is.
      // Elders een vaste strook onderaan, achter de knoppen: hoger is meer foto.
      if (tv)
        Positioned(
          top: balk * schaal,
          left: 0,
          right: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              // Eén sterkte, en dat is de lichte. Hier stonden er twee — een donkere voor
              // artiesten zónder uitgeknipte figuur, omdat de foto dan zelf het onderwerp werd.
              // Nu er nooit meer een figuur voor staat zou die donkere de norm worden, en dat
              // is niet wat gevraagd is: "hou enkel de achtergrond image in volle breedte lijk
              // het is" — en zoals het IS, is deze. De leesbaarheid van de naam hangt niet aan
              // dit verloop maar aan het verloop van links hieronder.
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  paginaWaas(0x44, donker: Colors.black),
                  paginaWaas(0x66, donker: Colors.black),
                  paginaWaas(0xDB),
                  kAchtergrond,
                  kAchtergrond,
                ],
                // De laatste kleur TWEE keer, en dat is de reden: met één stop op 1 is de
                // onderrand pas op de allerlaatste rij dekkend, en dan blijft er van de foto
                // een paar procent over dat als een streep over het scherm loopt. Vanaf .92 is
                // het gewoon de achtergrond.
                stops: const [0, .30, .58, .92, 1],
              ),
            ),
          ),
        )
      else
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: (smal ? 170 : 160) * schaal,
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
      // vensterknoppen leesbaar houdt — zie [randAchterDeBalk]. Hij eindigt op de 27 procent
      // waar het verloop hierboven begint, zodat er geen naad over de foto loopt.
      // Op het oude verloop uitkomen alleen op een tv: elders ligt er onder de balk gewoon foto.
      if (balk > 0) randAchterDeBalk(balk * schaal, naarWaas: tv, zacht: zacht),
      // En van links, zodat de letters altijd op een rustige ondergrond staan — ook als de
      // foto daar toevallig licht is.
      if (!smal)
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                // Sterker dan op een tv: zonder het verloop over de hele kop draagt dit alleen de tekst.
                colors: tv
                    ? [kAchtergrond, paginaWaas(0x59), paginaWaas(0x00)]
                    : [paginaWaas(0xF0), paginaWaas(0xB8), paginaWaas(0x00)],
                stops: tv ? const [0, .44, .74] : const [0, .38, .60],
              ),
            ),
          ),
        ),
    ];
