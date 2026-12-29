import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xnotify_push/src/setup_ios/plist.dart';
import 'package:xnotify_push/src/setup_ios/setup_ios.dart';

/// Whether `plutil` is here. It comes with macOS.
final _hasPlutil = () {
  try {
    return Process.runSync('plutil', ['-help']).exitCode >= 0;
  } on ProcessException {
    return false;
  }
}();

/// Runs the command on a copy of the example app without its launch call, as
/// `flutter create` makes it. Building the result needs Xcode, so that is a phone test.
void main() {
  late Directory app;
  late List<String> log;

  File file(String path) => File('${app.path}/$path');
  String read(String path) => file(path).readAsStringSync();
  void change(String path, Pattern from, String to) {
    final before = read(path);
    final after = before.replaceFirst(from, to);
    expect(after, isNot(before), reason: path);
    file(path).writeAsStringSync(after);
  }

  const delegate = 'ios/Runner/AppDelegate.swift';
  const project = 'ios/Runner.xcodeproj/project.pbxproj';

  void use(String environment, {bool events = false}) {
    file('push/ios/xnotify_push/Package.swift')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        File('ios/xnotify_push/Package.swift').readAsStringSync().replaceAll(
          RegExp('ios-push-[a-z]+'),
          'ios-push-$environment',
        ),
      );
    file('.dart_tool/package_config.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'packages': [
            {'name': 'xnotify_push', 'rootUri': '../push'},
            if (events) {'name': 'xnotify_events', 'rootUri': '../events'},
          ],
        }),
      );
  }

  void run({String? appGroup, bool eventsInBackground = false}) {
    log = [];
    setUpIos(
      appFolder: app,
      appGroup: appGroup,
      eventsInBackground: eventsInBackground,
      log: log.add,
    );
  }

  Matcher stops(String message) => throwsA(
    isA<SetupException>().having(
      (e) => e.message,
      'message',
      contains(message),
    ),
  );

  Map<String, dynamic> objects() =>
      Plist(file(project)).read()['objects'] as Map<String, dynamic>;

  List<Map<String, dynamic>> targets() {
    final all = objects();
    final root = Plist(file(project)).read()['rootObject'];
    return [
      for (final id in (all[root] as Map)['targets'] as List)
        all[id] as Map<String, dynamic>,
    ];
  }

  setUp(() {
    app = Directory.systemTemp.createTempSync('setup_ios');
    for (final path in [
      delegate,
      project,
      'ios/Runner/Info.plist',
      'ios/RunnerTests/RunnerTests.swift',
    ]) {
      file(path).createSync(recursive: true);
      File('example/$path').copySync('${app.path}/$path');
    }
    change(delegate, 'import xnotify_push\n', '');
    change(
      delegate,
      '    XNotifyPushPlugin.applicationWillFinishLaunching()\n',
      '',
    );
    use('staging');
  });

  tearDown(() => app.deleteSync(recursive: true));

  group('setup_ios', skip: _hasPlutil ? null : 'needs a Mac', () {
    test('adds the extension and the launch call', () {
      run();

      final all = objects();
      final names = [for (final target in targets()) target['name']];
      expect(names.first, 'Runner');
      expect(names.last, 'XNotifyService');

      // Every id that the project refers to exists.
      final id = RegExp(r'^[0-9A-F]{24}$');
      void check(Object? value) => switch (value) {
        Map() => value.values.forEach(check),
        List() => value.forEach(check),
        String() when id.hasMatch(value) => expect(all, contains(value)),
        _ => null,
      };
      check(all);

      final phases = [
        for (final phase in targets().first['buildPhases'] as List)
          all[phase] as Map,
      ];
      final embed = phases.indexWhere(
        (phase) => phase['name'] == 'Embed XNotify Extension',
      );
      final thin = phases.indexWhere(
        (phase) => '${phase['shellScript']}'.contains('embed_and_thin'),
      );
      expect(embed, inInclusiveRange(0, thin - 1));

      final package =
          all.values.firstWhere(
                (o) => (o as Map)['isa'] == 'XCRemoteSwiftPackageReference',
              )
              as Map;
      expect(package['repositoryURL'], endsWith('xnotify-ios-push-staging'));
      expect((package['requirement'] as Map)['minimumVersion'], '4.0.0');

      const group = 'group.ai.xnotify.xnotifyPushExample.xnotify';
      const keychain = r'$(AppIdentifierPrefix)ai.xnotify.xnotifyPushExample';
      final info = Plist(file('ios/Runner/Info.plist')).read();
      expect(info['XNotifyAppGroupId'], group);
      expect(info['UIBackgroundModes'], ['remote-notification']);
      for (final path in [
        'ios/Runner/Runner.entitlements',
        'ios/XNotifyService/XNotifyService.entitlements',
      ]) {
        final values = Plist(file(path)).read();
        expect(values['com.apple.security.application-groups'], [group]);
        expect(values['keychain-access-groups'], [keychain]);
      }
      expect(
        Plist(file('ios/XNotifyService/Info.plist')).read()['NSExtension'],
        containsPair(
          'NSExtensionPointIdentifier',
          'com.apple.usernotifications.service',
        ),
      );

      expect(read(delegate), File('example/$delegate').readAsStringSync());
    });

    test('run again, it changes nothing', () {
      run();
      final files = {
        for (final f in app.listSync(recursive: true).whereType<File>())
          f.path: f.readAsStringSync(),
      };
      run();
      expect(log, ['The extension is already set up.']);
      expect({
        for (final f in app.listSync(recursive: true).whereType<File>())
          f.path: f.readAsStringSync(),
      }, files);
    });

    test('after a change of environment, the extension follows', () {
      run();
      use('global');
      run();
      expect(log, [endsWith('xnotify-ios-push-global.')]);
      expect(read(project), isNot(contains('push-staging')));
    });

    test('with Events, it also adds the Events line', () {
      use('staging', events: true);
      run(eventsInBackground: true);
      expect(
        read(delegate),
        contains('XNotifyEventsPlugin.registerBackgroundTasks()\n'),
      );
      expect(read(delegate), contains('import xnotify_events\n'));
      final info = Plist(file('ios/Runner/Info.plist')).read();
      expect(info['UIBackgroundModes'], contains('fetch'));
      expect(info['BGTaskSchedulerPermittedIdentifiers'], [
        'com.xnotify.eventtracker.flush',
      ]);
    });

    test("keeps the app's own entitlements and App Group", () {
      final own = Plist(file('ios/Runner/Runner.entitlements'))
        ..createIfMissing()
        ..set('keychain-access-groups', ['TEAM.shared'])
        ..set('com.apple.security.application-groups', ['group.own'])
        ..set('com.apple.developer.associated-domains', ['applinks:a.b']);
      run(appGroup: 'group.mine');
      final values = own.read();
      expect(values['com.apple.developer.associated-domains'], [
        'applinks:a.b',
      ]);
      expect(values['com.apple.security.application-groups'], [
        'group.own',
        'group.mine',
      ]);
      final extension = Plist(
        file('ios/XNotifyService/XNotifyService.entitlements'),
      ).read();
      expect(extension['keychain-access-groups'], ['TEAM.shared']);
    });

    test('says what to do for an AppDelegate it cannot read', () {
      file(delegate).writeAsStringSync('class AppDelegate {}\n');
      run();
      expect(log.last, contains('ACTION'));
      expect(log.last, contains('applicationWillFinishLaunching()'));
      expect(read(delegate), 'class AppDelegate {}\n');
    });

    test('warns about the task that crashes the app', () {
      Plist(file('ios/Runner/Info.plist')).set(
        'BGTaskSchedulerPermittedIdentifiers',
        ['xnotify.reminders.refresh'],
      );
      run();
      expect(log.join(), contains('ACTION: remove xnotify.reminders.refresh'));
    });

    test('stops before changing anything', () {
      final before = read(project);
      file('ios/RunnerTests/Info.plist').writeAsStringSync(
        '<string>com.apple.usernotifications.service</string>',
      );
      change(
        project,
        'PRODUCT_BUNDLE_IDENTIFIER = ai.xnotify.xnotifyPushExample.RunnerTests;',
        'INFOPLIST_FILE = RunnerTests/Info.plist;',
      );
      final changed = read(project);
      expect(run, stops('already has a notification service extension'));
      expect(read(project), changed);
      expect(file('ios/Runner/Runner.entitlements').existsSync(), isFalse);

      file(project).writeAsStringSync(
        before.replaceAll(
          'com.apple.product-type.bundle.unit-test',
          'com.apple.product-type.application',
        ),
      );
      expect(run, stops('found 2'));

      expect(() => run(eventsInBackground: true), stops('needs the xnotify'));
      file('.dart_tool/package_config.json').deleteSync();
      expect(run, stops('flutter pub get'));
    });
  });
}
