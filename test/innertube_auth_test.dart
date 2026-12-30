import 'package:bpmine/data/innertube/auth_config.dart';
import 'package:bpmine/data/stream/webview_ejs_solver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseCookieHeader extracts SAPISID and builds SAPISIDHASH', () {
    final auth = AuthConfig.parseCookieHeader('VISITOR_INFO1_LIVE=abc; SAPISID=my_secret_sid; SID=123');
    expect(auth.hasAuth, isTrue);
    expect(auth.sapisid, 'my_secret_sid');

    final header = auth.authorizationHeader(
      'https://music.youtube.com',
      now: DateTime.fromMillisecondsSinceEpoch(1700000000 * 1000),
    );
    expect(header, startsWith('SAPISIDHASH 1700000000_'));
    expect(header.length, greaterThan('SAPISIDHASH 1700000000_'.length + 10));
  });

  test('parseNetscapeCookies parses youtube domains and skips comments', () {
    const sample = '''
# Netscape HTTP Cookie File
.example.com\tTRUE\t/\tTRUE\t0\tOTHER\tignore
#HttpOnly_.youtube.com\tTRUE\t/\tTRUE\t0\tSID\tsid_val
.youtube.com\tTRUE\t/\tTRUE\t0\t__Secure-3PAPISID\tfallback_sid
''';
    final auth = AuthConfig.parseNetscapeCookies(sample);
    expect(auth.sapisid, 'fallback_sid');
    expect(auth.cookieHeader, contains('SID=sid_val'));
    expect(auth.cookieHeader, isNot(contains('OTHER=ignore')));
  });

  test('extractPlayerHash handles escaped and unescaped iframe_api URLs', () {
    expect(
      WebViewEjsSolver.extractPlayerHash(r'var scriptUrl = "https:\/\/www.youtube.com\/s\/player\/e03ac44d\/www-widgetapi.vflset\/www-widgetapi.js";'),
      'e03ac44d',
    );
    expect(
      WebViewEjsSolver.extractPlayerHash('https://www.youtube.com/s/player/abcdef12/base.js'),
      'abcdef12',
    );
  });
}
