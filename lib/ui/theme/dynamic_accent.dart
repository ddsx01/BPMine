import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;

/// Extracts a vivid, Metro-safe accent color from a track's cover art URL.
class DynamicAccentExtractor {
  final Map<String, Color> _cache = {};

  void clear() => _cache.clear();

  Future<Color?> extractFromUrl(String url, {required bool isDark}) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;
    final key = '${isDark ? "d" : "l"}:$trimmed';
    if (_cache.containsKey(key)) return _cache[key];

    try {
      final resp = await http
          .get(Uri.parse(trimmed))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) return null;
      final codec = await ui.instantiateImageCodec(
        resp.bodyBytes,
        targetWidth: 24,
        targetHeight: 24,
      );
      try {
        final frame = await codec.getNextFrame();
        final image = frame.image;
        try {
          final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
          if (byteData == null) return null;
          final color = _dominantHueColor(byteData.buffer.asUint8List(), isDark: isDark);
          if (color != null) {
            if (_cache.length > 64) {
              _cache.remove(_cache.keys.first);
            }
            _cache[key] = color;
          }
          return color;
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return null;
    }
  }

  Color? _dominantHueColor(List<int> rgba, {required bool isDark}) {
    // 18 hue buckets (20° each) weighted by saturation & value.
    final weights = List<double>.filled(18, 0.0);
    final hueSum = List<double>.filled(18, 0.0);
    final satSum = List<double>.filled(18, 0.0);

    for (var i = 0; i + 3 < rgba.length; i += 4) {
      final a = rgba[i + 3];
      if (a < 180) continue;
      final r = rgba[i];
      final g = rgba[i + 1];
      final b = rgba[i + 2];
      final hsl = HSLColor.fromColor(Color.fromARGB(255, r, g, b));
      if (hsl.saturation < 0.22) continue;
      if (hsl.lightness < 0.14 || hsl.lightness > 0.88) continue;

      final bucket = (hsl.hue / 20.0).floor().clamp(0, 17);
      final w = hsl.saturation * (1.0 - (hsl.lightness - 0.5).abs());
      weights[bucket] += w;
      hueSum[bucket] += hsl.hue * w;
      satSum[bucket] += hsl.saturation * w;
    }

    int best = -1;
    double bestWeight = 0.0;
    for (var i = 0; i < 18; i++) {
      if (weights[i] > bestWeight) {
        bestWeight = weights[i];
        best = i;
      }
    }
    if (best < 0 || bestWeight <= 0.0) return null;

    final hue = (hueSum[best] / weights[best]).clamp(0.0, 360.0);
    final avgSat = satSum[best] / weights[best];
    final clampedSat = avgSat.clamp(0.60, 0.88);
    final clampedLight = isDark ? 0.50 : 0.42;

    return HSLColor.fromAHSL(1.0, hue, clampedSat, clampedLight).toColor();
  }
}
