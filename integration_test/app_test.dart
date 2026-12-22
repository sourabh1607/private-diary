// Firebase Test Lab instrumentation test for Private Diary.
//
// Runs on a fresh install (the Robo crawl stopped at the first-launch PIN
// screen, so this scripted test gets past it): sets a dummy PIN, creates a
// dummy entry, verifies it in the list, then checks Settings shows the
// manual backup option. Dummy data only — never real diary content.

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:private_diary/main.dart' as app;
import 'package:private_diary/main.dart' show LockScreen;
import 'package:private_diary/screens2.dart';

const _dummyPin = '1234';
const _dummyTitle = 'Test Lab dummy entry';
const _dummyBody = 'Dummy body text for automated testing.';

/// Breadcrumb for logcat, so a Test Lab failure shows exactly where the
/// test stopped.
void _log(String message) => debugPrint('[PD-TEST] $message');

/// Visible Text contents, for diagnosing a stuck screen from logcat.
String _visibleTexts() {
  final texts = find
      .byType(Text)
      .evaluate()
      .map((e) => (e.widget as Text).data)
      .whereType<String>()
      .take(25)
      .join(' | ');
  return texts.isEmpty ? '(no Text widgets)' : texts;
}

/// Pump until [finder] matches at least one widget, or fail after [timeout].
Future<void> _waitFor(
  WidgetTester tester,
  Finder finder, {
  String? what,
  Duration timeout = const Duration(seconds: 60),
}) async {
  _log('waiting for ${what ?? finder}');
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 250));
    if (finder.evaluate().isNotEmpty) {
      _log('found ${what ?? finder}');
      return;
    }
  }
  _log('TIMEOUT waiting for ${what ?? finder}; visible: ${_visibleTexts()}');
  fail('Timed out waiting for ${what ?? finder}');
}

/// Poll (without failing) for home to appear within [timeout].
Future<bool> _pollForHome(
  WidgetTester tester, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 250));
    if (find.text('Entries').evaluate().isNotEmpty) return true;
  }
  return find.text('Entries').evaluate().isNotEmpty;
}

/// Get past the PIN screen, robustly.
///
/// A profile-mode Test Lab run once entered the PIN, tapped, and then sat
/// on the lock screen with the keyboard up for 60s (no crash) — possibly
/// the keyboard covered the button so the tap missed, or timing differed.
/// So: enter PIN (+confirm), dismiss the keyboard via the IME done action
/// (which also fires the field's onSubmitted -> submit, a redundant path)
/// and unfocus, ensureVisible + tap the button if still on the lock
/// screen, poll for home, and retry the whole entry once/twice if still
/// locked. Breadcrumbs at every step.
Future<void> _passLockScreen(WidgetTester tester) async {
  final setPinButton = find.text('Set PIN and start');
  final unlockButton = find.text('Unlock');
  final deadline = DateTime.now().add(const Duration(seconds: 60));
  while (setPinButton.evaluate().isEmpty && unlockButton.evaluate().isEmpty) {
    if (DateTime.now().isAfter(deadline)) {
      _log('lock screen never appeared; visible: ${_visibleTexts()}');
      fail('Neither PIN setup nor unlock screen appeared');
    }
    await tester.pump(const Duration(milliseconds: 250));
  }
  final firstRun = setPinButton.evaluate().isNotEmpty;
  _log('lock screen shown (firstRun=$firstRun)');

  for (var attempt = 1; attempt <= 3; attempt++) {
    if (find.byType(LockScreen).evaluate().isEmpty) {
      _log('lock screen already gone before attempt $attempt');
      return;
    }
    final pinFields = find.descendant(
      of: find.byType(LockScreen),
      matching: find.byType(TextField),
    );
    expect(pinFields, findsWidgets);
    if (firstRun) {
      expect(pinFields, findsNWidgets(2));
      await tester.enterText(pinFields.at(0), _dummyPin);
      _log('attempt $attempt: PIN entered');
      await tester.enterText(pinFields.at(1), _dummyPin);
      _log('attempt $attempt: confirm PIN entered');
    } else {
      await tester.enterText(pinFields.first, _dummyPin);
      _log('attempt $attempt: PIN entered (unlock)');
    }
    await tester.pump(const Duration(milliseconds: 300));

    // Dismiss the keyboard so it cannot cover the button. The IME done
    // action also triggers onSubmitted -> _submit() in the app, so this
    // may unlock by itself; the explicit tap below is the second path.
    try {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      _log('attempt $attempt: IME done action sent');
    } catch (e) {
      _log('attempt $attempt: IME done action failed: $e');
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 500));
    await _settle(tester);

    if (await _pollForHome(tester, timeout: const Duration(seconds: 3))) {
      _log('attempt $attempt: home reached after keyboard dismiss');
      return;
    }

    // Still locked: tap the button explicitly.
    final button = firstRun ? setPinButton : unlockButton;
    if (button.evaluate().isNotEmpty) {
      await tester.ensureVisible(button);
      await tester.pump(const Duration(milliseconds: 300));
      _log('attempt $attempt: tapping ${firstRun ? 'Set PIN and start' : 'Unlock'}');
      await tester.tap(button, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 500));
    } else {
      _log('attempt $attempt: button not found; visible: ${_visibleTexts()}');
    }

    if (await _pollForHome(tester)) {
      _log('attempt $attempt: home reached after tap');
      return;
    }
    _log(
      'attempt $attempt: still not home after 10s; '
      'lockScreen=${find.byType(LockScreen).evaluate().isNotEmpty}; '
      'visible: ${_visibleTexts()}',
    );
  }
  fail('Could not get past PIN screen after 3 attempts');
}

