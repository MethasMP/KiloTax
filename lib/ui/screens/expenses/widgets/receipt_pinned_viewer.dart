import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/layout/viewport_budget.dart';
import '../../../../core/theme/app_color.dart';
import '../../../../core/theme/app_motion.dart';
import '../../../../core/theme/app_space.dart';
import '../../../../core/theme/app_typography.dart';

/// Collapsible, pinch-to-zoom receipt image viewer pinned at the top of
/// expense review and detail screens.
///
/// Preserves [ValueKey('receipt-photo-card')] on the outer card and
/// [ValueKey('inspect-receipt-photo')] on the viewer tap target.
class ReceiptPinnedViewer extends StatefulWidget {
  final String? receiptPath;
  final List<String> pagePaths;
  final VoidCallback? onFullScreenZoom;
  final VoidCallback? onReplacePhoto;
  final bool initiallyExpanded;

  const ReceiptPinnedViewer({
    super.key,
    this.receiptPath,
    this.pagePaths = const [],
    this.onFullScreenZoom,
    this.onReplacePhoto,
    this.initiallyExpanded = false,
  });

  @override
  State<ReceiptPinnedViewer> createState() => _ReceiptPinnedViewerState();
}

class _ReceiptPinnedViewerState extends State<ReceiptPinnedViewer> {
  late bool _isExpanded = widget.initiallyExpanded;
  int _activePageIndex = 0;
  final TransformationController _transformationController =
      TransformationController();

  List<String> get _effectivePages {
    final pages = widget.pagePaths
        .where((path) => path.trim().isNotEmpty)
        .toList(growable: false);
    if (pages.isNotEmpty) return pages;
    final single = widget.receiptPath?.trim();
    if (single != null && single.isNotEmpty) return [single];
    return const [];
  }

  @override
  void didUpdateWidget(covariant ReceiptPinnedViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final count = _effectivePages.length;
    if (_activePageIndex >= count && count > 0) {
      _activePageIndex = count - 1;
      _transformationController.value = Matrix4.identity();
    }
  }

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  double _collapsedHeightFor(ViewportBudget budget) => switch (budget.density) {
        DensityTier.micro => 52.0,
        DensityTier.compact => 54.0,
        DensityTier.regular => 56.0,
        DensityTier.spacious => 58.0,
      };

  void _toggleExpanded() {
    AppHaptic.select();
    setState(() {
      _isExpanded = !_isExpanded;
      if (!_isExpanded) {
        _transformationController.value = Matrix4.identity();
      }
    });
  }

