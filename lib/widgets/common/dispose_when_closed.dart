import 'package:flutter/widgets.dart';

//===================================================
// DISPOSE WHEN CLOSED
//
// Owns things such as TextEditingControllers that a
// dialog or bottom sheet uses, and disposes them when the
// dialog or sheet is really gone: after its closing
// animation, not the moment `await showDialog(...)` /
// `await showModalBottomSheet(...)` returns.
//
// Disposing them at that moment is too early: the route is
// still sliding or fading out (and the keyboard closing
// makes it rebuild), so its TextField uses a disposed
// controller, its clean-up fails half way, and Flutter
// shows the red "'_dependents.isEmpty': is not true" screen.
//
//   builder: (_) => DisposeWhenClosed(
//     disposables: <ChangeNotifier>[controller],
//     child: AlertDialog(...),
//   ),
//===================================================

class DisposeWhenClosed extends StatefulWidget {
  const DisposeWhenClosed({
    super.key,
    required this.disposables,
    required this.child,
  });

  /// Disposed once this widget leaves the screen for good.
  final List<ChangeNotifier> disposables;

  final Widget child;

  @override
  State<DisposeWhenClosed> createState() => _DisposeWhenClosedState();
}

class _DisposeWhenClosedState extends State<DisposeWhenClosed> {
  @override
  void dispose() {
    // The fields inside were removed first (children go
    // before their parents), so nothing uses these anymore.
    for (final ChangeNotifier disposable in widget.disposables) {
      disposable.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
