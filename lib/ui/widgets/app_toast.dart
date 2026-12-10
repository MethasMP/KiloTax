import 'dart:async';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/theme/app_typography.dart';

/// OS-adaptive transient Toast notification.
/// - iOS: Top floating pill under the Status Bar / Dynamic Island.
/// - Android: Bottom floating pill above the navigation bar.
class AppToast {
  static OverlayEntry? _activeEntry;
  static Timer? _dismissTimer;

  static void show(
    BuildContext context,
    String message, {
    bool isError = false,
    Duration? duration,
    bool? isTop,
  }) {
    final effectiveDuration =
        duration ?? Duration(seconds: isError ? 4 : 3);
    _dismissTimer?.cancel();
    _activeEntry?.remove();
    _activeEntry = null;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final viewPadding = MediaQuery.viewPaddingOf(overlay.context);
    final effectiveIsTop =
        isTop ?? (Theme.of(context).platform == TargetPlatform.iOS);

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => _ToastOverlay(
        message: message,
        isError: isError,
        isTop: effectiveIsTop,
        topOffset: viewPadding.top + 10,
        bottomOffset: viewPadding.bottom + 24,
        onDismiss: () {
          if (_activeEntry == entry) {
            _dismissTimer?.cancel();
            _dismissTimer = null;
            _activeEntry?.remove();
            _activeEntry = null;
          }
        },
        onDispose: () => _onOverlayDisposed(entry),
      ),
    );

    _activeEntry = entry;
    overlay.insert(entry);

    _dismissTimer = Timer(effectiveDuration, () {
      if (_activeEntry == entry) {
        _dismissTimer = null;
        _activeEntry?.remove();
        _activeEntry = null;
      }
    });
  }

  static void _onOverlayDisposed(OverlayEntry entry) {
    if (_activeEntry == entry) {
      _dismissTimer?.cancel();
      _dismissTimer = null;
      _activeEntry = null;
    }
  }
}

class _ToastOverlay extends StatefulWidget {
  final String message;
  final bool isError;
  final bool isTop;
  final double topOffset;
  final double bottomOffset;
  final VoidCallback onDismiss;
  final VoidCallback onDispose;

  const _ToastOverlay({
    required this.message,
    required this.isError,
    required this.isTop,
    required this.topOffset,
    required this.bottomOffset,
    required this.onDismiss,
    required this.onDispose,
  });

  @override
  State<_ToastOverlay> createState() => _ToastOverlayState();
}

class _ToastOverlayState extends State<_ToastOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _opacity = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _slide = Tween<Offset>(
      begin: Offset(0, widget.isTop ? -0.35 : 0.35),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _controller.forward();
  }

  @override
  void dispose() {
    widget.onDispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bgColor =
        widget.isError ? const Color(0xFFDC2626) : const Color(0xFF111827);
    final icon =
        widget.isError ? LucideIcons.circleAlert : LucideIcons.circleCheck;

    return Positioned(
      top: widget.isTop ? widget.topOffset : null,
      bottom: widget.isTop ? null : widget.bottomOffset,
      left: 20,
      right: 20,
      child: IgnorePointer(
        ignoring: false,
        child: Material(
          color: Colors.transparent,
          child: Center(
            child: FadeTransition(
              opacity: _opacity,
              child: SlideTransition(
                position: _slide,
                child: GestureDetector(
                  onTap: widget.onDismiss,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 380),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 11),
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 16, color: Colors.white),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            widget.message,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.secondary.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
