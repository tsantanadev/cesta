import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../db/app_database.dart';

/// One language Cesta offers in the Language picker (Figma "08b Language"
/// 79:7034), always shown in its own [nativeName] so a User can recognize it
/// regardless of the active UI language.
final class SupportedLanguage {
  const SupportedLanguage({required this.tag, required this.locale, required this.nativeName});

  final String tag;
  final Locale locale;
  final String nativeName;
}

/// Supported app languages, in picker order. Adding a future language here
/// surfaces it in the Language sheet with no database schema migration.
const supportedLanguages = <SupportedLanguage>[
  SupportedLanguage(tag: 'en', locale: Locale('en'), nativeName: 'English'),
  SupportedLanguage(tag: 'pt', locale: Locale('pt'), nativeName: 'Português'),
];

/// Resolves a BCP-47 [tag] against [supportedLanguages], or null (`Phone
/// setting`) when null or no longer supported.
SupportedLanguage? resolveSupportedLanguage(String? tag) {
  if (tag == null) return null;
  for (final language in supportedLanguages) {
    if (language.tag == tag) return language;
  }
  return null;
}

/// Device-level Language and Theme preferences, backed by SQLite so they
/// persist across restarts and survive sign-out and User deletion.
class PreferencesController extends ChangeNotifier {
  PreferencesController(this._db, {String? initialLanguageTag, ThemeMode? initialThemeMode})
    : _language = resolveSupportedLanguage(initialLanguageTag),
      _themeMode = initialThemeMode ?? ThemeMode.system;

  /// Loads stored device preferences before the first frame renders.
  static Future<PreferencesController> load(AppDatabase db) async {
    final row = await db.readDevicePreferences();
    return PreferencesController(db, initialLanguageTag: row?.languageTag, initialThemeMode: row?.themeMode);
  }

  final AppDatabase _db;
  SupportedLanguage? _language;
  ThemeMode _themeMode;
  bool _disposed = false;

  /// Active language tag, or null when following the device (`Phone setting`).
  String? get languageTag => _language?.tag;

  /// Active [SupportedLanguage], or null when following the device.
  SupportedLanguage? get selectedLanguage => _language;

  /// Explicit [Locale] override for `MaterialApp`, or null to follow the device.
  Locale? get locale => _language?.locale;

  /// Active [ThemeMode] (`ThemeMode.system` means `Phone setting`).
  ThemeMode get themeMode => _themeMode;

  /// Updates the Language preference (`null` for `Phone setting`).
  void setLanguageTag(String? tag) {
    final next = resolveSupportedLanguage(tag);
    if (next?.tag == _language?.tag) return;
    _language = next;
    notifyListeners();
    _persist();
  }

  /// Updates the Theme preference.
  void setThemeMode(ThemeMode mode) {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    _persist();
  }

  void _persist() {
    unawaited(_db.saveDevicePreferences(languageTag: _language?.tag, themeMode: _themeMode));
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    super.dispose();
  }
}
