import 'package:pigeon/pigeon.dart';

// The contract between Dart and the native SDKs. After editing, run:
//   dart run pigeon --input pigeon/messages.dart
// Nothing here may be specific to one platform: iOS and Android implement the same
// interface. The classes that start with XNotify are part of the public Dart API.

@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: 'xnotify_push',
    dartOut: 'lib/src/messages.g.dart',
    swiftOut: 'ios/xnotify_push/Sources/xnotify_push/Messages.g.swift',
    kotlinOut: 'android/src/main/kotlin/ai/xnotify/flutter/push/Messages.g.kt',
    kotlinOptions: KotlinOptions(package: 'ai.xnotify.flutter.push'),
  ),
)
/// Where a tapped push without a usable deep link goes.
enum XNotifyPushTapDestination {
  /// The SDK's inbox.
  inbox,

  /// The app, which gets the message ID from `XNotifyPush.onPushTap`.
  app,
}

/// The kind of a deep link.
enum XNotifyLinkType {
  https,
  http,

  /// A link scheme of the app itself, or one from `allowedUrlSchemes`.
  appLink,

  /// A short link, such as `offers/12`.
  slug,
}

/// What made a message hand over its custom data.
enum XNotifyCustomDataSource {
  /// The user tapped the push.
  pushTap,

  /// The message arrived while the app was open.
  receivedInApp,

  /// The app was opened after the message had arrived.
  onAppOpen,

  /// The user tapped the message in the inbox.
  inboxTap,
}

/// A deep link from a push, an inbox message, an in-app message or a reminder.
class XNotifyDeepLink {
  XNotifyDeepLink({
    required this.url,
    required this.type,
    required this.scheme,
    required this.host,
    required this.path,
    required this.query,
    required this.messageId,
  });

  /// The whole link, as it was sent.
  final String url;
  final XNotifyLinkType type;
  final String? scheme;
  final String? host;
  final String path;
  final Map<String, String> query;
  final String? messageId;
}

/// Custom data sent with a message.
class XNotifyCustomData {
  XNotifyCustomData({
    required this.json,
    required this.source,
    required this.messageId,
    required this.campaignId,
    required this.buttonId,
  });

  /// The JSON, as text.
  final String json;
  final XNotifyCustomDataSource source;
  final String messageId;
  final String? campaignId;

  /// The push button that was tapped, if any.
  final String? buttonId;
}

class OptionsMessage {
  OptionsMessage({
    required this.accentColor,
    required this.enableSocket,
    required this.showTabs,
    required this.showChannelSettings,
    required this.showNotificationsInForeground,
    required this.pushTapDestination,
    required this.deepLinkBaseUrl,
    required this.allowedUrlSchemes,
    required this.ingestKey,
  });

  final String accentColor;
  final bool enableSocket;
  final bool showTabs;
  final bool showChannelSettings;
  final bool showNotificationsInForeground;
  final XNotifyPushTapDestination pushTapDestination;
  final String? deepLinkBaseUrl;
  final List<String> allowedUrlSchemes;
  final String? ingestKey;
}

/// One for each stream in Dart.
enum PushStream { unreadCount, deepLink, pushTap, customData, inAppNavigate }

@HostApi()
abstract class PushHostApi {
  void initialize(String propertyId, String? eventKey, OptionsMessage options);

  /// Tells the native side whether anyone in Dart listens to [stream]. Until then, it
  /// holds what it has for that stream.
  void setListening(PushStream stream, bool listening);
  @async
  bool requestPermission();
  void identify(
    String? externalId,
    String? phone,
    String? email,
    String? identityToken,
  );
  @async
  bool updateContact(
    String? phone,
    String? email,
    String? externalId,
    String? identityToken,
  );
  @async
  bool logout();
  void openInbox();
  int getUnreadCount();
  void addTags(List<String> tags);
  void removeTags(List<String> tags);
  @async
  List<String> getTags();
  void setProfile(Map<String, String> fields);
  void removeProfileKeys(List<String> keys);
  void track(String name, Map<String, Object?> properties);
  void setInAppScreen(String? name);
  void setInAppUserProperties(Map<String, Object?> properties);
  void setTrackingEnabled(bool enabled);
  @async
  void deleteLocalData();
}

@FlutterApi()
abstract class PushFlutterApi {
  void onUnreadCount(int count);
  void onDeepLink(XNotifyDeepLink link);
  void onPushTap(String messageId);
  void onCustomData(XNotifyCustomData data);
  void onInAppNavigate(String screen);
}
