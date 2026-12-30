import 'package:flutter/widgets.dart';

/// Tells the screens showing seeds that some were created outside the app.
///
/// While the app is in the background changes are only remembered; listeners
/// are called once when it comes back, however many changes there were.
class ExternalSeedChanges extends ChangeNotifier with WidgetsBindingObserver {
  static final instance = ExternalSeedChanges._();

  /// The same for expenses and incomes, whose balances and wallets must be worked out again.
  static final expenses = ExternalSeedChanges._();
  static final events = ExternalSeedChanges._();

  bool _observing = false;
  bool _pending = false;

  ExternalSeedChanges._();

  void report() {
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
    _pending = true;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) _flush();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _flush();
  }

  void _flush() {
    if (!_pending) return;
    _pending = false;
    notifyListeners();
  }
}
