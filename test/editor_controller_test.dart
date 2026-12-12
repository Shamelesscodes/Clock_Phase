import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/domain/clock_element.dart';
import 'package:openclock/domain/clock_face.dart';
import 'package:openclock/features/editor/editor_controller.dart';

ClockFace baseFace() => const ClockFace(
  id: 'base',
  name: 'Base',
  author: Author(name: 'Tester'),
  elements: [
    TimeElement(id: 'time', yRatio: 0.4),
    DateElement(id: 'date', yRatio: 0.6),
  ],
);

void main() {
  group('selection', () {
    test('starts on the topmost element', () {
      expect(EditorController(baseFace()).selectedId, 'date');
    });

    test('hitTest picks the topmost element under the point', () {
      final controller = EditorController(baseFace());
      const size = Size(400, 400);

      expect(controller.hitTest(const Offset(0.5, 0.6), size), 'date');
      expect(controller.hitTest(const Offset(0.5, 0.4), size), 'time');
      expect(controller.hitTest(const Offset(0.02, 0.02), size), isNull);
    });

    test('hitTest ignores locked and hidden elements', () {
      final controller = EditorController(baseFace())
        ..toggleLock('date')
        ..toggleVisibility('time');
      const size = Size(400, 400);

      expect(controller.hitTest(const Offset(0.5, 0.6), size), isNot('date'));
      expect(controller.hitTest(const Offset(0.5, 0.4), size), isNull);
    });
  });

  group('editing', () {
    test('adds an element and selects it', () {
      final controller = EditorController(baseFace())
        ..addElement(ElementKind.shape);

      expect(controller.face.elements, hasLength(3));
      expect(controller.face.elements.last, isA<ShapeElement>());
      expect(controller.selectedId, controller.face.elements.last.id);
    });

    test('moving clamps to the canvas', () {
      final controller = EditorController(baseFace())
        ..select('time')
        ..moveSelectedTo(1.8, -0.5);

      final element = controller.selected!;
      expect(element.xRatio, 1.0);
      expect(element.yRatio, 0.0);
    });

    test('a move preserves the element subtype and its properties', () {
      final controller = EditorController(baseFace())
        ..select('time')
        ..moveSelectedTo(0.2, 0.3);

      final element = controller.selected!;
      expect(element, isA<TimeElement>());
      expect((element as TimeElement).showSeconds, isTrue);
      expect(element.fontSizeSp, 54);
    });

    test('deleting moves the selection to a surviving element', () {
      final controller = EditorController(baseFace())
        ..select('date')
        ..deleteSelected();

      expect(controller.face.elements, hasLength(1));
      expect(controller.selectedId, 'time');
    });

    test('deleting the last element clears the selection', () {
      final controller = EditorController(baseFace())
        ..select('date')
        ..deleteSelected()
        ..deleteSelected();

      expect(controller.face.elements, isEmpty);
      expect(controller.selectedId, isNull);
    });

    test('duplicating inserts an offset copy above the source', () {
      final controller = EditorController(baseFace())
        ..select('time')
        ..duplicateSelected();

      expect(controller.face.elements, hasLength(3));
      final copy = controller.face.elements[1];
      expect(copy.id, isNot('time'));
      expect(copy, isA<TimeElement>());
      expect(copy.xRatio, greaterThan(0.5));
      expect(controller.selectedId, copy.id);
    });
  });

  group('layer order', () {
    test('moves the selection through the stack', () {
      final controller = EditorController(baseFace())..select('time');

      controller.moveLayer(LayerMove.top);
      expect(controller.face.elements.last.id, 'time');

      controller.moveLayer(LayerMove.bottom);
      expect(controller.face.elements.first.id, 'time');

      controller.moveLayer(LayerMove.up);
      expect(controller.face.elements.last.id, 'time');
    });

    test('moving past an end is a no-op', () {
      final controller = EditorController(baseFace())..select('date');
      final before = controller.face.elements.map((e) => e.id).toList();

      controller.moveLayer(LayerMove.up);
      expect(controller.face.elements.map((e) => e.id).toList(), before);
      expect(controller.canUndo, isFalse);
    });

    test('reorder rearranges by index', () {
      final controller = EditorController(baseFace())..reorder(0, 1);
      expect(controller.face.elements.map((e) => e.id).toList(), [
        'date',
        'time',
      ]);
    });
  });

  group('history', () {
    test('undo and redo walk the edit stack', () {
      final controller = EditorController(baseFace());
      expect(controller.canUndo, isFalse);

      controller.addElement(ElementKind.text);
      expect(controller.face.elements, hasLength(3));
      expect(controller.canUndo, isTrue);

      controller.undo();
      expect(controller.face.elements, hasLength(2));
      expect(controller.canRedo, isTrue);

      controller.redo();
      expect(controller.face.elements, hasLength(3));
    });

    test('a new edit clears the redo stack', () {
      final controller = EditorController(baseFace())
        ..addElement(ElementKind.text)
        ..undo();
      expect(controller.canRedo, isTrue);

      controller.addElement(ElementKind.shape);
      expect(controller.canRedo, isFalse);
    });

    test('a drag produces exactly one undo entry', () {
      final controller = EditorController(baseFace())..select('time');

      controller.beginGesture();
      for (var i = 1; i <= 20; i++) {
        controller.moveSelectedTo(0.5 + i * 0.01, 0.4);
      }
      controller.endGesture();

      controller.undo();
      expect(controller.selected!.xRatio, closeTo(0.5, 1e-9));
      expect(controller.canUndo, isFalse);
    });

    test('a gesture that changes nothing leaves no undo entry', () {
      final controller = EditorController(baseFace())..select('time');
      controller.beginGesture();
      controller.endGesture();
      expect(controller.canUndo, isFalse);
    });

    test('undo restores a selection that was deleted', () {
      final controller = EditorController(baseFace())
        ..select('date')
        ..deleteSelected();
      expect(controller.selectedId, 'time');

      controller.undo();
      expect(controller.face.elements, hasLength(2));
      expect(controller.face.elements.any((e) => e.id == 'date'), isTrue);
    });

    test('isDirty tracks whether anything changed', () {
      final controller = EditorController(baseFace());
      expect(controller.isDirty, isFalse);

      controller.setName('Renamed');
      expect(controller.isDirty, isTrue);
    });
  });

  group('prepareForSave', () {
    test('forks a built-in instead of overwriting it', () {
      final builtIn = baseFace().copyWith(metadata: {'builtIn': 'true'});
      final saved = EditorController(builtIn).prepareForSave(authorName: 'Me');

      expect(saved.id, isNot('base'));
      expect(saved.parentClockId, 'base');
      expect(saved.originalCreator, 'Tester');
      expect(saved.author.name, 'Me');
      expect(saved.isBuiltIn, isFalse);
      // The user's own name survives the fork rather than being renamed.
      expect(saved.name, 'Base');
    });

    test('saves a user face in place', () {
      final saved = EditorController(
        baseFace(),
      ).prepareForSave(authorName: 'Me');
      expect(saved.id, 'base');
      expect(saved.parentClockId, isNull);
    });
  });

  group('power estimate', () {
    test('rates a true-black design far below a bright one', () {
      final dark = EditorController(
        baseFace().copyWith(background: const SolidBackground(0xFF000000)),
      );
      final bright = EditorController(
        baseFace().copyWith(background: const SolidBackground(0xFFFFFFFF)),
      );

      expect(dark.powerScore, lessThan(bright.powerScore));
      expect(dark.powerLabel, 'Very low');
      expect(bright.powerLabel, 'High');
    });

    test('stays within 0 and 1 for extreme designs', () {
      final controller = EditorController(
        ClockFace(
          id: 'x',
          name: 'x',
          author: const Author(name: 'a'),
          background: const SolidBackground(0xFFFFFFFF),
          elements: List.generate(
            50,
            (i) => TimeElement(id: 't$i', color: 0xFFFFFFFF, fontSizeSp: 200),
          ),
        ),
      );
      expect(controller.powerScore, inInclusiveRange(0.0, 1.0));
    });

    test('hidden elements do not count toward draw', () {
      final visible = EditorController(baseFace()).powerScore;
      final hidden = EditorController(
        baseFace().copyWith(
          elements: baseFace().elements
              .map((e) => e.copyBase(visible: false))
              .toList(),
        ),
      ).powerScore;
      expect(hidden, lessThan(visible));
    });
  });

  test('hitBoxOf never returns a target too small to touch', () {
    const tiny = TextElement(id: 't', text: '', fontSizeSp: 1);
    final box = hitBoxOf(tiny, const Size(400, 400));
    expect(box.width, greaterThanOrEqualTo(44));
    expect(box.height, greaterThanOrEqualTo(44));
  });
}
