import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../data/biometric_auth.dart';
import '../data/secure_store.dart';
import '../models/pin_hash.dart';

/// Result of entering a PIN on the lock screen.
enum PinCheck { ok, wrong, coolingDown }

/// How long the app may stay in the background before it locks.
enum LockAfter { immediately, oneMinute, fiveMinutes }

extension LockAfterX on LockAfter {
  Duration get grace => const [Duration.zero, Duration(minutes: 1), Duration(minutes: 5)][index];
  String get label => const ['Immediately', 'After 1 minute', 'After 5 minutes'][index];
  String get short => const ['Immediately', '1 min', '5 min'][index];
}

/// App lock: a 4–6 digit PIN (stored only as a salted PBKDF2 hash in secure storage)
/// plus optional fingerprint unlock. Locks at launch and when the app comes back
/// after [lockAfter] in the background.
class LockController extends ChangeNotifier {
  final SecureStore store;
  final BiometricAuth biometrics;
  final DateTime Function() clock;
  final int iterations;

  /// Runs the PBKDF2 hash; off the UI thread in the app, inline in tests.
  final Future<List<int>> Function(String pin, List<int> salt, int iterations) _derive;

  LockController(
    this.store,
    this.biometrics, {
    DateTime Function()? clock,
    this.iterations = PinHash.defaultIterations,
    bool hashInBackground = true,
  })  : clock = clock ?? DateTime.now,
        _derive = hashInBackground
            ? ((pin, salt, n) => Isolate.run(() => PinHash.derive(pin, salt, n)))
            : ((pin, salt, n) async => PinHash.derive(pin, salt, n));

  static const maxAttempts = 5;
  static const cooldown = Duration(seconds: 30);

  // secure-store keys
  static const _kHash = 'lock_pin_hash', _kSalt = 'lock_pin_salt', _kIter = 'lock_pin_iterations';
  static const _kLen = 'lock_pin_length', _kBio = 'lock_biometrics', _kAfter = 'lock_after';
  static const _kFails = 'lock_failed_attempts', _kCooldown = 'lock_cooldown_until';

  bool _hasPin = false;
  int pinLength = 0;
  bool biometricsAvailable = false;
  bool biometricsEnabled = false;
  LockAfter lockAfter = LockAfter.immediately;

  /// True while the lock screen covers the app.
  bool locked = false;

  /// Wrong PINs since the last success or cooldown.
  int failedAttempts = 0;
  DateTime? _cooldownUntil;

  DateTime? _backgroundAt;
  bool _away = false;
  bool _authenticating = false;
  int _external = 0;

  bool get enabled => _hasPin;
  bool get hasPin => _hasPin;
  bool get canUseBiometrics => enabled && biometricsEnabled && biometricsAvailable;

  /// Time left before another PIN may be tried (zero when none).
  Duration get cooldownLeft {
    final until = _cooldownUntil;
    if (until == null) return Duration.zero;
    final left = until.difference(clock());
    return left.isNegative ? Duration.zero : left;
  }

  bool get coolingDown => cooldownLeft > Duration.zero;
  int get attemptsLeft => maxAttempts - failedAttempts;

  /// Reads the saved lock. Call before the first frame so the app never flashes
  /// unlocked: when a PIN is set, the app starts [locked].
  Future<void> init() async {
    _hasPin = await store.read(_kHash) != null;
    locked = _hasPin; // set first: if a later read fails, the app still starts locked
    pinLength = int.tryParse(await store.read(_kLen) ?? '') ?? 0;
    biometricsEnabled = await store.read(_kBio) == '1';
    lockAfter = LockAfter.values[(int.tryParse(await store.read(_kAfter) ?? '') ?? 0).clamp(0, LockAfter.values.length - 1)];
    failedAttempts = int.tryParse(await store.read(_kFails) ?? '') ?? 0;
    final cd = int.tryParse(await store.read(_kCooldown) ?? '') ?? 0;
    _cooldownUntil = cd > 0 ? DateTime.fromMillisecondsSinceEpoch(cd) : null;
    biometricsAvailable = await biometrics.isAvailable();
    locked = _hasPin;
    notifyListeners();
  }

  // ---------------------------------------------------------------- PIN

  /// Sets (or changes) the PIN. [pin] and [confirm] must match and be 4–6 digits.
  /// Changing an existing PIN needs [currentPin]. Returns an error message, or null on success.
  Future<String?> setPin(String pin, {required String confirm, String? currentPin}) async {
    if (!PinHash.isValid(pin)) return 'Use ${PinHash.minLength}–${PinHash.maxLength} digits.';
    if (pin != confirm) return "PINs don't match. Try again.";
    if (_hasPin && (currentPin == null || !await _matches(currentPin))) return 'Current PIN is wrong.';
    final salt = PinHash.newSalt();
    final hash = await _derive(pin, salt, iterations);
    await store.write(_kSalt, base64.encode(salt));
    await store.write(_kIter, '$iterations');
    await store.write(_kLen, '${pin.length}');
    await store.write(_kHash, base64.encode(hash));
    await _resetAttempts();
    _hasPin = true;
    pinLength = pin.length;
    locked = false;
    notifyListeners();
    return null;
  }

