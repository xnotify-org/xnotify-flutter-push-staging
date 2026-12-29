import 'dart:async';

import 'package:flutter/foundation.dart';

import 'messages.g.dart';
import 'options.dart';

/// The XNotify Push SDK.
///
/// Call [initialize] once, before `runApp`.
abstract final class XNotifyPush {
  static final _api = PushHostApi();
  static final _streams = _Streams(_api);
  static final _waiting = <Future<void> Function()>[];
  static bool _started = false;

  /// Starts the SDK, with the property ID and event key from the XNotify portal.
  ///
  /// The [eventKey] turns on in-app messages and reminders. On iOS this asks the user
  /// for notification permission. On Android, call [requestPermission].
  static Future<void> initialize({
    required String propertyId,
    String? eventKey,
    XNotifyPushOptions options = const XNotifyPushOptions(),
  }) async {
    _requireText(propertyId, 'propertyId');
    if (eventKey != null) _requireText(eventKey, 'eventKey');
    await _api.initialize(
      propertyId,
      eventKey,
      OptionsMessage(
        accentColor: options.accentColor,
        enableSocket: options.enableSocket,
        showTabs: options.showTabs,
        showChannelSettings: options.showChannelSettings,
        showNotificationsInForeground: options.showNotificationsInForeground,
        pushTapDestination: options.pushTapDestination,
        deepLinkBaseUrl: options.deepLinkBaseUrl,
        allowedUrlSchemes: options.allowedUrlSchemes,
        ingestKey: options.ingestKey,
      ),
    );
    while (_waiting.isNotEmpty) {
      await _waiting.removeAt(0)();
    }
    _started = true;
  }

  /// The number of unread messages, now and after each change.
  static Stream<int> get onUnreadCount => _streams.unreadCount.stream;

  /// Links to open. The app decides what each one shows.
  ///
  /// Links that arrive before the app listens are held until it does. The same goes for
  /// [onPushTap], [onCustomData] and [onInAppNavigate].
  static Stream<XNotifyDeepLink> get onDeepLink => _streams.deepLink.stream;

  /// The message ID of each tapped push without a usable deep link, when
  /// [XNotifyPushOptions.pushTapDestination] is `app`.
  static Stream<String> get onPushTap => _streams.pushTap.stream;

  /// Custom data sent with messages.
  static Stream<XNotifyCustomData> get onCustomData =>
      _streams.customData.stream;

  /// The names of screens that in-app message buttons ask the app to open.
  static Stream<String> get onInAppNavigate => _streams.inAppNavigate.stream;

  /// Asks for notification permission and returns whether the user allows it. If the
  /// user has answered before, this returns that answer.
  static Future<bool> requestPermission() => _api.requestPermission();

  /// Logs the user in. Pass at least one of the three ids.
  ///
  /// Ids that don't match the current user log in a new one. To add a phone or email to
  /// the current user, call [updateContact]. The [identityToken] comes from your own
  /// server, for tenants that enforce identity.
  static Future<void> identify({
    String? externalId,
    String? phone,
    String? email,
    String? identityToken,
  }) async {
    _requireOne(externalId, phone, email);
    await _send(() => _api.identify(externalId, phone, email, identityToken));
  }

  /// Adds a phone, email or external ID to the logged-in user. Returns whether the
  /// server got it. For other details, use [setProfile].
  static Future<bool> updateContact({
    String? phone,
    String? email,
    String? externalId,
    String? identityToken,
  }) async {
    _requireOne(externalId, phone, email);
    return _ask(
      () => _api.updateContact(phone, email, externalId, identityToken),
    );
  }

  /// Stops this user's pushes on the server, then clears the user on the device.
  ///
  /// Returns false when the server couldn't be reached. The SDK then sends the request
  /// later.
  static Future<bool> logout() => _ask(_api.logout);

  /// Opens the inbox screen.
  static Future<void> openInbox() => _send(_api.openInbox);

  /// The number of unread messages.
  static Future<int> getUnreadCount() => _ask(_api.getUnreadCount);

  /// Adds tags to the user.
  ///
  /// Like [removeTags], [setProfile] and [removeProfileKeys], this finishes when the
  /// native SDK has the request, not when the server has accepted it, and does nothing
  /// until the user has logged in and the server has answered that login.
  static Future<void> addTags(List<String> tags) =>
      _send(() => _api.addTags(tags));

  /// Removes tags from the user. See [addTags].
  static Future<void> removeTags(List<String> tags) =>
      _send(() => _api.removeTags(tags));

  /// The user's tags, from the server. Empty before login.
  static Future<List<String>> getTags() => _ask(_api.getTags);

  /// Sets the user's profile fields. See [addTags].
  static Future<void> setProfile(Map<String, String> fields) =>
      _send(() => _api.setProfile(fields));

  /// Removes profile fields. See [addTags].
  static Future<void> removeProfileKeys(List<String> keys) =>
      _send(() => _api.removeProfileKeys(keys));

