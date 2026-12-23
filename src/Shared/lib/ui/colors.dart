import 'package:flutter/material.dart';

/// Cool, neutral graphite with one colour of its own: ultramarine, used as a
/// fill for the thing that is on or comes first. Everything else stays grey,
/// and the other colours only ever mean a status.
const Color background = Color(0xFF0F1115);
const Color surface = Color(0xFF171A1F);
const Color surfaceRaised = Color(0xFF20242B);
const Color surfaceHigh = Color(0xFF2B3039);

/// Ultramarine, always as a fill under [onAccent].
const Color accent = Color(0xFF3048E8);
const Color onAccent = Color(0xFFFFFFFF);

/// The same blue, light enough for text and thin lines on the dark grounds.
const Color accentInk = Color(0xFF8FA0FF);

const Color statusGood = Color(0xFF7FC79A);
const Color statusWarning = Color(0xFFF0956A);
const Color statusCritical = Color(0xFFEF6F6F);

const Color textPrimary = Color(0xFFEEF0F3);
const Color textSecondary = Color(0xFFB4BAC4);
const Color textMuted = Color(0xFF949BA7);

const Color hairline = Color(0xFF23272E);
const Color hairlineStrong = Color(0xFF353B45);
const Color rippleColor = Color(0x12FFFFFF);

Color tonal(Color color, {Color base = surface, double amount = 0.16}) =>
    Color.alphaBlend(color.withValues(alpha: amount), base);

const double cardRadius = 16;
const double controlRadius = 10;
const double screenPadding = 22;

/// Fonts live in this package, so apps name them with the package prefix.
const String bodyFont = 'packages/remoteit_shared/Barlow';
const String displayFont = 'packages/remoteit_shared/BarlowSemiCondensed';