/// pumpAndSettle, but never hang the whole test on a perpetual animation
/// (progress indicator, snackbar timer, …).
Future<void> _settle(WidgetTester tester) async {
  try {
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 15),
    );
  } catch (_) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'fresh install: set PIN, create entry, backup option in Settings',
    (tester) async {
      _log('starting app');
      app.main();

      // --- First launch: PIN setup ("Set PIN and start"), or the unlock
      // screen if a PIN somehow already exists on this device.
      await _passLockScreen(tester);

      // --- Home: bottom navigation with Entries / Calendar / Settings.
      await _waitFor(tester, find.text('Entries'), what: 'home Entries tab');
      _log('home reached');
      await _settle(tester);
      expect(find.text('Calendar'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);

      // --- Create a dummy entry via the "New entry" FAB.
      final newEntryFab = find.byTooltip('New entry');
      await _waitFor(tester, newEntryFab, what: 'New entry button');
      _log('tapping New entry');
      await tester.tap(newEntryFab);
      await _waitFor(tester, find.byType(Editor), what: 'entry editor');
      await _settle(tester);
      expect(find.text('New entry'), findsOneWidget);

      // Editor fields in order: Title, Tags, body block ("Write…").
      final editorFields = find.descendant(
        of: find.byType(Editor),
        matching: find.byType(TextField),
      );
      expect(editorFields, findsNWidgets(3));
      await tester.enterText(editorFields.at(0), _dummyTitle);
      await tester.enterText(editorFields.at(2), _dummyBody);
      await _settle(tester);

      _log('tapping Save');
      await tester.tap(find.text('Save'));

      // --- Back on home, the saved entry shows in the list.
      await _waitFor(
        tester,
        find.text(_dummyTitle),
        what: 'saved entry in list',
      );
      await _settle(tester);
      expect(find.text(_dummyTitle), findsWidgets);

      // --- Settings: manual backup option is present.
      _log('tapping Settings tab');
      await tester.tap(find.text('Settings'));
      await _settle(tester);

      final backupOption = find.text('Save backup to Drive / Files');
      // scrollUntilVisible needs the Scrollable itself (not the ListView
      // wrapping it), scoped to SettingsTab so other tabs' scrollables in
      // the tree can't make the finder ambiguous. If the tile is already
      // built (visible or in the cache extent), ensureVisible is enough.
      if (backupOption.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          backupOption,
          300,
          scrollable: find
              .descendant(
                of: find.byType(SettingsTab),
                matching: find.byType(Scrollable),
              )
              .first,
          maxScrolls: 30,
        );
      }
      await _settle(tester);
      expect(backupOption, findsOneWidget);
      await tester.ensureVisible(backupOption);
      await _settle(tester);
      expect(backupOption, findsOneWidget);
      _log('backup option verified; test complete');
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
