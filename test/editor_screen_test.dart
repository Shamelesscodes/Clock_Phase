import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/app/providers.dart';
import 'package:openclock/data/prefs/settings_store.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/features/editor/code_editor_view.dart';
import 'package:openclock/features/editor/editor_canvas.dart';
import 'package:openclock/features/editor/editor_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

ClockFace testFace() => const ClockFace(
  id: 'test',
  name: 'Test Face',
  author: Author(name: 'Tester'),
  elements: [
    TimeElement(id: 'time', yRatio: 0.4),
    TextElement(id: 'label', yRatio: 0.75, text: 'subtitle'),
  ],
);

/// The code view's only text field, as opposed to the toolbar's name field.
Finder codeField() => find.descendant(
  of: find.byType(CodeEditorView),
  matching: find.byType(TextField),
);

/// Debounce plus slack, so a typed edit has definitely been applied.
const _settle = Duration(milliseconds: 450);

Future<void> pumpEditor(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final store = SettingsStore(await SharedPreferences.getInstance());

  await tester.pumpWidget(
    ProviderScope(
      overrides: [settingsStoreProvider.overrideWithValue(store)],
      child: MaterialApp(home: EditorScreen(face: testFace())),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens on the visual editor', (tester) async {
    await pumpEditor(tester);

    expect(find.byType(EditorCanvas), findsOneWidget);
    expect(find.byType(CodeEditorView), findsNothing);
    // The three-way switch is present from the start.
    expect(find.text('Visual'), findsOneWidget);
    expect(find.text('Code'), findsOneWidget);
    expect(find.text('Split'), findsOneWidget);
  });

  testWidgets('the code view shows the face as YAML', (tester) async {
    await pumpEditor(tester);

    await tester.tap(find.text('Code'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(codeField());
    expect(field.controller!.text, contains('name: Test Face'));
    expect(field.controller!.text, contains('type: TIME'));
    expect(field.controller!.text, contains('text: subtitle'));
  });

  testWidgets('split shows the canvas and the document together', (
    tester,
  ) async {
    await pumpEditor(tester);

    await tester.tap(find.text('Split'));
    await tester.pumpAndSettle();

    expect(find.byType(EditorCanvas), findsOneWidget);
    expect(find.byType(CodeEditorView), findsOneWidget);
  });

  testWidgets('editing the document updates the canvas', (tester) async {
    await pumpEditor(tester);
    await tester.tap(find.text('Split'));
    await tester.pumpAndSettle();

    final controller = tester.widget<TextField>(codeField()).controller!;
    await tester.enterText(
      codeField(),
      controller.text.replaceAll('text: subtitle', 'text: rewritten'),
    );
    await tester.pump(_settle);

    final canvas = tester.widget<EditorCanvas>(find.byType(EditorCanvas));
    expect(
      canvas.controller.face.elements.whereType<TextElement>().single.text,
      'rewritten',
    );
  });

  testWidgets('invalid syntax shows a banner and keeps the last good face', (
    tester,
  ) async {
    await pumpEditor(tester);
    await tester.tap(find.text('Split'));
    await tester.pumpAndSettle();

    final before = tester
        .widget<EditorCanvas>(find.byType(EditorCanvas))
        .controller
        .face;

    await tester.enterText(codeField(), 'name: [unclosed\n');
    await tester.pump(_settle);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('still showing your last valid design'),
      findsOneWidget,
    );
    final after = tester
        .widget<EditorCanvas>(find.byType(EditorCanvas))
        .controller
        .face;
    expect(identical(after, before), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving the code view applies a pending edit', (tester) async {
    await pumpEditor(tester);
    await tester.tap(find.text('Code'));
    await tester.pumpAndSettle();

    final controller = tester.widget<TextField>(codeField()).controller!;
    await tester.enterText(
      codeField(),
      controller.text.replaceAll('name: Test Face', 'name: Renamed'),
    );

    // Switch back before the debounce could have fired.
    await tester.tap(find.text('Visual'));
    await tester.pumpAndSettle();

    final canvas = tester.widget<EditorCanvas>(find.byType(EditorCanvas));
    expect(canvas.controller.face.name, 'Renamed');
  });

  testWidgets('the gutter tracks the text as it is typed', (tester) async {
    await pumpEditor(tester);
    await tester.tap(find.text('Code'));
    await tester.pumpAndSettle();

    final controller = tester.widget<TextField>(codeField()).controller!;
    final lines = '\n'.allMatches(controller.text).length + 1;
    expect(find.text('$lines'), findsOneWidget);

    // Numbering must follow immediately, not a debounce later — the new line
    // is nowhere near a parse.
    await tester.enterText(codeField(), '${controller.text}\n\n');
    await tester.pump();

    expect(find.text('${lines + 2}'), findsOneWidget);
  });

  testWidgets('a snippet button adds an element', (tester) async {
    await pumpEditor(tester);
    await tester.tap(find.text('Split'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add Text'));
    await tester.pumpAndSettle();

    final canvas = tester.widget<EditorCanvas>(find.byType(EditorCanvas));
    expect(canvas.controller.face.elements, hasLength(3));
    expect(find.textContaining('still showing'), findsNothing);
  });
}
