import 'package:flutter/material.dart';

/// Isolates `MediaQuery.viewInsetsOf(context).bottom` into a leaf widget so
/// keyboard animations only update padding instead of rebuilding the entire
/// sheet or form subtree on every frame.
class KeyboardInsetPadding extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry basePadding;

  const KeyboardInsetPadding({
    super.key,
    required this.child,
    this.basePadding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: basePadding.add(EdgeInsets.only(bottom: bottomInset)),
      child: child,
    );
  }
}
