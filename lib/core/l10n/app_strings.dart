/// Lightweight zero-dependency English (default) / Russian localization.
enum AppLocale {
  en,
  ru;

  String get code => this == AppLocale.ru ? 'ru' : 'en';

  String get nativeName => this == AppLocale.ru ? 'Русский' : 'English';

  static AppLocale fromCode(String? code) =>
      code?.toLowerCase() == 'ru' ? AppLocale.ru : AppLocale.en;
}

class AppStrings {
  AppStrings._();

  static AppLocale _locale = AppLocale.en;

  static AppLocale get locale => _locale;
  static bool get isRu => _locale == AppLocale.ru;

  static void setLocale(AppLocale next) {
    _locale = next;
  }
}

/// Returns [ru] when the active locale is Russian, otherwise [en].
String tr(String en, String ru) => AppStrings.isRu ? ru : en;

/// Locale-aware plural helper for English (`one` / `many`) and Russian (`one` / `few` / `many`).
String pluralCount(
  int n, {
  required String enOne,
  required String enMany,
  required String ruOne,
  required String ruFew,
  required String ruMany,
}) {
  final abs = n.abs();
  if (!AppStrings.isRu) {
    return '$n ${abs == 1 ? enOne : enMany}';
  }
  final mod100 = abs % 100;
  final mod10 = abs % 10;
  String form = ruMany;
  if (mod100 < 11 || mod100 > 14) {
    if (mod10 == 1) {
      form = ruOne;
    } else if (mod10 >= 2 && mod10 <= 4) {
      form = ruFew;
    }
  }
  return '$n $form';
}
