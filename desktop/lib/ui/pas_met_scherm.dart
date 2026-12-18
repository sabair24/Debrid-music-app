import 'package:flutter/widgets.dart';

/// Bouwt [child] pas als er een scherm is, en laat hem daarna staan.
///
/// Voor de tv: daar draait de app ook zonder scherm, als dienst die muziek ontvangt (Ontvanger.kt), en dan hoort er geen
/// hele interface klaar te staan waar niemand naar kijkt (Saber, 18-12-2026). Opent iemand de app, dan is dit dezelfde
/// opbouw als bij een gewone start.
class PasMetScherm extends StatefulWidget {
  const PasMetScherm({super.key, required this.child});

  final Widget child;

  /// Is er nu een scherm? Zonder activiteit zegt Android niets (null) of "los" (detached).
  static bool get erIsEen => switch (WidgetsBinding.instance.lifecycleState) {
        AppLifecycleState.resumed || AppLifecycleState.inactive => true,
        _ => false,
      };

  @override
  State<PasMetScherm> createState() => _PasMetSchermState();
}

class _PasMetSchermState extends State<PasMetScherm> {
  AppLifecycleListener? _luister;
  late bool _nu = PasMetScherm.erIsEen;

  @override
  void initState() {
    super.initState();
    if (_nu) return;
    _luister = AppLifecycleListener(onStateChange: (_) {
      if (_nu || !PasMetScherm.erIsEen) return;
      _luister?.dispose();
      _luister = null;
      setState(() => _nu = true);
    });
  }

  @override
  void dispose() {
    _luister?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _nu ? widget.child : const SizedBox.shrink();
}
