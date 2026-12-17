import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';

/// Shared date and time picker helpers that isolate picker dialogs from
/// app-wide bouncing scroll physics so horizontal month paging, vertical
/// scrolling, and dial dragging work reliably across platforms.
class AppPickers {
  AppPickers._();

  static Widget _wrapPickerScrollBehavior(
    BuildContext context,
    Widget? child,
    TransitionBuilder? customBuilder,
  ) {
    final content = customBuilder != null ? customBuilder(context, child) : child;
    return ScrollConfiguration(
      behavior: const MaterialScrollBehavior().copyWith(
        dragDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
          PointerDeviceKind.stylus,
          PointerDeviceKind.trackpad,
        },
      ),
      child: content ?? const SizedBox.shrink(),
    );
  }

  static Future<DateTime?> showAppDatePicker({
    required BuildContext context,
    required DateTime initialDate,
    required DateTime firstDate,
    required DateTime lastDate,
    DatePickerEntryMode initialEntryMode = DatePickerEntryMode.calendar,
    String? helpText,
    TransitionBuilder? builder,
  }) {
    return showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      initialEntryMode: initialEntryMode,
      helpText: helpText,
      builder: (ctx, child) => _wrapPickerScrollBehavior(ctx, child, builder),
    );
  }

  static Future<TimeOfDay?> showAppTimePicker({
    required BuildContext context,
    required TimeOfDay initialTime,
    TimePickerEntryMode initialEntryMode = TimePickerEntryMode.dial,
    String? helpText,
    TransitionBuilder? builder,
  }) {
    return showTimePicker(
      context: context,
      initialTime: initialTime,
      initialEntryMode: initialEntryMode,
      helpText: helpText,
      builder: (ctx, child) => _wrapPickerScrollBehavior(ctx, child, builder),
    );
  }
}

