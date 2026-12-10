import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../core/layout/viewport_budget.dart';
import '../../../core/theme/app_color.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_space.dart';

/// Shared sticky-CTA page shell for onboarding, auth, and focused decision
/// flows.
///
/// Measures the exact remaining scroll viewport after system insets and the
/// pinned [bottomAction] footer, passes a [ViewportBudget] to [bodyBuilder],
/// lets scrolled content pass smoothly under the status bar instead of hard
/// clipping, and automatically renders subtle top/bottom edge fades plus a 1px
/// footer hairline whenever content actually overflows.
class AdaptiveActionPage extends StatefulWidget {
  final Widget Function(BuildContext context, ViewportBudget budget) bodyBuilder;
  final PreferredSizeWidget? appBar;
  final bool extendBodyBehindAppBar;
  final Widget? bottomAction;
  final double maxWidth;
  final Color backgroundColor;
  final BoxDecoration? backgroundDecoration;
  final SystemUiOverlayStyle? systemOverlayStyle;
  final bool centerWhenFits;
  final EdgeInsets? footerPadding;
  final ScrollController? scrollController;

  const AdaptiveActionPage({
    super.key,
    required this.bodyBuilder,
    this.appBar,
    this.extendBodyBehindAppBar = false,
    this.bottomAction,
    this.maxWidth = 560,
    this.backgroundColor = AppColor.canvas,
    this.backgroundDecoration,
    this.systemOverlayStyle,
    this.centerWhenFits = true,
    this.footerPadding,
    this.scrollController,
  });

  @override
  State<AdaptiveActionPage> createState() => _AdaptiveActionPageState();
}

class _AdaptiveActionPageState extends State<AdaptiveActionPage> {
  ScrollController? _ownedController;
  bool _hasOverflowAbove = false;
  bool _hasOverflowBelow = false;
  bool _syncScheduled = false;
  BoxConstraints? _lastViewportConstraints;

  ScrollController get _controller =>
      widget.scrollController ?? (_ownedController ??= ScrollController());

  @override
  void initState() {
    super.initState();
    _scheduleSync();
  }

