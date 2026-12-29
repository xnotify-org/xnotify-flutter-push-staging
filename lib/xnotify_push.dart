/// Push notifications, inbox and in-app messages for Flutter apps, built on the native
/// XNotify Push SDK.
library;

export 'src/messages.g.dart'
    show
        XNotifyCustomData,
        XNotifyCustomDataSource,
        XNotifyDeepLink,
        XNotifyLinkType,
        XNotifyPushTapDestination;
export 'src/options.dart';
export 'src/xnotify_push.dart' show XNotifyPush;
