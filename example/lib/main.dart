import 'dart:async';

import 'package:flutter/material.dart';
import 'package:xnotify_push/xnotify_push.dart';

// flutter run --dart-define=XNOTIFY_PROPERTY_ID=... --dart-define=XNOTIFY_EVENT_KEY=...
const propertyId = String.fromEnvironment('XNOTIFY_PROPERTY_ID');
const eventKey = String.fromEnvironment('XNOTIFY_EVENT_KEY');
const ingestKey = String.fromEnvironment('XNOTIFY_INGEST_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (propertyId.isNotEmpty) {
    await XNotifyPush.initialize(
      propertyId: propertyId,
      eventKey: eventKey.isEmpty ? null : eventKey,
      options: const XNotifyPushOptions(
        pushTapDestination: XNotifyPushTapDestination.app,
        ingestKey: ingestKey == '' ? null : ingestKey,
      ),
    );
    await XNotifyPush.setInAppScreen('home');
  }
  runApp(const ExampleApp());
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) =>
      const MaterialApp(title: 'XNotify Push', home: HomePage());
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _log = <String>[
    propertyId.isEmpty
        ? 'No property ID. Run with --dart-define=XNOTIFY_PROPERTY_ID=...'
        : 'Ready',
  ];
  late final List<StreamSubscription<Object?>> _subscriptions;

  @override
  void initState() {
    super.initState();
    _subscriptions = [
      XNotifyPush.onUnreadCount.listen((count) => _add('Unread: $count')),
      XNotifyPush.onDeepLink.listen(
        (link) => _add('Link: ${link.url} (${link.type.name})'),
      ),
      XNotifyPush.onPushTap.listen((id) => _add('Push tap: $id')),
      XNotifyPush.onCustomData.listen(
        (data) => _add('Custom data (${data.source.name}): ${data.json}'),
      ),
      XNotifyPush.onInAppNavigate.listen((screen) => _add('Open: $screen')),
    ];
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }

  void _add(String line) {
    if (mounted) setState(() => _log.insert(0, line));
  }

  Future<void> _run(String label, Future<Object?> Function() action) async {
    try {
      final result = await action();
      _add(result == null ? '$label: done' : '$label: $result');
    } catch (error) {
      _add('$label failed: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final actions = <String, Future<Object?> Function()>{
      'Ask permission': XNotifyPush.requestPermission,
      'Log in': () => XNotifyPush.identify(externalId: 'flutter-example-user'),
      'Add an email': () =>
          XNotifyPush.updateContact(email: 'example@example.com'),
      'Log out': XNotifyPush.logout,
      'Open inbox': XNotifyPush.openInbox,
      'Unread count': XNotifyPush.getUnreadCount,
      'Add tag': () => XNotifyPush.addTags(['flutter']),
      'Remove tag': () => XNotifyPush.removeTags(['flutter']),
      'Get tags': XNotifyPush.getTags,
      'Set profile': () => XNotifyPush.setProfile({'plan': 'gold'}),
      'Remove profile field': () => XNotifyPush.removeProfileKeys(['plan']),
      'Track event': () =>
          XNotifyPush.track('flutter_test_event', properties: {'count': 1}),
      'In-app values': () =>
          XNotifyPush.setInAppUserProperties({'plan': 'gold'}),
      'Tracking off': () => XNotifyPush.setTrackingEnabled(false),
      'Tracking on': () => XNotifyPush.setTrackingEnabled(true),
      'Delete local data': () async {
        await XNotifyPush.deleteLocalData();
        return null;
      },
    };
    return Scaffold(
      appBar: AppBar(title: const Text('XNotify Push')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(_log.take(6).join('\n')),
          const SizedBox(height: 16),
          for (final MapEntry(key: label, value: action) in actions.entries)
            FilledButton(
              onPressed: propertyId.isEmpty
                  ? null
                  : () => unawaited(_run(label, action)),
              child: Text(label),
            ),
        ],
      ),
    );
  }
}
