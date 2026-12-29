import 'messages.g.dart';

/// Options for `XNotifyPush.initialize`.
class XNotifyPushOptions {
  const XNotifyPushOptions({
    this.accentColor = '#017AFF',
    this.enableSocket = true,
    this.showTabs = true,
    this.showChannelSettings = false,
    this.showNotificationsInForeground = true,
    this.pushTapDestination = XNotifyPushTapDestination.inbox,
    this.deepLinkBaseUrl,
    this.allowedUrlSchemes = const [],
    this.ingestKey,
  });

  /// The colour of the inbox, such as `#017AFF`.
  final String accentColor;

  /// Live updates while the app is open. It doesn't deliver pushes in the background.
  final bool enableSocket;

  /// Off shows the inbox as one list.
  final bool showTabs;

  /// Shows the settings button in the inbox.
  final bool showChannelSettings;

  /// Off hides system notifications while the app is open. Messages still reach the
  /// inbox.
  final bool showNotificationsInForeground;

  /// Where a push without a usable deep link goes.
  final XNotifyPushTapDestination pushTapDestination;

  /// An `https` address that short links, such as `offers/12`, are joined to.
  final String? deepLinkBaseUrl;

  /// Extra link types the SDK may open, such as `tel`.
  final List<String> allowedUrlSchemes;

  /// The tenant's key for login requests. Required for tenants that enforce device
  /// security.
  final String? ingestKey;
}
