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
    : _languageTag = resolveSupportedLanguage(initialLanguageTag)?.tag,
      _themeMode = initialThemeMode ?? ThemeMode.system;

  /// Loads stored device preferences before the first frame renders.
  static Future<PreferencesController> load(AppDatabase db) async {
    final row = await db.readDevicePreferences();
    return PreferencesController(
      db,
      initialLanguageTag: row?.languageTag,
      initialThemeMode: _parseThemeMode(row?.themeMode),
    );
  }

  static ThemeMode _parseThemeMode(String? raw) => switch (raw) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  final AppDatabase? _db;
  String? _languageTag;
  ThemeMode _themeMode;
  bool _changed = false;

  /// Active language tag, or null when following the device (`Phone setting`).
  String? get languageTag => _languageTag;

  /// Active [SupportedLanguage], or null when following the device.
  SupportedLanguage? get selectedLanguage => resolveSupportedLanguage(_languageTag);

  /// Explicit [Locale] override for `MaterialApp`, or null to follow the device.
  Locale? get locale => selectedLanguage?.locale;

  /// Active [ThemeMode] (`ThemeMode.system` means `Phone setting`).
  ThemeMode get themeMode => _themeMode;

  /// Restores stored preferences asynchronously when not pre-loaded before
  /// `runApp`, without clobbering an earlier interactive change.
  Future<void> restore() async {
    final db = _db;
    if (db == null) return;
    final row = await db.readDevicePreferences();
    if (_changed || row == null) return;
    final nextTag = resolveSupportedLanguage(row.languageTag)?.tag;
    final nextTheme = _parseThemeMode(row.themeMode);
    if (nextTag == _languageTag && nextTheme == _themeMode) return;
    _languageTag = nextTag;
    _themeMode = nextTheme;
    notifyListeners();
  }

  /// Updates the Language preference (`null` for `Phone setting`).
  void setLanguageTag(String? tag) {
    _changed = true;
    final normalized = resolveSupportedLanguage(tag)?.tag;
    if (normalized == _languageTag) return;
    _languageTag = normalized;
    notifyListeners();
    _persist();
  }

  /// Updates the Theme preference.
  void setThemeMode(ThemeMode mode) {
    _changed = true;
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    _persist();
  }

  void _persist() {
    if (_db case final db?) {
      unawaited(db.saveDevicePreferences(languageTag: _languageTag, themeMode: _themeMode.name));
    }
  }
}
