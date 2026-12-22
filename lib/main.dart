import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:local_auth/local_auth.dart';

import 'app_state.dart';
import 'screens.dart';
import 'screens2.dart';
import 'services.dart';

void main() => runApp(const DiaryApp());

ThemeData diaryTheme(String name) {
  final (brightness, seed, surface) = switch (name) {
    'dark' => (
      Brightness.dark,
      const Color(0xFFC08A5C),
      const Color(0xFF171410),
    ),
    'sepia' => (
      Brightness.light,
      const Color(0xFF8A6D3B),
      const Color(0xFFF3E9D2),
    ),
    _ => (Brightness.light, const Color(0xFF9A5B3C), const Color(0xFFFBF7EF)),
  };
  final scheme = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
    surface: surface,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: surface,
    cardTheme: CardThemeData(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontFamily: 'serif',
        fontSize: 22,
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: surface),
  );
}

class DiaryApp extends StatefulWidget {
  const DiaryApp({super.key});
  @override
  State<DiaryApp> createState() => _DiaryAppState();
}

class _DiaryAppState extends State<DiaryApp> with WidgetsBindingObserver {
  final state = AppState();
  bool? hasPin;
  bool locked = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  Future<void> _init() async {
    await state.init();
    hasPin = await Settings.hasPin();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused &&
        !LockGuard.suppressed &&
        hasPin == true) {
      setState(() => locked = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => MaterialApp(
        title: 'Private Diary',
        debugShowCheckedModeBanner: false,
        theme: diaryTheme(state.themeName),
        home: !state.ready || hasPin == null
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : locked
            ? LockScreen(
                state: state,
                firstRun: hasPin == false,
                onUnlocked: () => setState(() {
                  locked = false;
                  hasPin = true;
                }),
              )
            : HomeShell(state: state),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.state});
  final AppState state;
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return Scaffold(
      appBar: AppBar(title: const Text('Private Diary')),
      floatingActionButton: tab == 2
          ? null
          : FloatingActionButton(
              tooltip: 'New entry',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => Editor(state: state)),
              ),
              child: const Icon(Icons.add),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.book), label: 'Entries'),
          NavigationDestination(
            icon: Icon(Icons.calendar_month),
            label: 'Calendar',
          ),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
      body: IndexedStack(
        index: tab,
        children: [
          EntriesTab(state: state),
          CalendarTab(state: state),
          SettingsTab(state: state),
        ],
      ),
    );
  }
}

class LockScreen extends StatefulWidget {
  const LockScreen({
    super.key,
    required this.state,
    required this.firstRun,
    required this.onUnlocked,
  });
  final AppState state;
  final bool firstRun;
  final VoidCallback onUnlocked;
  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final pinCtrl = TextEditingController();
  final confirmCtrl = TextEditingController();
  String? error;
  int attempts = 0;
  int waitSeconds = 0;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    if (!widget.firstRun && widget.state.biometric) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _biometric());
    }
  }

  @override
  void dispose() {
    pinCtrl.dispose();
    confirmCtrl.dispose();
    timer?.cancel();
    super.dispose();
  }

  Future<void> _biometric() async {
    try {
      final ok = await LockGuard.run(
        () => LocalAuthentication().authenticate(
          localizedReason: 'Unlock your diary',
          biometricOnly: true,
          persistAcrossBackgrounding: true,
        ),
      );
      if (ok) widget.onUnlocked();
    } catch (_) {
      // Fall back to PIN quietly.
    }
  }

  void _startWait(int seconds) {
    waitSeconds = seconds;
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => waitSeconds--);
      if (waitSeconds <= 0) t.cancel();
    });
  }

  Future<void> _submit() async {
    final pin = pinCtrl.text.trim();
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      setState(() => error = 'PIN must be 4–6 digits.');
      return;
    }
    if (widget.firstRun) {
      if (pin != confirmCtrl.text.trim()) {
        setState(() => error = 'PINs do not match.');
        return;
      }
      await Settings.setPin(pin);
      widget.onUnlocked();
      return;
    }
    if (await Settings.checkPin(pin)) {
      widget.onUnlocked();
    } else {
      attempts++;
      pinCtrl.clear();
      final wait = attempts >= 3 ? (attempts - 2) * 5 : 0;
      setState(
        () =>
            error = wait > 0 ? 'Wrong PIN. Wait $wait seconds.' : 'Wrong PIN.',
      );
      if (wait > 0) _startWait(wait);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.book, size: 56, color: theme.colorScheme.primary),
                const SizedBox(height: 16),
                Text(
                  'Private Diary',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontFamily: 'serif',
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.firstRun
                      ? 'Set a PIN to lock your diary.\n'
                            'There is no PIN recovery — remember it, and keep '
                            'a backup ZIP somewhere safe.'
                      : 'Enter your PIN to unlock.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: pinCtrl,
                  obscureText: true,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 24, letterSpacing: 8),
                  decoration: const InputDecoration(
                    labelText: 'PIN',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
                if (widget.firstRun) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmCtrl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 24, letterSpacing: 8),
                    decoration: const InputDecoration(
                      labelText: 'Confirm PIN',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                ],
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: waitSeconds > 0 ? null : _submit,
                    child: Text(
                      waitSeconds > 0
                          ? 'Wait $waitSeconds s'
                          : widget.firstRun
                          ? 'Set PIN and start'
                          : 'Unlock',
                    ),
                  ),
                ),
                if (!widget.firstRun && widget.state.biometric) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('Use fingerprint / face'),
                    onPressed: _biometric,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
