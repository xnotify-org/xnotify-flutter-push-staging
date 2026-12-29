import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:xnotify_push/xnotify_push.dart';

/// Runs the plugin with the native SDK on a phone or emulator. The property doesn't exist,
/// so nothing here depends on the server, and nothing reaches a real one's data.
///
///     flutter test integration_test
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the native SDK starts from Dart and answers', (tester) async {
    final unread = <int>[];
    final subscription = XNotifyPush.onUnreadCount.listen(unread.add);
    final early = XNotifyPush.getUnreadCount();

    await XNotifyPush.initialize(
      propertyId: 'flutter-integration-test',
      eventKey: 'flutter-integration-test',
      options: const XNotifyPushOptions(
        pushTapDestination: XNotifyPushTapDestination.app,
        allowedUrlSchemes: ['tel'],
      ),
    );
    expect(await early, 0);
    expect(await XNotifyPush.getTags(), isEmpty);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );
    expect(unread, [0]);
    await subscription.cancel();
  });

  testWidgets('a user can log in and out without a server', (tester) async {
    await XNotifyPush.identify(externalId: 'user-1');
    await XNotifyPush.addTags(['a']);
    await XNotifyPush.removeTags(['a']);
    await XNotifyPush.setProfile({'plan': 'gold'});
    await XNotifyPush.removeProfileKeys(['plan']);
    expect(await XNotifyPush.logout(), isFalse);
    expect(await XNotifyPush.getTags(), isEmpty);
  });

  testWidgets('the other methods work', (tester) async {
    await XNotifyPush.setInAppScreen('home');
    await XNotifyPush.track(
      'event',
      properties: {
        'none': null,
        'list': [
          1,
          {'a': 2.5},
        ],
      },
    );
    await XNotifyPush.setInAppUserProperties({'plan': 'gold', 'none': null});
    await XNotifyPush.setTrackingEnabled(false);
    await XNotifyPush.setTrackingEnabled(true);
    await XNotifyPush.deleteLocalData();
    try {
      await XNotifyPush.updateContact(email: 'a@example.com');
    } on PlatformException catch (error) {
      fail('$error');
    }
  });
}
