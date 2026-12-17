import 'package:flutter/material.dart';

abstract final class StatusPalette {
  static const neutralBackground = Color(0xFFEBEBDF);
  static const neutralText = Color(0xFF4A4036);
  static const infoBackground = Color(0xFFFBE3D2);
  static const infoText = Color(0xFF9A3F0E);
  static const shortlistBackground = Color(0xFFE6F4F7);
  static const shortlistText = Color(0xFF0B5F73);
  static const interviewBackground = Color(0xFFF1E9FB);
  static const interviewText = Color(0xFF5B2BA0);
  static const successBackground = Color(0xFFE6F4EE);
  static const successText = Color(0xFF04694B);
  static const dangerBackground = Color(0xFFFDECEC);
  static const dangerText = Color(0xFFA3231B);
  static const warningBackground = Color(0xFFFFF4E5);
  static const warningText = Color(0xFF8A4B06);
  // text on the always-light draft check box, other text comes from GlassTokens
  static const strongText = Color(0xFF2A2118);
  static const dangerBorder = Color(0xFFF3C2BE);
  static const linkText = Color(0xFFB04A10);
  static const photoBackground = Color(0xFF1C2238);
  static const photoVeil = Color(0x47101528);
  static const publicShadow = Color(0x40101528);
  static const publicLightSurface = Color(0xDEFBFBF9);
  static const publicDarkSurface = Color(0xCC12141C);
  static const publicLightBorder = Color(0xCCFFFFFF);
  static const publicDarkBorder = Color(0x24FFFFFF);
  static const accountHint = Color(0xFF6B6052);
  static const experienceChart = Color(0xFF0F9F8F);
  static const educationChart = Color(0xFF8B5CF6);
  static const info = (infoBackground, infoText);
  static const shortlist = (shortlistBackground, shortlistText);
  static const interview = (interviewBackground, interviewText);
  static const success = (successBackground, successText);
  static const danger = (dangerBackground, dangerText);
  static const warning = (warningBackground, warningText);
}
