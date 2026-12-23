import 'package:flutter/material.dart';

import 'colors.dart';

ThemeData remoteItTheme() {
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(controlRadius),
  );
  final text = ThemeData.dark().textTheme.apply(fontFamily: bodyFont);
  final label = text.labelLarge!.copyWith(
    fontSize: 15.5,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.1,
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: bodyFont,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.dark,
      surface: surface,
      primary: accent,
      onPrimary: onAccent,
      error: statusCritical,
    ),
    scaffoldBackgroundColor: background,
    canvasColor: background,
    splashFactory: InkRipple.splashFactory,
    dividerColor: hairline,
    textTheme: text.apply(bodyColor: textPrimary, displayColor: textPrimary),
    sliderTheme: SliderThemeData(
      activeTrackColor: accentInk,
      inactiveTrackColor: surfaceHigh,
      thumbColor: textPrimary,
      valueIndicatorColor: surfaceHigh,
      overlayColor: accent.withValues(alpha: 0.12),
      activeTickMarkColor: Colors.transparent,
      inactiveTickMarkColor: Colors.transparent,
      trackHeight: 3,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: surfaceHigh,
      dragHandleSize: Size(36, 4),
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(cardRadius)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(cardRadius),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: surfaceHigh,
      contentTextStyle: text.bodyMedium!.copyWith(color: textPrimary),
      shape: shape,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: onAccent,
        disabledBackgroundColor: surfaceHigh,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        textStyle: label,
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: textPrimary,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        side: const BorderSide(color: hairlineStrong),
        textStyle: label,
        shape: shape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: accentInk, textStyle: label),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: textSecondary,
        minimumSize: const Size(48, 48),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surfaceRaised,
      hintStyle: const TextStyle(color: textMuted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(controlRadius),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(controlRadius),
        borderSide: const BorderSide(color: accentInk, width: 1.5),
      ),
    ),
    textSelectionTheme: const TextSelectionThemeData(cursorColor: accentInk),
  );
}
