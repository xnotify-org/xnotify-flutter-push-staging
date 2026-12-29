import 'package:flutter_test/flutter_test.dart';
import 'package:xnotify_push/src/messages.g.dart';
import 'package:xnotify_push/src/xnotify_push.dart' as src;
import 'package:xnotify_push/xnotify_push.dart';

/// Answers the platform channels the way the native side does, so these tests
/// also cover the message encoding.
class FakeNative {
  FakeNative() {
    for (final method in [
      'initialize', 'setListening', 'requestPermission', 'identify',
      'updateContact', 'logout', 'openInbox', 'getUnreadCount', 'addTags',
      'removeTags', 'getTags', 'setProfile', 'removeProfileKeys', 'track',
      'setInAppScreen', 'setInAppUserProperties', 'setTrackingEnabled',
      'deleteLocalData', //
    ]) {
      _messenger.setMockMessageHandler('$_prefix.PushHostApi.$method', (
        data,
      ) async {
        final args = codec.decodeMessage(data) as List<Object?>?;
        calls.add((method, args));
        return codec.encodeMessage(
          failing == method ? ['code', 'broken', null] : [results[method]],
        );
      });
    }
  }

  static const _prefix = 'dev.flutter.pigeon.xnotify_push';
  static const codec = PushHostApi.pigeonChannelCodec;
  final _messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <(String, List<Object?>?)>[];
  final results = <String, Object?>{
    'requestPermission': true,
    'updateContact': true,
    'logout': true,
    'getUnreadCount': 3,
    'getTags': ['vip'],
  };
  String? failing;

  List<String> get log => [
    for (final (method, args) in calls)
      method == 'initialize' ? method : '$method(${args?.join(', ') ?? ''})',
  ];

