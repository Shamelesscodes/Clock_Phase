import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/app/app.dart';
import 'package:openclock/app/providers.dart';
import 'package:openclock/data/prefs/settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Only the selected tab draws its filled icon, so this *is* the current tab.
const _selectedIcon = {
  'Faces': Icons.watch_later,
  'Library': Icons.grid_view,
  'Settings': Icons.tune,
};

/// And only the unselected ones draw the outlined variant, which is what has
/// to be tapped to move.
const _unselectedIcon = {
  'Faces': Icons.watch_later_outlined,
  'Library': Icons.grid_view_outlined,
  'Settings': Icons.tune_outlined,
};

void expectTab(String label) {
  for (final entry in _selectedIcon.entries) {
    expect(
      find.byIcon(entry.value),
      entry.key == label ? findsOneWidget : findsNothing,
      reason: 'expected to be on $label',
    );
  }
}

Future<void> goToTab(WidgetTester tester, String label) async {
  await tester.tap(find.byIcon(_unselectedIcon[label]!));
  await tester.pumpAndSettle();
}

/// Presses the system back button the way Android delivers it.
Future<void> pressBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

/// Whether the shell would let a back press reach the platform.
///
/// Found by predicate rather than by type: `PopScope` is generic, and which
/// argument the shell's own inference landed on is not something a test should
/// have to guess at.
bool popsToPlatform(WidgetTester tester) {
  final scopes = tester.widgetList(
    find.descendant(
      of: find.byType(RootShell),
      matching: find.byWidgetPredicate((widget) => widget is PopScope),
    ),
  );
  for (final widget in scopes) {
    if (widget is PopScope) return widget.canPop;
  }
  fail('the shell has no PopScope guarding the back button');
}

Future<void> pumpShell(WidgetTester tester) async {
  // The Library tab reads the face database straight out of a provider, and a
  // widget test has no sqflite plugin behind it, so that tab throws while
  // building. Which is fine: these tests are about the shell around the tabs
  // rather than their contents, so that one error is dropped and everything
  // else still fails the test.
  //
  // Installed here rather than in `setUp` because the test binding replaces
  // the handler when the body starts, and restores it when the body ends.
  final reportToTest = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exception is UnimplementedError) return;
    reportToTest?.call(details);
  };

  SharedPreferences.setMockInitialValues({});
  final store = SettingsStore(await SharedPreferences.getInstance());

  await tester.pumpWidget(
    ProviderScope(
      overrides: [settingsStoreProvider.overrideWithValue(store)],
      child: const MaterialApp(home: RootShell()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('back from Settings goes to Faces, not out of the app', (
    tester,
  ) async {
    // The tabs are a PageView rather than a navigator stack, so without a
    // PopScope there was nothing between "back" and the launcher: opening
    // Settings and pressing back closed the whole app.
    await pumpShell(tester);
    expectTab('Faces');

    await goToTab(tester, 'Settings');
    expectTab('Settings');
    expect(popsToPlatform(tester), isFalse);

    await pressBack(tester);
    expectTab('Faces');
  });

  testWidgets('and back from Library does too', (tester) async {
    await pumpShell(tester);
    await goToTab(tester, 'Library');
    expectTab('Library');
    expect(popsToPlatform(tester), isFalse);

    await pressBack(tester);
    expectTab('Faces');
  });

  testWidgets('back on Faces is still allowed to leave', (tester) async {
    // The other half of the contract. Consuming every back press would trap
    // the user in the app, which is worse than the bug being fixed.
    await pumpShell(tester);
    expectTab('Faces');
    expect(popsToPlatform(tester), isTrue);
  });

  testWidgets('a swipe between tabs arms the same guard', (tester) async {
    // The tabs can be swiped as well as tapped, and back has to mean the same
    // thing however the user got there.
    await pumpShell(tester);
    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1200);
    await tester.pumpAndSettle();

    expectTab('Library');
    expect(popsToPlatform(tester), isFalse);

    await pressBack(tester);
    expectTab('Faces');
    expect(popsToPlatform(tester), isTrue);
  });
}
