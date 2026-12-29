import 'dart:convert';
import 'dart:io';

import 'plist.dart';
import 'setup_exception.dart';
import 'xcode_project.dart';

export 'setup_exception.dart';

/// Adds the notification extension to the app in [appFolder], and the calls that the
/// plugins need at launch to its AppDelegate. Run again, it only updates what has changed.
void setUpIos({
  required Directory appFolder,
  required String? appGroup,
  required bool eventsInBackground,
  required void Function(String) log,
}) {
  final ios = '${appFolder.path}/ios';
  final projectFile = File('$ios/Runner.xcodeproj/project.pbxproj');
  if (!projectFile.existsSync()) {
    throw const SetupException("Run this from the Flutter app's folder.");
  }
  final packages = _packages(appFolder);
  final (:url, :version) = _nativePackage(packages['xnotify_push']);
  final hasEvents = packages.containsKey('xnotify_events');
  if (eventsInBackground && !hasEvents) {
    throw const SetupException(
      '--events-background needs the xnotify_events plugin.',
    );
  }

  final project = XcodeProject(projectFile);
  if (project.hasExtension) {
    project.setPackage(url);
    log(
      project.save()
          ? 'The extension now uses $url.'
          : 'The extension is already set up.',
    );
  } else {
    // First everything that can fail, then the files.
    project.checkNoOtherExtension();
    final entitlements = project.ensureEntitlements();
    project.addExtension(url: url, version: version);
    final group = appGroup ?? 'group.${project.bundleId}.xnotify';

    final keychainGroup = _setAppEntitlements(
      [for (final path in entitlements) Plist(File('$ios/$path'))],
      group,
      r'$(AppIdentifierPrefix)' + project.bundleId,
    );
    Plist(File('$ios/${project.infoPlist}'))
      ..set('XNotifyAppGroupId', group)
      ..addTo('UIBackgroundModes', 'remote-notification');
    _writeExtension(Directory('$ios/$extensionName'), group, keychainGroup);
    project.save();
    log(
      'Added the extension $extensionName, with $url.\n'
      'App Group: $group\n'
      'Keychain group: $keychainGroup',
    );
  }

  final infoPlist = Plist(File('$ios/${project.infoPlist}'));
  if (eventsInBackground) {
    infoPlist
      ..addTo('UIBackgroundModes', 'fetch')
      ..addTo(
        'BGTaskSchedulerPermittedIdentifiers',
        'com.xnotify.eventtracker.flush',
      );
  }
  final tasks =
      infoPlist.read()['BGTaskSchedulerPermittedIdentifiers'] as List? ??
      const [];
  if (tasks.contains('xnotify.reminders.refresh')) {
    log(
      'ACTION: remove xnotify.reminders.refresh from BGTaskSchedulerPermittedIdentifiers in '
      '${project.infoPlist}. With it, the app crashes when Push starts.',
    );
  }

  _addLaunchCall(
    ios,
    'xnotify_push',
    'XNotifyPushPlugin.applicationWillFinishLaunching()',
    log,
  );
  if (hasEvents) {
    _addLaunchCall(
      ios,
      'xnotify_events',
      'XNotifyEventsPlugin.registerBackgroundTasks()',
      log,
    );
  }
}

/// The folder of each package that the app uses.
Map<String, Uri> _packages(Directory appFolder) {
  final file = File('${appFolder.path}/.dart_tool/package_config.json');
  if (!file.existsSync()) {
    throw const SetupException('Run "flutter pub get" first.');
  }
  final config = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  return {
    for (final package
        in (config['packages'] as List).cast<Map<String, dynamic>>())
      package['name'] as String: file.absolute.uri.resolve(
        '${package['rootUri']}/',
      ),
  };
}

/// The native package that the plugin itself uses, from its Package.swift.
({String url, String version}) _nativePackage(Uri? plugin) {
  final manifest = plugin == null
      ? null
      : File.fromUri(plugin.resolve('ios/xnotify_push/Package.swift'));
  final match = manifest != null && manifest.existsSync()
      ? RegExp(
          r'url:\s*"([^"]+/xnotify-ios-push-[a-z]+)",\s*exact:\s*"([\d.]+)"',
        ).firstMatch(manifest.readAsStringSync())
      : null;
  if (match == null) {
    throw const SetupException("The app doesn't use the xnotify_push plugin.");
  }
  return (url: match[1]!, version: match[2]!);
}