  @override
  void didUpdateWidget(covariant AdaptiveActionPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      if (widget.scrollController != null) {
        _ownedController?.dispose();
        _ownedController = null;
      }
      _scheduleSync();
    }
  }

  @override
  void dispose() {
    _ownedController?.dispose();
    super.dispose();
  }

  void _scheduleSync() {
    if (_syncScheduled) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      _syncFromController();
    });
  }

  void _syncFromController() {
    if (!mounted || !_controller.hasClients) return;
    final position = _controller.position;
    if (!position.hasContentDimensions || !position.hasViewportDimension) {
      return;
    }
    _applyMetrics(position);
  }

  void _applyMetrics(ScrollMetrics metrics) {
    final above = metrics.extentBefore > 1.0;
    final below = metrics.extentAfter > 1.0;
    if (above == _hasOverflowAbove && below == _hasOverflowBelow) {
      return;
    }
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      _scheduleSync();
      return;
    }
    if (!mounted) return;
    setState(() {
      _hasOverflowAbove = above;
      _hasOverflowBelow = below;
    });
  }

  bool _onScrollMetrics(ScrollMetricsNotification notification) {
    if (notification.depth == 0) {
      _applyMetrics(notification.metrics);
    }
    return false;
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth == 0) {
      _applyMetrics(notification.metrics);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final mediaPadding = MediaQuery.paddingOf(context);
    final topInset =
        widget.appBar == null || widget.extendBodyBehindAppBar
            ? mediaPadding.top
            : 0.0;
    final bottomPaddingWithoutFooter =
        widget.bottomAction == null ? mediaPadding.bottom : 0.0;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final fadeColor = widget.backgroundColor;

    Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SafeArea(
            top: false,
            bottom: false,
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (_lastViewportConstraints != constraints) {
                  _lastViewportConstraints = constraints;
                  _scheduleSync();
                }

                final usableHeight = math.max(
                  0.0,
                  constraints.maxHeight -
                      topInset -
                      bottomPaddingWithoutFooter,
                );
                final budget = ViewportBudget.fromConstraints(
                  context,
                  BoxConstraints(
                    minWidth: constraints.minWidth,
                    maxWidth: constraints.maxWidth,
                    minHeight: 0,
                    maxHeight: usableHeight,
                  ),
                );

                final body = widget.bodyBuilder(context, budget);
                final widthConstrainedBody = Align(
                  alignment: widget.centerWhenFits
                      ? Alignment.center
                      : Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: widget.maxWidth),
                    child: SizedBox(width: double.infinity, child: body),
                  ),
                );

                final scrollChild = widget.centerWhenFits
                    ? ConstrainedBox(
                        constraints: BoxConstraints(minHeight: usableHeight),
                        child: widthConstrainedBody,
                      )
                    : widthConstrainedBody;

                return Stack(
                  children: [
                    NotificationListener<ScrollMetricsNotification>(
                      onNotification: _onScrollMetrics,
                      child: NotificationListener<ScrollNotification>(
                        onNotification: _onScrollNotification,
                        child: SingleChildScrollView(
                          controller: _controller,
                          physics: const ClampingScrollPhysics(),
                          padding: EdgeInsets.only(
                            top: topInset,
                            bottom: bottomPaddingWithoutFooter,
                          ),
                          child: scrollChild,
                        ),
                      ),
                    ),
                    if (_hasOverflowAbove)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: _TopScrollAffordance(
                            topInset: topInset,
                            color: fadeColor,
                          ),
                        ),
                      ),
                    if (_hasOverflowBelow)
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                key: const ValueKey(
                                  'adaptive-scroll-bottom-affordance',
                                ),
                                height: 24,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      fadeColor.withValues(alpha: 0),
                                      fadeColor,
                                    ],
                                  ),
                                ),
                              ),
                              if (widget.bottomAction != null)
                                const ColoredBox(
                                  color: AppColor.hairline,
                                  child: SizedBox(height: 1),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        if (widget.bottomAction != null)
          AnimatedPadding(
            duration: AppMotion.respecting(context, AppMotion.state),
            curve: AppMotion.settle,
            padding: EdgeInsets.only(bottom: keyboardInset),
            child: ColoredBox(
              color: widget.backgroundDecoration == null
                  ? widget.backgroundColor
                  : Colors.transparent,
              child: SafeArea(
                top: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: widget.maxWidth),
                    child: SizedBox(
                      width: double.infinity,
                      child: Padding(
                        padding: widget.footerPadding ??
                            const EdgeInsets.fromLTRB(S.xl, S.md, S.xl, S.lg),
                        child: widget.bottomAction!,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          )
        else if (keyboardInset > 0)
          AnimatedPadding(
            duration: AppMotion.respecting(context, AppMotion.state),
            curve: AppMotion.settle,
            padding: EdgeInsets.only(bottom: keyboardInset),
            child: const SizedBox.shrink(),
          ),
      ],
    );

    if (widget.backgroundDecoration != null) {
      content = DecoratedBox(
        decoration: widget.backgroundDecoration!,
        child: content,
      );
    }

    final scaffold = Scaffold(
      backgroundColor: widget.backgroundColor,
      appBar: widget.appBar,
      extendBodyBehindAppBar: widget.extendBodyBehindAppBar,
      resizeToAvoidBottomInset: false,
      body: content,
    );

    if (widget.systemOverlayStyle != null) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: widget.systemOverlayStyle!,
        child: scaffold,
      );
    }
    return scaffold;
  }
}

class _TopScrollAffordance extends StatelessWidget {
  final double topInset;
  final Color color;

  const _TopScrollAffordance({
    required this.topInset,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    const fadeHeight = 24.0;
    final totalHeight = topInset + fadeHeight;
    final solidStop = topInset > 0 ? topInset / totalHeight : 0.0;

    return Container(
      key: const ValueKey('adaptive-scroll-top-affordance'),
      height: totalHeight,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: topInset > 0 ? [0.0, solidStop, 1.0] : const [0.0, 1.0],
          colors: topInset > 0
              ? [color, color, color.withValues(alpha: 0)]
              : [color, color.withValues(alpha: 0)],
        ),
      ),
    );
  }
}
