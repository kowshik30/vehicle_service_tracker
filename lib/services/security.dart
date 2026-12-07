import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

class AppSecurity {
  final storage = const FlutterSecureStorage();
  final auth = LocalAuthentication();
  bool enabled = false;
  bool biometric = false;
  DateTime? blockedUntil;
  int failures = 0;
  Future<void> initialize() async {
    enabled = await storage.read(key: 'pinHash') != null;
    biometric = await storage.read(key: 'biometric') == 'true';
  }

  Future<List<int>> _derive(String pin, List<int> salt) async =>
      (await Pbkdf2(
            macAlgorithm: Hmac.sha256(),
            iterations: 210000,
            bits: 256,
          ).deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: salt))
          .extractBytes();
  Future<void> setPin(String pin, bool biometrics) async {
    if (!RegExp(r'^\d{6,12}$').hasMatch(pin)) {
      throw const FormatException('Use 6–12 digits.');
    }
    final rng = Random.secure();
    final salt = List<int>.generate(16, (_) => rng.nextInt(256));
    await storage.write(key: 'pinSalt', value: base64Encode(salt));
    await storage.write(
      key: 'pinHash',
      value: base64Encode(await _derive(pin, salt)),
    );
    await storage.write(key: 'biometric', value: '$biometrics');
    enabled = true;
    biometric = biometrics;
  }

  Future<bool> verify(String pin) async {
    if (blockedUntil != null && DateTime.now().isBefore(blockedUntil!)) {
      throw const FormatException('Too many attempts. Try again in a minute.');
    }
    final hash = await storage.read(key: 'pinHash');
    final salt = await storage.read(key: 'pinSalt');
    if (hash == null || salt == null) return !enabled;
    final a = base64Decode(hash), b = await _derive(pin, base64Decode(salt));
    var diff = a.length ^ b.length;
    for (var i = 0; i < a.length && i < b.length; i++) {
      diff |= a[i] ^ b[i];
    }
    if (diff == 0) {
      failures = 0;
      return true;
    }
    if (++failures >= 5) {
      blockedUntil = DateTime.now().add(const Duration(minutes: 1));
      failures = 0;
    }
    return false;
  }

  Future<bool> unlockBiometric() async {
    if (!biometric) return false;
    try {
      return await auth.authenticate(
        localizedReason: 'Unlock MyGarage',
        biometricOnly: true,
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> disable() async {
    for (final key in ['pinHash', 'pinSalt', 'biometric']) {
      await storage.delete(key: key);
    }
    enabled = false;
    biometric = false;
  }
}
