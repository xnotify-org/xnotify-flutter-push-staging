# xnotify_push

Push notifications, inbox, in-app messages and reminders for Flutter apps on iOS and Android.

## Requirements

- Flutter 3.41 or later.
- iOS 13 or later and Xcode 26.1.1 or later. With Xcode 27.3, the app itself needs iOS 15 or later. CocoaPods isn't supported.
- Android 6 (API 23) or later, or your Flutter version's own minimum if that is higher, and a Firebase project.

## Install

Add this to the app's `pubspec.yaml`, with the newest version from `CHANGELOG.md` as `ref`, and run `flutter pub get`:

```yaml
dependencies:
  xnotify_push:
    git:
      url: https://github.com/xnotify-org/xnotify-flutter-push-staging
      ref: 1.0.1

flutter:
  config:
    enable-swift-package-manager: true
```

The last three lines are for iOS. Flutter 3.41 has Swift packages off, and without them the iOS build stops with "Module 'xnotify_push' not found" or a message that names the plugin.

The plugin isn't on pub.dev, so always install it from this address. In an app with both XNotify plugins, take both from the same environment. Otherwise `initialize` fails with an error that names the two.

To run the plugin's `example` app, clone the repository into a folder with the plugin's name. With any other name, the iOS build stops with "unable to override package".

```sh
git clone https://github.com/xnotify-org/xnotify-flutter-push-staging xnotify_push
```

Android finds the native SDK by itself. Only if `android/settings.gradle.kts` uses `PREFER_SETTINGS`, add `maven("https://maven.xnotify.ai")` to the repositories there.

## Set up iOS

On a Mac, in the app's folder:

```sh
flutter pub get
dart run xnotify_push:setup_ios
```

This adds:

- a notification extension, `XNotifyService`, which shows images in notifications and records delivery;
- the push, App Group and keychain settings that the app and the extension share;
- one line in `AppDelegate.swift`, which catches a tap that opens the closed app.

It leaves the rest of the project as it is, and keeps a copy of the project file as `project.pbxproj.xnotify-backup`. Lines that start with `ACTION` are left for you to do. For your own App Group, add `--app-group group.your.id`.

Then open `ios/Runner.xcworkspace` in Xcode, and choose your team under Signing & Capabilities for both Runner and XNotifyService.

### By hand

If the app already has a notification extension, iOS can't run a second one, so the command stops. Then:

1. In the extension, add the package `https://github.com/xnotify-org/xnotify-ios-push-staging`, product `NotificationSDK`. Take the address from this plugin's `ios/xnotify_push/Package.swift`, so that both are for the same environment.
2. Call `NotificationServiceExtensionHandler.shared.handle(request:bestAttemptContent:contentHandler:)` for XNotify's notifications.
3. Give Runner and the extension the same App Group, and put its ID in both Info.plist files as `XNotifyAppGroupId`. Share a keychain group too.
4. On Runner, add the capabilities Push Notifications and Background Modes > Remote notifications.
5. In `AppDelegate.swift`, add `import xnotify_push`, and at the start of `application(_:didFinishLaunchingWithOptions:)`:

   ```swift
   XNotifyPushPlugin.applicationWillFinishLaunching()
   ```
6. In Runner's build phases, "Embed Foundation Extensions" must be above "Thin Binary".

Another plugin that handles notifications on iOS, such as `firebase_messaging` or `flutter_local_notifications`, can replace our SDK there. Taps on our pushes then stop working.

Don't list `xnotify.reminders.refresh` under `BGTaskSchedulerPermittedIdentifiers`. The app would crash when Push starts.

## Set up Android

1. Put the Firebase project's `google-services.json` in `android/app/`, and add the `com.google.gms.google-services` Gradle plugin. XNotify must have the same Firebase project.
2. In `android/app/build.gradle.kts`, turn on desugaring. The build stops without it.

   ```kotlin
   android {
       compileOptions { isCoreLibraryDesugaringEnabled = true }
   }
   dependencies {
       coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
   }
   ```

### If the app has its own Firebase messaging service

Android gives messages to only one service. This includes apps with the `firebase_messaging` plugin. Remove ours in `AndroidManifest.xml` (with `xmlns:tools="http://schemas.android.com/tools"` on the first tag):

```xml
<service android:name="com.xpush.sdk.MyFirebaseMessagingService" tools:node="remove" />
```

And pass messages on from yours:

```kotlin
override fun onMessageReceived(message: RemoteMessage) {
    if (XNotifyPushMessaging.handleMessage(this, message)) return
    // your own messages
}

override fun onNewToken(token: String) {
    XNotifyPushMessaging.handleNewToken(this, token)
}
```

## Start

```dart
import 'package:xnotify_push/xnotify_push.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await XNotifyPush.initialize(
    propertyId: 'YOUR_PROPERTY_ID',
    eventKey: 'YOUR_EVENT_KEY', // turns on in-app messages and reminders
  );
  runApp(const MyApp());
}
```

`XNotifyPushOptions` has the rest, such as the inbox colour and where a tap goes. On iOS, `initialize` asks for notification permission. On Android 13 and later, call `XNotifyPush.requestPermission()` when you want to ask.

## Users

```dart
await XNotifyPush.identify(externalId: 'user-42', phone: '+923001234567');
await XNotifyPush.logout(); // also stops this user's pushes on this device
```

With `xnotify_events` in the app, this sets the user there too.

`addTags`, `removeTags`, `setProfile` and `removeProfileKeys` finish when the SDK has the request, not when the server has accepted it. They do nothing until the user has logged in and the server has answered.

## Inbox and links

```dart
XNotifyPush.openInbox();
XNotifyPush.onUnreadCount.listen((count) => showOnBell(count));
XNotifyPush.onDeepLink.listen((link) => openLink(link.url));
```

A push with a link gives it to `onDeepLink`. Any other push opens the inbox, or goes to `onPushTap` with `pushTapDestination: XNotifyPushTapDestination.app`. The app decides what each link shows. `onCustomData` gives the data sent with messages. What arrives before the app listens is held until it does.

## In-app messages

Name each screen as in the In-App Designer, when it opens or is returned to:

```dart
XNotifyPush.setInAppScreen('Home');
XNotifyPush.setInAppScreen(null); // a screen without messages
XNotifyPush.onInAppNavigate.listen((screen) => openScreen(screen));
```

In an app without `xnotify_events`, `XNotifyPush.track` triggers messages and reminders. With it, use `XNotifyEvents.track`.

## Privacy

```dart
await XNotifyPush.setTrackingEnabled(false); // in-app and reminder tracking; pushes still arrive
await XNotifyPush.logout();                  // first, to stop pushes
await XNotifyPush.deleteLocalData();
```

## Native SDKs in this version

iOS 4.3.11 and Android 4.3.10.
