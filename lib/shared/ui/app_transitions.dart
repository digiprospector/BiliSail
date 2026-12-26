import 'package:flutter/widgets.dart';

import '../../core/presentation/motion_preferences.dart';
import '../../core/presentation/television_scope.dart';
import '../../core/presentation/workspace_activity.dart';

/// Controls local UI transitions. Never overrides the system flags used by
/// paging, scrolling, predictive back or the player.
class AppTransitionScope extends InheritedWidget {
  const AppTransitionScope({
    super.key,
    required this.enabled,
    required super.child,
  });

  final bool enabled;

  static bool enabledOf(BuildContext context) =>
      (context
              .dependOnInheritedWidgetOfExactType<AppTransitionScope>()
              ?.enabled ??
          true) &&
      !shouldReduceMotion(context) &&
      !TelevisionScope.active(context) &&
      !BackGestureScope.activeOf(context) &&
      WorkspaceActivity.isActive(context) &&
      TickerMode.valuesOf(context).enabled;

  @override
  bool updateShouldNotify(AppTransitionScope oldWidget) =>
      enabled != oldWidget.enabled;
}

enum ContentMotion {
  forward(180, Offset(16, 0)),
  back(150, Offset(-12, 0)),
  replace(140, Offset(0, 4)),
  label(120, Offset.zero);

  const ContentMotion(this.milliseconds, this.offset);
  final int milliseconds;
  final Offset offset;
}

/// Animate the incoming content only. The caller owns the child and its key,
/// so a navigation never keeps an outgoing editor or a second list alive.
class ContentTransition extends StatefulWidget {
  const ContentTransition({
    super.key,
    required this.identity,
    required this.motion,
    required this.child,
  });

  final Object? identity;
  final ContentMotion motion;
  final Widget child;

  @override
  State<ContentTransition> createState() => _ContentTransitionState();
}

class _ContentTransitionState extends State<ContentTransition>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(vsync: this, value: 1);
  bool _enabled = false;
  Size? _size;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled = AppTransitionScope.enabledOf(context);
    final size = MediaQuery.sizeOf(context);
    if ((!_enabled || size != _size) && !_progress.isCompleted) {
      _progress.value = 1;
    }
    _size = size;
  }

  @override
  void didUpdateWidget(ContentTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.identity == widget.identity || !_enabled) return;
    _progress
      ..duration = Duration(milliseconds: widget.motion.milliseconds)
      ..forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final motion = widget.motion;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final origin = motion.offset.scale(rtl ? -1 : 1, 1);
    return ClipRect(
      child: AnimatedBuilder(
        animation: _progress,
        child: widget.child,
        builder: (context, child) {
          final remaining = 1 - Curves.easeOutCubic.transform(_progress.value);
          // Long lists stay opaque. Only fade a small heading.
          return Transform.translate(
            offset: origin * remaining,
            child: motion == ContentMotion.label
                ? Opacity(opacity: 1 - .65 * remaining, child: child)
                : child,
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }
}

/// Reversible visibility with a single child, released when fully closed.
/// A closing child immediately loses focus, input and page-local commands.
class AppReveal extends StatefulWidget {
  const AppReveal({
    super.key,
    required this.child,
    this.builder = _expand,
    this.duration = const Duration(milliseconds: 180),
    this.reverseDuration = const Duration(milliseconds: 160),
  });

  final Widget? child;
  final Widget Function(Animation<double> progress, Widget child) builder;
  final Duration duration, reverseDuration;

  static Widget _expand(Animation<double> progress, Widget child) =>
      SizeTransition(
        sizeFactor: progress,
        alignment: Alignment.topCenter,
        child: child,
      );

  @override
  State<AppReveal> createState() => _AppRevealState();
}

class _AppRevealState extends State<AppReveal>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    value: widget.child == null ? 0 : 1,
  )..addStatusListener(_settled);
  late final _progress = _controller.drive(
    CurveTween(curve: Curves.easeOutCubic),
  );
  Widget? _leaving;
  bool _enabled = false;
  Size? _size;

  void _settled(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _leaving != null) {
      setState(() => _leaving = null);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled = AppTransitionScope.enabledOf(context);
    final size = MediaQuery.sizeOf(context);
    if ((!_enabled || _size != size) && _controller.isAnimating) {
      _leaving = null;
      _controller.value = widget.child == null ? 0 : 1;
    }
    _size = size;
  }

  @override
  void didUpdateWidget(AppReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    final visible = widget.child != null;
    if (visible == (oldWidget.child != null)) return;
    _leaving = null;
    if (!_enabled) {
      _controller.value = visible ? 1 : 0;
      return;
    }
    _controller
      ..duration = widget.duration
      ..reverseDuration = widget.reverseDuration;
    if (visible) {
      _controller.forward();
    } else if (!_controller.isDismissed) {
      _leaving = oldWidget.child;
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child ?? _leaving;
    if (child == null) return const SizedBox.shrink();
    final closing = widget.child == null;
    final active = !closing && WorkspaceActivity.isActive(context);
    return widget.builder(
      _progress,
      AbsorbPointer(
        absorbing: closing,
        child: ExcludeSemantics(
          excluding: closing,
          child: ExcludeFocus(
            excluding: closing,
            child: WorkspaceActivity(
              active: active,
              previewing:
                  !closing && !active && WorkspaceActivity.isVisible(context),
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
