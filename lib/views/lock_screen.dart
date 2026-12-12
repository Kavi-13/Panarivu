import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/lock_controller.dart';
import '../core/theme.dart';
import 'widgets/pin_pad.dart';

/// Full-screen cover shown above the whole app while [LockController.locked]:
/// logo, PIN pad, "Use fingerprint", and the wrong-PIN / cooldown message.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String _pin = '';
  String? _error;
  bool _checking = false;
  Timer? _tick;

  LockController get _lock => context.read<LockController>();

  @override
  void initState() {
    super.initState();
    // At launch, offer the fingerprint straight away. (Locked in the background,
    // the controller offers it when the app comes back.)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final visible = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      if (mounted && visible && _lock.canUseBiometrics) _lock.unlockWithBiometrics();
    });
    _startTickIfCooling();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// Re-renders every second while a cooldown runs, so the countdown moves.
  void _startTickIfCooling() {
    _tick?.cancel();
    if (!_lock.coolingDown) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() {});
      if (!_lock.coolingDown) t.cancel();
    });
  }

  Future<void> _digit(String d) async {
    final lock = _lock;
    if (_checking || lock.coolingDown || _pin.length >= lock.pinLength) return;
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length < lock.pinLength) return;
    setState(() => _checking = true);
    final r = await lock.verifyPin(_pin);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _pin = '';
      _error = switch (r) {
        PinCheck.ok => null,
        PinCheck.wrong when lock.coolingDown => null,
        PinCheck.wrong => 'Wrong PIN · ${lock.attemptsLeft} ${lock.attemptsLeft == 1 ? 'try' : 'tries'} left',
        PinCheck.coolingDown => null,
      };
    });
    _startTickIfCooling();
  }

  @override
  Widget build(BuildContext context) {
    final lock = context.watch<LockController>();
    final cooling = lock.coolingDown;
    final message = cooling
        ? 'Too many wrong tries. Try again in ${lock.cooldownLeft.inSeconds + 1} s.'
        : (_error ?? '');
    return Material(
      color: AppColors.bg,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: c.maxHeight),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl, vertical: AppSpace.xl),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Image.asset('assets/brand/mark.png', width: 72, height: 72, semanticLabel: 'Panarivu logo'),
                  const SizedBox(height: AppSpace.lg),
                  Text('Panarivu is locked', style: AppText.cardTitle.copyWith(fontSize: 20)),
                  const SizedBox(height: AppSpace.xs),
                  Text('Enter your PIN', style: AppText.small),
                  const SizedBox(height: AppSpace.xl),
                  PinDots(filled: _pin.length, count: lock.pinLength),
                  const SizedBox(height: AppSpace.md),
                  SizedBox(
                    height: 40,
                    child: Semantics(
                      liveRegion: true,
                      child: Text(message,
                          textAlign: TextAlign.center,
                          style: AppText.small.copyWith(color: cooling ? AppColors.warn : AppColors.expense)),
                    ),
                  ),
                  PinPad(
                    enabled: !cooling && !_checking,
                    onDigit: _digit,
                    onDelete: () => setState(() => _pin = _pin.isEmpty ? '' : _pin.substring(0, _pin.length - 1)),
                    leading: lock.canUseBiometrics
                        ? Semantics(
                            button: true,
                            label: 'Use fingerprint',
                            excludeSemantics: true,
                            child: IconButton(
                              iconSize: 32,
                              color: AppColors.primary,
                              onPressed: lock.unlockWithBiometrics,
                              icon: const Icon(Icons.fingerprint),
                            ),
                          )
                        : null,
                  ),
                  if (lock.canUseBiometrics) ...[
                    const SizedBox(height: AppSpace.md),
                    TextButton.icon(
                      onPressed: lock.unlockWithBiometrics,
                      icon: const Icon(Icons.fingerprint),
                      label: const Text('Use fingerprint'),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Runs [action] (file picker, share sheet, save dialog) without the app lock
/// treating the trip to another app as leaving Panarivu.
Future<T> outsideApp<T>(BuildContext context, Future<T> Function() action) {
  final lock = context.read<LockController?>();
  return lock == null ? action() : lock.whileExternal(action);
}
