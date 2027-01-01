import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

class AuthConfig {
  final String cookieHeader;
  final String sapisid;

  const AuthConfig({
    this.cookieHeader = '',
    this.sapisid = '',
  });

  bool get hasAuth => cookieHeader.trim().isNotEmpty;

  /// Builds YouTube SAPISIDHASH authorization header for [origin] at [now].
  String authorizationHeader(String origin, {DateTime? now}) {
    if (sapisid.isEmpty || origin.isEmpty) return '';
    final ts = ((now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000).toString();
    final digest = sha1.convert(utf8.encode('$ts $sapisid $origin')).toString();
    return 'SAPISIDHASH ${ts}_$digest';
  }

  /// Extracts SAPISID (or __Secure-3PAPISID / __Secure-1PAPISID) from a raw HTTP Cookie header.
  factory AuthConfig.parseCookieHeader(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const AuthConfig();
    String sapisid = '';
    String fallback = '';
    for (final part in trimmed.split(';')) {
      final eq = part.indexOf('=');
      if (eq <= 0) continue;
      final k = part.substring(0, eq).trim();
      final v = part.substring(eq + 1).trim();
      if (k == 'SAPISID') {
        sapisid = v;
      } else if ((k == '__Secure-3PAPISID' || k == '__Secure-1PAPISID') && fallback.isEmpty) {
        fallback = v;
      }
    }
    return AuthConfig(
      cookieHeader: trimmed,
      sapisid: sapisid.isNotEmpty ? sapisid : fallback,
    );
  }

  /// Parses a Netscape cookies.txt file and returns YouTube/Google cookies.
  static Future<AuthConfig> loadCookiesFile(String path) async {
    final text = await File(path).readAsString();
    return parseNetscapeCookies(text);
  }

  static AuthConfig parseNetscapeCookies(String text) {
    final pairs = <String>[];
    final seen = <String, int>{};
    String sapisid = '';
    String fallback = '';

    for (var line in text.split('\n')) {
      line = line.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#HttpOnly_')) {
        line = line.substring('#HttpOnly_'.length);
      } else if (line.startsWith('#')) {
        continue;
      }
      final fields = line.split('\t');
      if (fields.length < 7) continue;
      final domain = fields[0].trim().toLowerCase();
      if (!_isYouTubeDomain(domain)) continue;
      final name = fields[5].trim();
      final value = fields[6].trim();
      if (name.isEmpty) continue;

      if (name == 'SAPISID') {
        sapisid = value;
      } else if (name == '__Secure-3PAPISID' && fallback.isEmpty) {
        fallback = value;
      }
      final existingIdx = seen[name];
      if (existingIdx != null) {
        pairs[existingIdx] = '$name=$value';
      } else {
        seen[name] = pairs.length;
        pairs.add('$name=$value');
      }
    }
    return AuthConfig(
      cookieHeader: pairs.join('; '),
      sapisid: sapisid.isNotEmpty ? sapisid : fallback,
    );
  }

  static bool _isYouTubeDomain(String domain) {
    return domain == '.youtube.com' ||
        domain == 'youtube.com' ||
        domain.endsWith('.youtube.com') ||
        domain == '.google.com' ||
        domain == 'google.com';
  }
}

/// Applies an optional HTTP/HTTPS proxy URL to a [Dio] instance.
void applyProxyToDio(Dio dio, String proxyUrl) {
  final trimmed = proxyUrl.trim();
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () {
      final client = HttpClient();
      if (trimmed.isNotEmpty) {
        final uri = Uri.tryParse(trimmed);
        if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
          final hostPort = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
          client.findProxy = (_) => 'PROXY $hostPort';
        }
      }
      return client;
    },
  );
}