  Future<bool> _matches(String pin) async {
    final hash = await store.read(_kHash), salt = await store.read(_kSalt);
    if (hash == null || salt == null) return false;
    final n = int.tryParse(await store.read(_kIter) ?? '') ?? iterations;
    return PinHash.same(await _derive(pin, base64.decode(salt), n), base64.decode(hash));
  }

  /// Checks [pin] on the lock screen. After [maxAttempts] wrong tries, no PIN is
  /// accepted for [cooldown] (also across restarts).
  Future<PinCheck> verifyPin(String pin) async {
    if (coolingDown) return PinCheck.coolingDown;
    if (await _matches(pin)) {
      await _resetAttempts();
      locked = false;
      notifyListeners();
      return PinCheck.ok;
    }
    await _countWrong();
    return PinCheck.wrong;
  }

  Future<void> _countWrong() async {
    failedAttempts++;
    if (failedAttempts >= maxAttempts) {
      failedAttempts = 0;
      _cooldownUntil = clock().add(cooldown);
      await store.write(_kCooldown, '${_cooldownUntil!.millisecondsSinceEpoch}');
    }
    await store.write(_kFails, '$failedAttempts');
    notifyListeners();
  }

  Future<void> _resetAttempts() async {
    failedAttempts = 0;
    _cooldownUntil = null;
    await store.delete(_kFails);
    await store.delete(_kCooldown);
  }

  /// Turns the lock off. Needs the PIN. Returns false (and counts a wrong try) if it is wrong.
  Future<bool> disable(String pin) async {
    if (coolingDown) return false;
    if (!await _matches(pin)) {
      await _countWrong();
      return false;
    }
    for (final k in [_kHash, _kSalt, _kIter, _kLen, _kBio, _kFails, _kCooldown]) {
      await store.delete(k);
    }
    _hasPin = false;
    pinLength = 0;
    biometricsEnabled = false;
    failedAttempts = 0;
    _cooldownUntil = null;
    locked = false;
    notifyListeners();
    return true;
  }

  // ---------------------------------------------------------------- biometrics

  /// Shows the fingerprint prompt; unlocks on success.
  Future<bool> unlockWithBiometrics() async {
    if (!canUseBiometrics || _authenticating) return false;
    final ok = await _guardAuth(() => biometrics.authenticate('Unlock Panarivu'));
    if (ok) {
      await _resetAttempts();
      locked = false;
      notifyListeners();
    }
    return ok;
  }

  /// Turning fingerprint on asks for a fingerprint first, so it is known to work.
  Future<bool> setBiometricsEnabled(bool on) async {
    if (on) {
      biometricsAvailable = await biometrics.isAvailable();
      if (!enabled || !biometricsAvailable) {
        notifyListeners();
        return false;
      }
      if (!await _guardAuth(() => biometrics.authenticate('Confirm fingerprint for Panarivu'))) return false;
    }
    biometricsEnabled = on;
    await store.write(_kBio, on ? '1' : '0');
    notifyListeners();
    return true;
  }

  Future<bool> _guardAuth(Future<bool> Function() run) async {
    _authenticating = true;
    try {
      return await run();
    } finally {
      _authenticating = false;
    }
  }

  Future<void> setLockAfter(LockAfter v) async {
    lockAfter = v;
    await store.write(_kAfter, '${v.index}');
    notifyListeners();
  }

  // ---------------------------------------------------------------- lifecycle

  /// Runs [action] (a file picker, the share sheet…) without the trip to another
  /// app counting as leaving Panarivu.
  Future<T> whileExternal<T>(Future<T> Function() action) async {
    _external++;
    try {
      return await action();
    } finally {
      _external--;
      _backgroundAt = null;
      _away = false;
    }
  }

  /// The app went to the background (hidden / paused). The fingerprint prompt and
  /// [whileExternal] actions don't count.
  void onBackground() {
    if (!enabled || _authenticating || _external > 0) return;
    _away = true;
    if (locked) return;
    _backgroundAt ??= clock();
    if (lockAfter.grace == Duration.zero) lock();
  }

  /// The app is visible again: lock if it was away at least the grace period, and
  /// offer the fingerprint once. Returning from the fingerprint prompt itself is not
  /// "coming back", so a cancelled prompt does not pop up again.
  void onResume() {
    if (!_away) return;
    _away = false;
    final at = _backgroundAt;
    _backgroundAt = null;
    if (!locked && at != null && clock().difference(at) >= lockAfter.grace) lock();
    if (locked && canUseBiometrics) unlockWithBiometrics();
  }

  void lock() {
    if (!enabled || locked) return;
    locked = true;
    notifyListeners();
  }
}