  void _selectPage(int index) {
    if (index == _activePageIndex) return;
    AppHaptic.select();
    setState(() {
      _activePageIndex = index;
      _transformationController.value = Matrix4.identity();
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = _effectivePages;
    final hasImage = pages.isNotEmpty;
    final activePath =
        hasImage ? pages[_activePageIndex.clamp(0, pages.length - 1)] : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final budget = ViewportBudget.fromConstraints(context, constraints);
        final collapsedHeight = _collapsedHeightFor(budget);
        final expandedHeight = math.max(
          collapsedHeight,
          math.min(
            budget.maxHeight.isFinite ? budget.maxHeight * 0.55 : 420.0,
            420.0,
          ),
        );
        final viewerHeight = _isExpanded ? expandedHeight : collapsedHeight;

        return Container(
          key: const ValueKey('receipt-photo-card'),
          decoration: BoxDecoration(
            color: AppColor.surfaceNavy,
            borderRadius: R.cardR,
            border: Border.all(color: AppColor.navyLine),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!hasImage)
                _EmptyReceiptState(
                  budget: budget,
                  onAttachPhoto: widget.onReplacePhoto,
                )
              else ...[
                AnimatedContainer(
                  duration: AppMotion.respecting(context, AppMotion.state),
                  curve: AppMotion.enterCurve,
                  height: viewerHeight,
                  color: AppColor.surfaceNavy,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      GestureDetector(
                        key: const ValueKey('inspect-receipt-photo'),
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onFullScreenZoom ?? _toggleExpanded,
                        child: _isExpanded
                            ? InteractiveViewer(
                                transformationController:
                                    _transformationController,
                                minScale: 1.0,
                                maxScale: 4.0,
                                boundaryMargin: const EdgeInsets.all(S.lg),
                                child: Center(
                                  child: Image.file(
                                    File(activePath!),
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Icon(
                                          LucideIcons.imageOff,
                                          color: AppColor.onNavyMuted,
                                          size: 28,
                                        ),
                                        const SizedBox(height: S.sm),
                                        Text(
                                          'Receipt image unavailable',
                                          style: AppType.secondary.copyWith(
                                            color: AppColor.onNavyMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              )
                            : Center(
                                child: Image.file(
                                  File(activePath!),
                                  cacheHeight: (collapsedHeight *
                                          MediaQuery.devicePixelRatioOf(
                                              context))
                                      .ceil(),
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(
                                        LucideIcons.imageOff,
                                        color: AppColor.onNavyMuted,
                                        size: 28,
                                      ),
                                      const SizedBox(height: S.sm),
                                      Text(
                                        'Receipt image unavailable',
                                        style: AppType.secondary.copyWith(
                                          color: AppColor.onNavyMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                      ),
                      if (pages.length > 1)
                        Positioned(
                          left: S.md,
                          top: S.sm,
                          child: _MultiPageIndicator(
                            currentIndex: _activePageIndex,
                            pageCount: pages.length,
                            onPrevious: _activePageIndex > 0
                                ? () => _selectPage(_activePageIndex - 1)
                                : null,
                            onNext: _activePageIndex < pages.length - 1
                                ? () => _selectPage(_activePageIndex + 1)
                                : null,
                          ),
                        ),
                      Positioned(
                        right: S.md,
                        top: S.sm,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.onFullScreenZoom != null) ...[
                              _OverlayActionButton(
                                tooltip: 'Full-screen zoom',
                                icon: LucideIcons.maximize2,
                                onPressed: widget.onFullScreenZoom!,
                              ),
                              const SizedBox(width: S.sm),
                            ],
                            _OverlayActionButton(
                              tooltip: _isExpanded
                                  ? 'Collapse receipt'
                                  : 'Expand receipt',
                              icon: _isExpanded
                                  ? LucideIcons.chevronUp
                                  : LucideIcons.chevronDown,
                              onPressed: _toggleExpanded,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                _ViewerFooterBar(
                  isExpanded: _isExpanded,
                  onToggleExpanded: _toggleExpanded,
                  onReplacePhoto: widget.onReplacePhoto,
                  onFullScreenZoom: widget.onFullScreenZoom,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _EmptyReceiptState extends StatelessWidget {
  final ViewportBudget budget;
  final VoidCallback? onAttachPhoto;

  const _EmptyReceiptState({required this.budget, this.onAttachPhoto});

  @override
  Widget build(BuildContext context) {
    final stackAction = budget.isAccessibilityText || budget.isNarrow;
    final headerRow = Row(
      children: [
        Container(
          padding: const EdgeInsets.all(S.md),
          decoration: BoxDecoration(
            color: AppColor.navyRaised,
            borderRadius: R.controlR,
          ),
          child: const Icon(
            LucideIcons.receipt,
            color: AppColor.onNavyMuted,
            size: 20,
          ),
        ),
        const SizedBox(width: S.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'No receipt attached',
                style: AppType.cardTitle.copyWith(color: AppColor.onNavy),
              ),
              const SizedBox(height: S.xxs),
              Text(
                'Scan to fill in details or enter them below.',
                style: AppType.secondary.copyWith(
                  color: AppColor.onNavyMuted,
                ),
              ),
            ],
          ),
        ),
        if (!stackAction && onAttachPhoto != null) ...[
          const SizedBox(width: S.sm),
          _AttachReceiptButton(onPressed: onAttachPhoto!),
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.all(S.lg),
      child: stackAction && onAttachPhoto != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                headerRow,
                const SizedBox(height: S.md),
                _AttachReceiptButton(onPressed: onAttachPhoto!),
              ],
            )
          : headerRow,
    );
  }
}

class _AttachReceiptButton extends StatelessWidget {
  final VoidCallback onPressed;

  const _AttachReceiptButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: AppColor.brand,
        foregroundColor: AppColor.onNavy,
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(
          horizontal: S.md,
          vertical: S.sm,
        ),
        shape: RoundedRectangleBorder(borderRadius: R.controlR),
      ),
      icon: const Icon(LucideIcons.camera, size: 16),
      label: const Text('Attach receipt'),
    );
  }
}

class _MultiPageIndicator extends StatelessWidget {
  final int currentIndex;
  final int pageCount;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  const _MultiPageIndicator({
    required this.currentIndex,
    required this.pageCount,
    this.onPrevious,
    this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: S.xs, vertical: S.xxs),
      decoration: BoxDecoration(
        color: AppColor.surfaceNavy.withValues(alpha: 0.85),
        borderRadius: R.chipR,
        border: Border.all(color: AppColor.navyLine),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onPrevious != null)
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onPrevious,
                borderRadius: R.chipR,
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                  child: Center(
                    child: Icon(
                      LucideIcons.chevronLeft,
                      size: 16,
                      color: AppColor.onNavy,
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.xs),
            child: Text(
              'Page ${currentIndex + 1}/$pageCount',
              style: AppType.eyebrow.copyWith(color: AppColor.onNavy),
            ),
          ),
          if (onNext != null)
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onNext,
                borderRadius: R.chipR,
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                  child: Center(
                    child: Icon(
                      LucideIcons.chevronRight,
                      size: 16,
                      color: AppColor.onNavy,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _OverlayActionButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  const _OverlayActionButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppColor.surfaceNavy.withValues(alpha: 0.85),
        borderRadius: R.controlR,
        child: InkWell(
          onTap: onPressed,
          borderRadius: R.controlR,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: R.controlR,
              border: Border.all(color: AppColor.navyLine),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Center(
                child: Icon(icon, size: 18, color: AppColor.onNavy),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ViewerFooterBar extends StatelessWidget {
  final bool isExpanded;
  final VoidCallback onToggleExpanded;
  final VoidCallback? onReplacePhoto;
  final VoidCallback? onFullScreenZoom;

  const _ViewerFooterBar({
    required this.isExpanded,
    required this.onToggleExpanded,
    this.onReplacePhoto,
    this.onFullScreenZoom,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColor.navyRaised,
      padding: const EdgeInsets.symmetric(horizontal: S.md, vertical: S.xs),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: S.sm,
        runSpacing: S.xs,
        children: [
          TextButton.icon(
            onPressed: onToggleExpanded,
            style: TextButton.styleFrom(
              foregroundColor: AppColor.onNavy,
              padding: const EdgeInsets.symmetric(horizontal: S.sm),
              minimumSize: const Size(48, 48),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            icon: Icon(
              isExpanded ? LucideIcons.minimize2 : LucideIcons.zoomIn,
              size: 15,
            ),
            label: Text(
              isExpanded ? 'Collapse' : 'Pinch or expand',
              style: AppType.secondary.copyWith(color: AppColor.onNavy),
            ),
          ),
          if (onReplacePhoto != null)
            TextButton.icon(
              onPressed: onReplacePhoto,
              style: TextButton.styleFrom(
                foregroundColor: AppColor.onNavyMuted,
                padding: const EdgeInsets.symmetric(horizontal: S.sm),
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              icon: const Icon(LucideIcons.refreshCw, size: 14),
              label: Text(
                'Retake',
                style: AppType.secondary.copyWith(color: AppColor.onNavyMuted),
              ),
            ),
        ],
      ),
    );
  }
}
