import 'dart:io';

import 'package:xnotify_push/src/setup_ios/setup_ios.dart';

const _usage = '''
Adds the iOS notification extension and the launch call of the XNotify plugins.

Run it on a Mac, in the Flutter app's folder:
  dart run xnotify_push:setup_ios [options]

  --app-group <id>      The App Group to use. Default: group.<bundle id>.xnotify
  --events-background   Lets iOS send waiting events in the background. Needs xnotify_events.
  --help                Shows this text.

Run it again after changing the environment, for example from staging to global.''';

void main(List<String> arguments) {
  try {
    final options = _parse(arguments);
    if (options == null) return stdout.writeln(_usage);
    if (!Platform.isMacOS) throw const SetupException('Run this on a Mac.');
    setUpIos(
      appFolder: Directory.current,
      appGroup: options.appGroup,
      eventsInBackground: options.eventsInBackground,
      log: stdout.writeln,
    );
  } on SetupException catch (error) {
    stderr.writeln('ERROR: ${error.message}');
    exitCode = 1;
  }
}

({String? appGroup, bool eventsInBackground})? _parse(List<String> arguments) {
  String? appGroup;
  var eventsInBackground = false;
  final rest = [...arguments];
  while (rest.isNotEmpty) {
    switch (rest.removeAt(0)) {
      case '--help' || '-h':
        return null;
      case '--events-background':
        eventsInBackground = true;
      case '--app-group'
          when rest.isNotEmpty && rest.first.startsWith('group.'):
        appGroup = rest.removeAt(0);
      case '--app-group':
        throw const SetupException(
          '--app-group needs an ID that starts with "group."',
        );
      case final other:
        throw SetupException('Unknown option $other\n\n$_usage');
    }
  }
  return (appGroup: appGroup, eventsInBackground: eventsInBackground);
}
