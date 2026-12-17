import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const MethodChannel _secureChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

/// Installs in-memory stand-ins for the storage plugins.
///
/// Without this the real keystore channel never answers under `flutter_test`
/// and `SettingsStore.load()` would wait on its timeout.
void installFakeStorage() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  final vault = <String, String>{};
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_secureChannel, (call) async {
    final args = (call.arguments as Map?) ?? const {};
    final key = args['key'] as String?;
    switch (call.method) {
      case 'read':
        return vault[key];
      case 'write':
        if (key != null) vault[key] = args['value'] as String? ?? '';
        return null;
      case 'delete':
        vault.remove(key);
        return null;
      case 'containsKey':
        return vault.containsKey(key);
      case 'readAll':
        return Map<String, String>.from(vault);
      case 'deleteAll':
        vault.clear();
        return null;
    }
    return null;
  });
}

/// Removes the stand-ins again.
void removeFakeStorage() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_secureChannel, null);
}
