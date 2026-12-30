import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/design/haptics.dart';

/// Settings › General › Haptics silences every haptic (iOS `Haptics.play` checks `HapticsSettings.isEnabled`), and
/// the six events play UIKit's generators.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final calls = <Object?>[];
  setUp(() {
    calls.clear();
    Haptics.enabled = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') calls.add(call.arguments);
      return null;
    });
  });
  tearDown(() {
    Haptics.enabled = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('each event plays its generator', () {
    for (final event in HapticEvent.values) {
      Haptics.play(event);
    }
    expect(calls, [
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.mediumImpact',
      'HapticFeedbackType.successNotification',
      'HapticFeedbackType.warningNotification',
      'HapticFeedbackType.errorNotification',
    ]);
  });

  test('nothing plays with the setting off', () {
    Haptics.enabled = false;
    Haptics.play(HapticEvent.success);
    expect(calls, isEmpty);
  });

  test('the gate drops the direct HapticFeedback calls too, and only those', () async {
    final vibrate = const JSONMethodCodec().encodeMethodCall(const MethodCall('HapticFeedback.vibrate', 'HapticFeedbackType.lightImpact'));
    final clipboard = const JSONMethodCodec().encodeMethodCall(const MethodCall('Clipboard.setData', {'text': 'x'}));
    expect(Haptics.silences(SystemChannels.platform.name, vibrate), isFalse);
    Haptics.enabled = false;
    expect(Haptics.silences(SystemChannels.platform.name, vibrate), isTrue);
    expect(Haptics.silences(SystemChannels.platform.name, clipboard), isFalse);
    expect(Haptics.silences('flutter/textinput', vibrate), isFalse);

    // Answered as done, so `HapticFeedback.lightImpact()` does not throw.
    final sent = <String>[];
    final gate = HapticsGateMessenger(_Recorder(sent));
    final reply = await gate.send(SystemChannels.platform.name, vibrate);
    expect(const JSONMethodCodec().decodeEnvelope(reply!), isNull);
    expect(sent, isEmpty);
    await gate.send(SystemChannels.platform.name, clipboard);
    expect(sent, [SystemChannels.platform.name]);
  });

  test('a tracker sync feels like success unless one failed', () {
    expect(Haptics.eventForSyncFailures(0), HapticEvent.success);
    expect(Haptics.eventForSyncFailures(2), HapticEvent.failure);
  });
}

class _Recorder extends BinaryMessenger {
  _Recorder(this.sent);
  final List<String> sent;

  @override
  Future<void> handlePlatformMessage(String channel, ByteData? data, PlatformMessageResponseCallback? callback) async {}

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    sent.add(channel);
    return Future.value(const JSONMethodCodec().encodeSuccessEnvelope(null));
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {}
}
