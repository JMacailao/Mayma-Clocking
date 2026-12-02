// Sign in with fingerprint or face. After a normal sign-in the member (or club
// admin / staff) can turn it on: the username and password are kept in the
// phone's encrypted storage (Android Keystore) and only read after the phone
// confirms the fingerprint or face. Turning it off or signing in with another
// account deletes them. The Super Admin never gets this (the app refuses them).
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

class BiometricLogin {
  BiometricLogin({LocalAuthentication? auth, FlutterSecureStorage? storage})
      : _auth = auth ?? LocalAuthentication(),
        _storage = storage ?? const FlutterSecureStorage();

  final LocalAuthentication _auth;
  final FlutterSecureStorage _storage;
  static const _userKey = 'avilonx.bio.username', _passKey = 'avilonx.bio.password';

  /// The phone has a fingerprint or face set up.
  Future<bool> available() async {
    try {
      if (!await _auth.isDeviceSupported()) return false;
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// The username kept for fingerprint sign-in, or null when it is off.
  Future<String?> savedUsername() async {
    try {
      final user = await _storage.read(key: _userKey), pass = await _storage.read(key: _passKey);
      return user != null && user.isNotEmpty && pass != null && pass.isNotEmpty ? user : null;
    } catch (_) {
      return null;
    }
  }

  /// Ask the phone for the fingerprint or face.
  Future<bool> confirm(String reason) async {
    try {
      return await _auth.authenticate(localizedReason: reason, biometricOnly: true, persistAcrossBackgrounding: true);
    } on LocalAuthException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Turn it on (after the phone confirmed it is the owner).
  Future<bool> enable(String username, String password) async {
    if (!await confirm('Confirm to sign in to AvilonX with your fingerprint or face next time')) return false;
    await _storage.write(key: _userKey, value: username.trim().toLowerCase());
    await _storage.write(key: _passKey, value: password);
    return true;
  }

  Future<void> disable() async {
    try {
      await _storage.delete(key: _userKey);
      await _storage.delete(key: _passKey);
    } catch (_) {/* nothing kept */}
  }

  /// The kept username and password, only after the fingerprint or face matched.
  Future<(String, String)?> unlock() async {
    final user = await savedUsername();
    if (user == null) return null;
    if (!await confirm('Sign in to AvilonX as $user')) return null;
    final pass = await _storage.read(key: _passKey);
    return pass == null ? null : (user, pass);
  }
}
