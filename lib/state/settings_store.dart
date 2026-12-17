import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ai/player_config.dart';
import '../ai/provider_catalog.dart';

/// Match-level options that are not tied to one side.
class MatchSettings {
  const MatchSettings({
    this.gamesTotal = 1,
    this.swapColors = true,
    this.moveDelayMs = 600,
    this.maxPlies = 300,
    this.startFen = '',
  });

  final int gamesTotal;

  /// Swap sides between games of a series.
  final bool swapColors;
  final int moveDelayMs;

  /// Safety valve: a draw once this many plies have been played.
  final int maxPlies;

  /// Empty means the standard starting position.
  final String startFen;

  MatchSettings copyWith({
    int? gamesTotal,
    bool? swapColors,
    int? moveDelayMs,
    int? maxPlies,
    String? startFen,
  }) =>
      MatchSettings(
        gamesTotal: gamesTotal ?? this.gamesTotal,
        swapColors: swapColors ?? this.swapColors,
        moveDelayMs: moveDelayMs ?? this.moveDelayMs,
        maxPlies: maxPlies ?? this.maxPlies,
        startFen: startFen ?? this.startFen,
      );

  Map<String, dynamic> toJson() => {
        'gamesTotal': gamesTotal,
        'swapColors': swapColors,
        'moveDelayMs': moveDelayMs,
        'maxPlies': maxPlies,
        'startFen': startFen,
      };

  factory MatchSettings.fromJson(Map<String, dynamic> json) => MatchSettings(
        gamesTotal: (json['gamesTotal'] as num?)?.toInt() ?? 1,
        swapColors: json['swapColors'] as bool? ?? true,
        moveDelayMs: (json['moveDelayMs'] as num?)?.toInt() ?? 600,
        maxPlies: (json['maxPlies'] as num?)?.toInt() ?? 300,
        startFen: (json['startFen'] as String?) ?? '',
      );
}

/// Persists player configurations, match options and API keys.
///
/// Keys go to the platform keystore (Windows Credential Manager / Android
/// EncryptedSharedPreferences). If that is unavailable, they fall back to
/// ordinary preferences and [keysAreEncrypted] turns false so the UI can warn.
class SettingsStore extends ChangeNotifier {
  SettingsStore({FlutterSecureStorage? secureStorage})
      : _secure = secureStorage ?? const FlutterSecureStorage();

  static const String _kPlayerA = 'player_a_config';
  static const String _kPlayerB = 'player_b_config';
  static const String _kMatch = 'match_settings';
  static const String _keyPrefix = 'api_key_';

  final FlutterSecureStorage _secure;
  SharedPreferences? _prefs;

  PlayerConfig _playerA = const PlayerConfig();
  PlayerConfig _playerB = const PlayerConfig(
    provider: ProviderKind.openai,
    model: 'gpt-5.1',
  );
  MatchSettings _match = const MatchSettings();
  final Map<ProviderKind, String> _apiKeys = {};
  bool _keysAreEncrypted = true;
  bool _secureUsable = true;
  bool _loaded = false;

  /// A keystore that never answers would hang the app, so every call is
  /// bounded and one failure switches the whole store to preferences.
  static const Duration _secureTimeout = Duration(seconds: 3);

  PlayerConfig get playerA => _playerA;
  PlayerConfig get playerB => _playerB;
  MatchSettings get matchSettings => _match;
  bool get keysAreEncrypted => _keysAreEncrypted;
  bool get isLoaded => _loaded;

  String apiKeyFor(ProviderKind kind) => _apiKeys[kind] ?? '';

  bool hasKeyFor(ProviderKind kind) =>
      !infoFor(kind).needsApiKey || apiKeyFor(kind).trim().isNotEmpty;

  /// True when both sides can actually run.
  bool get isReady =>
      hasKeyFor(_playerA.provider) && hasKeyFor(_playerB.provider);

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();

    final rawA = _prefs!.getString(_kPlayerA);
    if (rawA != null) {
      _playerA = PlayerConfig.fromJson(
          jsonDecode(rawA) as Map<String, dynamic>);
    }
    final rawB = _prefs!.getString(_kPlayerB);
    if (rawB != null) {
      _playerB = PlayerConfig.fromJson(
          jsonDecode(rawB) as Map<String, dynamic>);
    }
    final rawMatch = _prefs!.getString(_kMatch);
    if (rawMatch != null) {
      _match = MatchSettings.fromJson(
          jsonDecode(rawMatch) as Map<String, dynamic>);
    }

    for (final kind in ProviderKind.values) {
      if (!infoFor(kind).needsApiKey) continue;
      final value = await _readKey(kind);
      if (value != null && value.isNotEmpty) _apiKeys[kind] = value;
    }

    _loaded = true;
    notifyListeners();
  }

  /// Runs a keystore operation. Returns false when the keystore is unusable
  /// and the caller should fall back to preferences.
  Future<bool> _trySecure(Future<void> Function() operation) async {
    if (!_secureUsable) return false;
    try {
      await operation().timeout(_secureTimeout);
      return true;
    } catch (e) {
      _secureUsable = false;
      _keysAreEncrypted = false;
      debugPrint('Secure storage unavailable, using preferences: $e');
      return false;
    }
  }

  Future<String?> _readKey(ProviderKind kind) async {
    final name = '$_keyPrefix${kind.name}';
    if (_secureUsable) {
      String? value;
      final ok = await _trySecure(() async {
        value = await _secure.read(key: name);
      });
      if (ok) return value;
    }
    return _prefs?.getString(name);
  }

  Future<void> setApiKey(ProviderKind kind, String value) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      _apiKeys.remove(kind);
    } else {
      _apiKeys[kind] = trimmed;
    }
    final name = '$_keyPrefix${kind.name}';
    final ok = await _trySecure(() async {
      if (trimmed.isEmpty) {
        await _secure.delete(key: name);
      } else {
        await _secure.write(key: name, value: trimmed);
      }
    });
    if (!ok) {
      if (trimmed.isEmpty) {
        await _prefs?.remove(name);
      } else {
        await _prefs?.setString(name, trimmed);
      }
    }
    notifyListeners();
  }

  Future<void> setPlayerA(PlayerConfig config) async {
    _playerA = config;
    await _prefs?.setString(_kPlayerA, jsonEncode(config.toJson()));
    notifyListeners();
  }

  Future<void> setPlayerB(PlayerConfig config) async {
    _playerB = config;
    await _prefs?.setString(_kPlayerB, jsonEncode(config.toJson()));
    notifyListeners();
  }

  Future<void> setMatchSettings(MatchSettings settings) async {
    _match = settings;
    await _prefs?.setString(_kMatch, jsonEncode(settings.toJson()));
    notifyListeners();
  }
}
