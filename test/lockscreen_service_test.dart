import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/services/lockscreen_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const service = LockscreenService();
  final calls = <MethodCall>[];

  /// Answers the channel with [reply], or throws when it is an [Exception].
  void platform(Object? Function(MethodCall call) respond) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(LockscreenService.defaultChannel, (
          call,
        ) async {
          calls.add(call);
          final answer = respond(call);
          if (answer is Exception) throw answer;
          return answer;
        });
  }

  setUp(calls.clear);

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(LockscreenService.defaultChannel, null);
  });

  group('showing over the keyguard', () {
    test(
      'enabling and disabling are the same call with opposite arguments',
      () async {
        platform((_) => true);

        expect(await service.enableShowWhenLocked(), isTrue);
        expect(await service.disableShowWhenLocked(), isTrue);

        expect(calls.map((c) => c.method), [
          'setShowWhenLocked',
          'setShowWhenLocked',
        ]);
        expect(calls.first.arguments, {'enabled': true});
        expect(calls.last.arguments, {'enabled': false});
      },
    );

    test('a platform that refuses reports so rather than throwing', () async {
      platform((_) => false);
      expect(await service.enableShowWhenLocked(), isFalse);
    });

    test('no channel behind it is a no, not a crash', () async {
      // iOS, desktop, and any test that did not install a handler. A clock is
      // never worth taking down over a window attribute.
      expect(await service.enableShowWhenLocked(), isFalse);
      expect(await service.disableShowWhenLocked(), isFalse);
      expect(await service.isDeviceLocked(), isFalse);
      expect(await service.dismissKeyguard(), isFalse);
      expect(await service.isSupported(), isFalse);
    });

    test('a platform exception is swallowed the same way', () async {
      platform((_) => PlatformException(code: 'no'));
      expect(await service.enableShowWhenLocked(), isFalse);
    });

    test('a null answer counts as a no', () async {
      platform((_) => null);
      expect(await service.enableShowWhenLocked(), isFalse);
      expect(await service.isSupported(), isFalse);
    });
  });

  group('dismissing the keyguard', () {
    test('the platform answer is passed through, both ways', () async {
      platform((call) => call.method == 'dismissKeyguard');

      expect(await service.dismissKeyguard(), isTrue);

      platform((_) => false);
      // The user cancelling the prompt is an ordinary outcome, not an error.
      expect(await service.dismissKeyguard(), isFalse);
    });

    test('the lock state is asked before it is acted on', () async {
      platform((_) => true);
      expect(await service.isDeviceLocked(), isTrue);
      expect(calls.single.method, 'isDeviceLocked');
    });
  });

  test('support is a question for the platform, not an assumption', () async {
    platform((_) => true);
    expect(await service.isSupported(), isTrue);
    expect(calls.single.method, 'isShowWhenLockedSupported');
  });
}
