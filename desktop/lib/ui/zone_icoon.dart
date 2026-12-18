/// Het icoon van een soort zone, overal waar een toestel of speaker genoemd wordt.
library;

import 'package:material_ui/material_ui.dart';

import '../cloud/device_identity.dart' show platformName;
import '../lan/zones.dart' show ZoneSoort, zoneSoortVoor;
import '../tv.dart' show isTv;

IconData zoneIcoon(ZoneSoort s) => switch (s) {
      ZoneSoort.pc => Icons.desktop_windows_rounded,
      ZoneSoort.mac => Icons.laptop_mac_rounded,
      ZoneSoort.gsm => Icons.smartphone_rounded,
      ZoneSoort.tablet => Icons.tablet_mac_rounded,
      ZoneSoort.tv => Icons.tv_rounded,
      ZoneSoort.speaker => Icons.speaker_rounded,
    };

/// Het icoon van het toestel waar je nu op kijkt. Bij "Afspelen op" stond er altijd een telefoon, ook op de tv
/// (18-12-2026). [platform] en [tv] zijn er voor de toets.
IconData eigenIcoon({required String naam, String? platform, bool? tv}) =>
    zoneIcoon(zoneSoortVoor(platform: platform ?? platformName(), naam: naam, tv: tv ?? isTv));
