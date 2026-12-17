/// De woorden die Material zelf zet, in het Nederlands.
///
/// De app zette er geen, en dan zijn ze Engels: "Back" bij de pijl van elk scherm met een gewone bovenbalk (gezien op de
/// Shield, 17-12-2026: daar staat dat woord onder de knop), en "Copy" en "Paste" in het menu van een tekstveld. Alleen de
/// woorden die in deze app te zien zijn; de rest blijft wat Material geeft, want datumkiezers en tabellen zijn er niet.
library;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

class NlWoorden extends DefaultMaterialLocalizations {
  const NlWoorden();

  static const LocalizationsDelegate<MaterialLocalizations> delegate = _NlDelegate();

  @override
  String get backButtonTooltip => 'Terug';
  @override
  String get closeButtonTooltip => 'Sluiten';
  @override
  String get closeButtonLabel => 'Sluiten';
  @override
  String get deleteButtonTooltip => 'Verwijderen';
  @override
  String get moreButtonTooltip => 'Meer';
  @override
  String get showMenuTooltip => 'Menu tonen';
  @override
  String get openAppDrawerTooltip => 'Menu openen';
  @override
  String get cancelButtonLabel => 'Annuleren';
  @override
  String get copyButtonLabel => 'Kopiëren';
  @override
  String get cutButtonLabel => 'Knippen';
  @override
  String get pasteButtonLabel => 'Plakken';
  @override
  String get selectAllButtonLabel => 'Alles selecteren';
  @override
  String get modalBarrierDismissLabel => 'Sluiten';
}

class _NlDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const _NlDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) => SynchronousFuture(const NlWoorden());

  @override
  bool shouldReload(_NlDelegate old) => false;
}
