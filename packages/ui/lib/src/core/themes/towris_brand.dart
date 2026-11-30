import 'package:flutter/material.dart';

abstract final class TowrisBrand {
  static const Color deepGreen = Color(0xFF14532D);
  static const Color green = Color(0xFF2E8B57);
  static const Color lightGreen = Color(0xFF8CC63F);
  // Dark-green night palette used by the landing video and the sign-in header.
  static const Color night = Color(0xFF001A19);
  static const Color nightGlow = Color(0xFF126E47);
  static const Color neon = Color(0xFF81F80A);
  static const Color mint = Color(0xFFE6F5EA);
  static const Color ink = Color(0xFF1A1F1C);
  static const Color field = Color(0xFFF2F1EB);
  // Tokens shared by the landing (truck) splash and the sign-in header, so
  // the two screens are built from the same brand values.
  static const Color splashGreen = Color(0xFF6DB54A);
  static const LinearGradient splashGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [deepGreen, green, splashGreen],
    stops: [0, .55, 1],
  );
  static const String logoAsset = 'assets/images/logo.png';
  static const double splashSloganSize = 13;
  static const double splashSloganSpacing = 4;
  static const Color black = Color(0xFF000000);
  static const String name = 'Towris';
  static const String nameUpper = 'TOWRIS';
  static const String slogan = 'OWN YOUR ECONOMY';

  // The dark shade of the landing video: the brand screen fades into this so
  // the logo keeps its own greens.
  static const LinearGradient nightGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [night, Color(0xFF03261F), Color(0xFF07382A)],
    stops: [0, .6, 1],
  );

  static const LinearGradient gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [deepGreen, green, lightGreen],
  );
}
