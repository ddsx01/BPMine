import 'dart:io';

import 'package:bpmine/core/config_store.dart';
import 'package:bpmine/core/l10n/app_strings.dart';
import 'package:bpmine/data/stream/stream_resolver.dart';
import 'package:bpmine/ui/theme/metro_theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    AppStrings.setLocale(AppLocale.en);
  });

  test('defaults to English locale', () {
    expect(const AppConfig().locale, 'en');
    expect(AppLocale.fromCode(null), AppLocale.en);
    expect(AppLocale.fromCode('unknown'), AppLocale.en);
    expect(AppLocale.fromCode('ru'), AppLocale.ru);
    expect(tr('Library', 'Библиотека'), 'Library');
    expect(StreamQuality.high.label, 'High');
    expect(formatBytes(2048), '2 KB');
    expect(
      pluralCount(
        1,
        enOne: 'device',
        enMany: 'devices',
        ruOne: 'устройство',
        ruFew: 'устройства',
        ruMany: 'устройств',
      ),
      '1 device',
    );
    expect(
      pluralCount(
        3,
        enOne: 'device',
        enMany: 'devices',
        ruOne: 'устройство',
        ruFew: 'устройства',
        ruMany: 'устройств',
      ),
      '3 devices',
    );
  });

  test('ConfigStore persists Russian locale and updates AppStrings', () async {
    final dir = Directory.systemTemp.createTempSync('bpmine_l10n_');
    try {
      final store = await ConfigStore.open(dir.path);
      expect(store.config.locale, 'en');
      expect(AppStrings.locale, AppLocale.en);

      await store.update((c) => c.copyWith(locale: 'ru'));
      expect(AppStrings.locale, AppLocale.ru);
      expect(tr('Library', 'Библиотека'), 'Библиотека');
      expect(StreamQuality.high.label, 'Высокое');
      expect(formatBytes(2048), '2 КБ');
      expect(
        pluralCount(
          2,
          enOne: 'device',
          enMany: 'devices',
          ruOne: 'устройство',
          ruFew: 'устройства',
          ruMany: 'устройств',
        ),
        '2 устройства',
      );
      expect(
        pluralCount(
          5,
          enOne: 'device',
          enMany: 'devices',
          ruOne: 'устройство',
          ruFew: 'устройства',
          ruMany: 'устройств',
        ),
        '5 устройств',
      );

      // Reload from disk and verify persistence.
      AppStrings.setLocale(AppLocale.en);
      final reopened = await ConfigStore.open(dir.path);
      expect(reopened.config.locale, 'ru');
      expect(AppStrings.locale, AppLocale.ru);
    } finally {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });
}
