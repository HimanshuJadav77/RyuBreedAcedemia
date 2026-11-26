import 'package:flutter/material.dart';

/// Notification dispatched when a child horizontal scrollable widget
/// handles a pointer gesture, temporarily yielding outer [PageView] swiping.
class HorizontalScrollLockNotification extends Notification {
  final bool locked;
  const HorizontalScrollLockNotification(this.locked);
}

/// Wraps horizontal chip bars, horizontal lists, or carousels placed inside
/// a swipeable [PageView] shell so horizontal drags scroll the inner strip cleanly
/// without fighting page swipe navigation.
class HorizontalScrollShield extends StatelessWidget {
  final Widget child;

  const HorizontalScrollShield({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) =>
          const HorizontalScrollLockNotification(true).dispatch(context),
      onPointerUp: (_) =>
          const HorizontalScrollLockNotification(false).dispatch(context),
      onPointerCancel: (_) =>
          const HorizontalScrollLockNotification(false).dispatch(context),
      child: child,
    );
  }
}