  Future<void> report(String method, Object? value) =>
      _messenger.handlePlatformMessage(
        '$_prefix.PushFlutterApi.$method',
        codec.encodeMessage([value]),
        (_) {},
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeNative native;

  setUp(() {
    native = FakeNative();
    src.XNotifyPush.resetForTest();
  });

  Future<void> start() async {
    await XNotifyPush.initialize(propertyId: 'p');
    native.calls.clear();
  }

  test('initialize sends the default options', () async {
    await XNotifyPush.initialize(propertyId: 'p');
    final args = native.calls.single.$2!;
    expect(args.take(2), ['p', null]);
    final options = args[2]! as OptionsMessage;
    expect(options.accentColor, '#017AFF');
    expect(options.enableSocket, isTrue);
    expect(options.showTabs, isTrue);
    expect(options.showChannelSettings, isFalse);
    expect(options.showNotificationsInForeground, isTrue);
    expect(options.pushTapDestination, XNotifyPushTapDestination.inbox);
    expect(options.deepLinkBaseUrl, isNull);
    expect(options.allowedUrlSchemes, isEmpty);
    expect(options.ingestKey, isNull);
  });

  test('initialize sends every option', () async {
    await XNotifyPush.initialize(
      propertyId: 'p',
      eventKey: 'e',
      options: const XNotifyPushOptions(
        accentColor: '#000000',
        enableSocket: false,
        showTabs: false,
        showChannelSettings: true,
        showNotificationsInForeground: false,
        pushTapDestination: XNotifyPushTapDestination.app,
        deepLinkBaseUrl: 'https://a.b',
        allowedUrlSchemes: ['tel'],
        ingestKey: 'i',
      ),
    );
    final args = native.calls.single.$2!;
    expect(args[1], 'e');
    final options = args[2]! as OptionsMessage;
    expect(options.accentColor, '#000000');
    expect(options.enableSocket, isFalse);
    expect(options.showTabs, isFalse);
    expect(options.showChannelSettings, isTrue);
    expect(options.showNotificationsInForeground, isFalse);
    expect(options.pushTapDestination, XNotifyPushTapDestination.app);
    expect(options.deepLinkBaseUrl, 'https://a.b');
    expect(options.allowedUrlSchemes, ['tel']);
    expect(options.ingestKey, 'i');
  });

  test('empty keys and missing ids are refused', () async {
    await expectLater(
      XNotifyPush.initialize(propertyId: ' '),
      throwsArgumentError,
    );
    await expectLater(
      XNotifyPush.initialize(propertyId: 'p', eventKey: ''),
      throwsArgumentError,
    );
    await expectLater(XNotifyPush.identify(), throwsArgumentError);
    await expectLater(XNotifyPush.updateContact(), throwsArgumentError);
    expect(native.calls, isEmpty);
  });

  test('calls before initialize wait, in order, without blocking', () async {
    await XNotifyPush.identify(externalId: 'u1');
    await XNotifyPush.setInAppScreen('home');
    final unread = XNotifyPush.getUnreadCount();
    expect(native.calls, isEmpty);

    await XNotifyPush.initialize(propertyId: 'p');
    expect(await unread, 3);
    expect(native.log, [
      'initialize',
      'identify(u1, null, null, null)',
      'setInAppScreen(home)',
      'getUnreadCount()',
    ]);
  });

  test('a refusal before initialize is sent before and after it', () async {
    await XNotifyPush.setTrackingEnabled(false);
    await XNotifyPush.initialize(propertyId: 'p');
    expect(native.log, [
      'setTrackingEnabled(false)',
      'initialize',
      'setTrackingEnabled(false)',
    ]);
  });

  test('a native error reaches the caller', () async {
    await start();
    native.failing = 'getTags';
    await expectLater(XNotifyPush.getTags(), throwsA(anything));
  });

  test('every method reaches its native method', () async {
    await start();
    native.results['logout'] = false;
    expect(await XNotifyPush.requestPermission(), isTrue);
    await XNotifyPush.identify(phone: '92300', identityToken: 't');
    expect(
      await XNotifyPush.updateContact(
        phone: 'p',
        email: 'e',
        externalId: 'x',
        identityToken: 't',
      ),
      isTrue,
    );
    expect(await XNotifyPush.logout(), isFalse);
    await XNotifyPush.openInbox();
    expect(await XNotifyPush.getUnreadCount(), 3);
    await XNotifyPush.addTags(['a']);
    await XNotifyPush.removeTags(['b']);
    expect(await XNotifyPush.getTags(), ['vip']);
    await XNotifyPush.setProfile({'plan': 'gold'});
    await XNotifyPush.removeProfileKeys(['plan']);
    await XNotifyPush.track('buy', properties: {'at': DateTime.utc(2026)});
    await XNotifyPush.setInAppScreen(null);
    await XNotifyPush.setInAppUserProperties({'n': 1});
    await XNotifyPush.setTrackingEnabled(true);
    await XNotifyPush.deleteLocalData();
    expect(native.log, [
      'requestPermission()',
      'identify(null, 92300, null, t)',
      'updateContact(p, e, x, t)',
      'logout()',
      'openInbox()',
      'getUnreadCount()',
      'addTags([a])',
      'removeTags([b])',
      'getTags()',
      'setProfile({plan: gold})',
      'removeProfileKeys([plan])',
      'track(buy, {at: 2026-01-01T00:00:00.000Z})',
      'setInAppScreen(null)',
      'setInAppUserProperties({n: 1})',
      'setTrackingEnabled(true)',
      'deleteLocalData()',
    ]);
  });

  test('each stream tells the native side when the app listens', () async {
    final link = XNotifyDeepLink(
      url: 'https://a.b/c?d=1',
      type: XNotifyLinkType.https,
      scheme: 'https',
      host: 'a.b',
      path: '/c',
      query: {'d': '1'},
      messageId: 'm',
    );
    final data = XNotifyCustomData(
      json: '{"a":1}',
      source: XNotifyCustomDataSource.inboxTap,
      messageId: 'm',
      campaignId: null,
      buttonId: 'b',
    );
    final cases = <(Stream<Object?>, PushStream, String, Object)>[
      (XNotifyPush.onUnreadCount, PushStream.unreadCount, 'onUnreadCount', 7),
      (XNotifyPush.onDeepLink, PushStream.deepLink, 'onDeepLink', link),
      (XNotifyPush.onPushTap, PushStream.pushTap, 'onPushTap', 'm1'),
      (XNotifyPush.onCustomData, PushStream.customData, 'onCustomData', data),
      (
        XNotifyPush.onInAppNavigate,
        PushStream.inAppNavigate,
        'onInAppNavigate',
        'offers',
      ),
    ];
    for (final (stream, id, method, value) in cases) {
      native.calls.clear();
      final got = <Object?>[];
      final first = stream.listen(got.add);
      final second = stream.listen((_) {});
      await pumpEventQueue();
      expect(native.log, ['setListening($id, true)']);

      await native.report(method, value);
      await pumpEventQueue();
      expect(got, [value]);

      native.calls.clear();
      await first.cancel();
      await pumpEventQueue();
      expect(native.calls, isEmpty);
      await second.cancel();
      await pumpEventQueue();
      expect(native.log, ['setListening($id, false)']);
    }
  });
}
