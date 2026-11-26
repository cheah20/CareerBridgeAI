import 'package:flutter/material.dart';

abstract final class FiqzPalette {
  static const background = Color(0xFFF4F6F9);
  static const card = Color(0xFFFFFFFF);
  static const soft = Color(0xFFF1F4F8);
  static const line = Color(0xFFE1E6ED);
  static const text = Color(0xFF111827);
  static const muted = Color(0xFF4B5563);
  static const accent = Color(0xFF2F6FDB);
  static const green = Color(0xFF15803D);
  static const amber = Color(0xFFB45309);
  static const red = Color(0xFFB91C1C);
  static const greenBadge = Color(0xFFE7F6EC);
  static const amberBadge = Color(0xFFFDF1E4);
  static const fitCard = Color(0xFFF8FAFC);
  static const fitPanel = Color(0xFFF0FDF4);
  static const matchingText = Color(0xFF166534);
  static const matchingFill = Color(0xFFDCFCE7);
  static const matchingLine = Color(0xFFBBF7D0);
  static const missingText = Color(0xFF991B1B);
  static const missingFill = Color(0xFFFEE2E2);
  static const missingLine = Color(0xFFFECACA);
  static const bar = Color(0xFF2563EB);
  static const dangerBar = Color(0xFFDC2626);
  static const shadow = Color(0x0D111827);
  static const backdrop = Color(0x8C0F172A);

  static const sidebarWidth = 240.0;
  static const gutter = 20.0;
  static const cardPadding = 24.0;
  static const cardRadius = 16.0;
  static const controlRadius = 10.0;
  static const tileRadius = 12.0;
  static const pillRadius = 999.0;
  static const inputGap = 12.0;
  static const heading = 30.0;
  static const section = 20.0;
  static const body = 16.0;
  static const small = 13.0;

  static const textStyle = TextStyle(
    fontFamily: 'Inter',
    fontFamilyFallback: ['Segoe UI', 'Arial'],
    color: text,
    fontSize: body,
    height: 1.6,
    letterSpacing: 0,
  );
}
