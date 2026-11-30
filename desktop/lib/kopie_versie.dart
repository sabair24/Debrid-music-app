// Van welke versie een kopie op dit toestel is, en wat er dan speelt (versies.dart, offline.dart).
//
// Saber, 30-11-2026, bij Trentemøller "Moan" op de gsm: "Waarom speelt hij niet de hoogste resolutie op gsm terwijl ik
// thuis ben? Ik heb 2 keer geprobeerd om standaard de LP te selecteren voor deze plaat, maar telkens keert hij weer naar
// cd op gsm ??? Fix!!"
//
// Wat er gebeurde:
// - Op de gsm stond een kopie van "Moan" uit de tijd dat de cd de enige versie was. Om 21:34 kwam de LP (24/96) binnen,
//   en om 21:43 koos Saber haar als standaard. De pc zag de gsm de LP in 24/96 spelen.
// - Diezelfde minuut haalde de gsm vanzelf een betere kopie (nieuw_op_toestel.dart): de LP in cd-kwaliteit. Die staat
//   onder de naam van het ANKER, de cd, want een kopie hoort bij het nummer.
// - En de speler speelde "de gekozen versie, behalve als er een kopie op dit toestel staat": dan het anker, en dus de
//   kopie. Thuis, met de pc ernaast, kreeg je zo 16/44,1 met het label "cd" — voor een opname die de LP is.
//
// De kopie draagt de handtekening van het bestand op de pc waaruit ze kwam ([OfflineTrack.geluid], `geluidVan`:
// bemonstering/diepte/duur/formaat). Daaraan is te zien van welke versie ze is.

/// Van welke versie de kopie is: het pad uit [handtekeningen] (het anker en zijn versies → hun handtekening) waarvan de
/// handtekening gelijk is aan die van de kopie ([geluid]). Wat nu gekozen is ([gekozen]) gaat voor bij een gelijke.
///
/// - Zonder handtekening (een kopie van vóór 02-11-2026): [gekozen]. Zo haalde `offline.adresVoor` haar ook, en zo
///   doet de rest van de app het ("een kopie van vóór de handtekening krijgt die van nu", main.dart).
/// - Past er geen (de pc kreeg intussen een betere kopie van het nummer, en de gsm heeft de oude): het [anker].
String versieVanKopie({
  required String? geluid,
  required String anker,
  required String gekozen,
  required Map<String, String> handtekeningen,
}) {
  if (geluid == null) return gekozen;
  if (handtekeningen[gekozen] == geluid) return gekozen;
  for (final e in handtekeningen.entries) {
    if (e.value == geluid) return e.key;
  }
  return anker;
}

/// Wat er voor een nummer speelt op dit toestel.
///
/// - Thuis ([thuis]: de pc bereikbaar, niet onderweg): de gekozen versie, van de pc — in de resolutie van je thuis-stand.
///   Saber, 27-10-2026: "thuis het origineel".
/// - Onderweg of zonder pc, met een kopie: de versie die IN de kopie zit ([kopieVan]). Dan klopt ook wat er op het
///   scherm staat: "vinyl", niet "cd".
/// - Zonder kopie: de gekozen versie.
String speelPadHier({required String gekozen, required String? kopieVan, required bool thuis}) =>
    kopieVan == null || thuis ? gekozen : kopieVan;
