import 'package:flutter/material.dart';

/// RemoteIT keeps its original slate tones; the structure (flat cards, raised
/// controls, tonal states) follows Secatech and Invicta Carbon.
const Color background = Color(0xFF121218);
const Color surface = Color(0xFF1B1B24);
const Color surfaceRaised = Color(0xFF262633);
const Color surfaceHigh = Color(0xFF363647);

const Color accent = Color(0xFF8FA6FF);
const Color onAccent = Color(0xFF10142A);

const Color statusGood = Color(0xFF5FD39A);
const Color statusWarning = Color(0xFFE9B062);
const Color statusCritical = Color(0xFFF07A72);

const Color textPrimary = Color(0xFFEFEFF5);
const Color textSecondary = Color(0xFFB9B9C8);
const Color textMuted = Color(0xFF9292A6);

const Color hairline = Color(0xFF2A2A37);
const Color hairlineStrong = Color(0xFF3B3B4D);
const Color rippleColor = Color(0x14FFFFFF);

Color tonal(Color color, {Color base = surface, double amount = 0.16}) =>
    Color.alphaBlend(color.withValues(alpha: amount), base);

const double cardRadius = 20;
const double controlRadius = 12;
const double screenPadding = 20;