/// Returns the keychain group for the extension, which must be one of the app's.
String _setAppEntitlements(
  List<Plist> files,
  String appGroup,
  String keychainGroup,
) {
  const keychainKey = 'keychain-access-groups';
  var shared = keychainGroup;
  for (final entitlements in files) {
    entitlements.createIfMissing();
    final values = entitlements.read();
    if (values['aps-environment'] == null) {
      entitlements.set('aps-environment', 'development');
    }
    entitlements.addTo('com.apple.security.application-groups', appGroup);
    final keychainGroups = values[keychainKey] as List? ?? const [];
    if (keychainGroups.isEmpty) {
      entitlements.set(keychainKey, [keychainGroup]);
    } else {
      shared = keychainGroups.first as String;
    }
  }
  return shared;
}

void _writeExtension(Directory folder, String appGroup, String keychainGroup) {
  folder.createSync();
  File('${folder.path}/$extensionName.xcconfig').writeAsStringSync(
    '// The app\'s version numbers.\n#include? "../Flutter/Generated.xcconfig"\n',
  );
  File('${folder.path}/NotificationService.swift').writeAsStringSync(_service);
  Plist(File('${folder.path}/$extensionName.entitlements'))
    ..createIfMissing()
    ..set('com.apple.security.application-groups', [appGroup])
    ..set('keychain-access-groups', [keychainGroup]);
  final info = Plist(File('${folder.path}/Info.plist'))..createIfMissing();
  final values = <String, Object>{
    'CFBundleDevelopmentRegion': r'$(DEVELOPMENT_LANGUAGE)',
    'CFBundleDisplayName': extensionName,
    'CFBundleExecutable': r'$(EXECUTABLE_NAME)',
    'CFBundleIdentifier': r'$(PRODUCT_BUNDLE_IDENTIFIER)',
    'CFBundleInfoDictionaryVersion': '6.0',
    'CFBundleName': r'$(PRODUCT_NAME)',
    'CFBundlePackageType': 'XPC!',
    'CFBundleShortVersionString': r'$(FLUTTER_BUILD_NAME)',
    'CFBundleVersion': r'$(FLUTTER_BUILD_NUMBER)',
    'NSExtension': {
      'NSExtensionPointIdentifier': 'com.apple.usernotifications.service',
      'NSExtensionPrincipalClass':
          r'$(PRODUCT_MODULE_NAME).NotificationService',
    },
    'XNotifyAppGroupId': appGroup,
  };
  values.forEach(info.set);
}

const _service = '''
import NotificationSDK
import UserNotifications

/// Adds images and other media to notifications, and records delivery.
class NotificationService: UNNotificationServiceExtension {
  private var handler: ((UNNotificationContent) -> Void)?
  private var content: UNMutableNotificationContent?

  override func didReceive(
    _ request: UNNotificationRequest,
    withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
  ) {
    handler = contentHandler
    content = request.content.mutableCopy() as? UNMutableNotificationContent
    guard let content else { return contentHandler(request.content) }
    NotificationServiceExtensionHandler.shared.handle(
      request: request, bestAttemptContent: content, contentHandler: contentHandler)
  }

  override func serviceExtensionTimeWillExpire() {
    NotificationServiceExtensionHandler.shared.expire(
      bestAttemptContent: content, contentHandler: handler)
  }
}
''';

/// Adds [call] to a standard Swift AppDelegate, or says that the customer must.
void _addLaunchCall(
  String ios,
  String module,
  String call,
  void Function(String) log,
) {
  final file = File('$ios/Runner/AppDelegate.swift');
  var code = file.existsSync() ? file.readAsStringSync() : '';
  if (code.contains(call)) return;

  final launch = RegExp(
    r'didFinishLaunchingWithOptions \w+:[^{]*\{\n',
  ).allMatches(code).toList();
  final import = RegExp(
    r'^import \w+\n',
    multiLine: true,
  ).allMatches(code).lastOrNull;
  if (launch.length != 1 || import == null) {
    log(
      'ACTION: add "import $module" to your AppDelegate, and this line at the start of '
      'application(_:didFinishLaunchingWithOptions:):\n    $call',
    );
    return;
  }
  // From the bottom up, so that the first position stays right.
  code = code.replaceRange(launch.single.end, launch.single.end, '    $call\n');
  if (!code.contains('import $module\n')) {
    code = code.replaceRange(import.end, import.end, 'import $module\n');
  }
  file.writeAsStringSync(code);
  log('Added $call to AppDelegate.swift.');
}
