import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/wifi_scan_bloc.dart';

/// Tells the scan bloc whenever the app comes back to the front.
///
/// The phone may have joined another network, or the user may have changed a
/// permission in the system settings, while the app was away. Without this
/// the old verdict stayed on screen as if it were about the current Wi-Fi.
/// Whether a rescan is due is the bloc's decision.
class RescanOnResume extends StatefulWidget {
  const RescanOnResume({super.key, required this.child});

  final Widget child;

  @override
  State<RescanOnResume> createState() => _RescanOnResumeState();
}

class _RescanOnResumeState extends State<RescanOnResume> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () =>
          context.read<WifiScanBloc>().add(const WifiScanAppResumed()),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
