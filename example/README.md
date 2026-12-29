# xnotify_push example

Push without Events. It needs the keys of the environment it is built for:

    flutter run --release --dart-define=XNOTIFY_PROPERTY_ID=your-id --dart-define=XNOTIFY_EVENT_KEY=your-key

Each button calls one method. The streams and the results show at the top.

To receive real pushes on Android, add your `google-services.json` and the Google Services
Gradle plugin. On iOS, set your team and turn on Push Notifications.