  /// Triggers in-app messages and reminders from an event of the app.
  ///
  /// It is for apps without `xnotify_events`, whose own `track` already does this.
  /// Property values can be null, bool, num, String, DateTime (sent as UTC ISO 8601
  /// text), or lists and string-keyed maps of those. Anything else throws an
  /// [ArgumentError].
  static Future<void> track(
    String name, {
    Map<String, Object?> properties = const {},
  }) async {
    final encoded = _encodeMap(properties);
    await _send(() => _api.track(name, encoded));
  }

  /// Names the current screen for in-app messages, exactly as in the In-App Designer.
  /// Call it on every screen. Null means that this screen shows none.
  static Future<void> setInAppScreen(String? name) =>
      _send(() => _api.setInAppScreen(name));

  /// Sets values that in-app messages can target. See [track] for the value types.
  static Future<void> setInAppUserProperties(
    Map<String, Object?> properties,
  ) async {
    final encoded = _encodeMap(properties);
    await _send(() => _api.setInAppUserProperties(encoded));
  }

  /// False stops in-app and reminder tracking and their downloads. Pushes still arrive.
  static Future<void> setTrackingEnabled(bool enabled) async {
    // Sent at once, so that nothing is downloaded at launch, and again once the SDK has
    // started, in case it was too early for the native side to keep.
    await _api.setTrackingEnabled(enabled);
    if (!_started) await _send(() => _api.setTrackingEnabled(enabled));
  }

  /// Deletes the SDK's data on this device only. Call [logout] first to stop pushes.
  static Future<void> deleteLocalData() => _ask(_api.deleteLocalData);

  /// Before [initialize], calls wait here. The caller doesn't, because it may be about to
  /// call [initialize] itself.
  static Future<void> _send(Future<void> Function() call) {
    if (_started) return call();
    _waiting.add(() async {
      try {
        await call();
      } catch (error, stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'xnotify_push',
          ),
        );
      }
    });
    return Future.value();
  }

  /// Like [_send], but the caller needs the answer and so waits for [initialize].
  static Future<T> _ask<T>(Future<T> Function() call) {
    if (_started) return call();
    final answer = Completer<T>();
    _waiting.add(() async {
      try {
        answer.complete(await call());
      } catch (error, stack) {
        answer.completeError(error, stack);
      }
    });
    return answer.future;
  }

  /// For tests: forgets that the SDK was started.
  @visibleForTesting
  static void resetForTest() {
    _started = false;
    _waiting.clear();
  }
}

/// Passes what the native side reports to the streams.
class _Streams implements PushFlutterApi {
  _Streams(this._api) {
    PushFlutterApi.setUp(this);
  }

  final PushHostApi _api;
  late final unreadCount = _controller<int>(PushStream.unreadCount);
  late final deepLink = _controller<XNotifyDeepLink>(PushStream.deepLink);
  late final pushTap = _controller<String>(PushStream.pushTap);
  late final customData = _controller<XNotifyCustomData>(PushStream.customData);
  late final inAppNavigate = _controller<String>(PushStream.inAppNavigate);

  StreamController<T> _controller<T>(PushStream stream) =>
      StreamController<T>.broadcast(
        onListen: () => _api.setListening(stream, true),
        onCancel: () => _api.setListening(stream, false),
      );

  @override
  void onUnreadCount(int count) => unreadCount.add(count);

  @override
  void onDeepLink(XNotifyDeepLink link) => deepLink.add(link);

  @override
  void onPushTap(String messageId) => pushTap.add(messageId);

  @override
  void onCustomData(XNotifyCustomData data) => customData.add(data);

  @override
  void onInAppNavigate(String screen) => inAppNavigate.add(screen);
}

void _requireText(String value, String name) {
  if (value.trim().isEmpty) {
    throw ArgumentError.value(value, name, 'must not be empty');
  }
}

void _requireOne(String? externalId, String? phone, String? email) {
  if (externalId == null && phone == null && email == null) {
    throw ArgumentError('needs an externalId, phone or email');
  }
}

Map<String, Object?> _encodeMap(Map<String, Object?> map) => {
  for (final MapEntry(:key, :value) in map.entries) key: _encode(value, key),
};

Object? _encode(Object? value, String path) => switch (value) {
  double() when !value.isFinite => throw ArgumentError.value(
    value,
    path,
    'must be a finite number',
  ),
  null || bool() || num() || String() => value,
  DateTime() => value.toUtc().toIso8601String(),
  List() => [for (final (i, item) in value.indexed) _encode(item, '$path[$i]')],
  Map() => _encodeMap(
    value.map((key, item) => MapEntry(_key(key, path), item)),
  ),
  _ => throw ArgumentError.value(value, path, 'unsupported property type'),
};

String _key(Object? key, String path) => key is String
    ? key
    : throw ArgumentError.value(key, path, 'map keys must be strings');
