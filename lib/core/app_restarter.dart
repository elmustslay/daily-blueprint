import 'package:flutter/widgets.dart';

/// Rebuilds the entire widget tree (including the Riverpod [ProviderScope])
/// from scratch. Used after a full data import so every provider and screen
/// re-reads storage instead of showing stale in-memory state.
class AppRestarter extends StatefulWidget {
  final Widget child;

  /// Called right before the rebuild, e.g. to reload static caches.
  final VoidCallback? onBeforeRestart;

  const AppRestarter({super.key, required this.child, this.onBeforeRestart});

  static void restart(BuildContext context) {
    context.findAncestorStateOfType<_AppRestarterState>()?.restart();
  }

  @override
  State<AppRestarter> createState() => _AppRestarterState();
}

class _AppRestarterState extends State<AppRestarter> {
  Key _key = UniqueKey();

  void restart() {
    widget.onBeforeRestart?.call();
    setState(() => _key = UniqueKey());
  }

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(key: _key, child: widget.child);
  }
}
