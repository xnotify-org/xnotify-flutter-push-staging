import 'dart:io';

import 'plist.dart';
import 'setup_exception.dart';

const extensionName = 'XNotifyService';

/// The app's Xcode project.
///
/// It is read as data, but changed as text, so that everything the customer has in it stays
/// as it is. Nothing is written before [save].
class XcodeProject {
  XcodeProject(this.file)
    : _original = file.readAsStringSync(),
      _text = file.readAsStringSync(),
      _root = Plist(file).read();

  final File file;
  final String _original;
  final Map<String, dynamic> _root;
  String _text;

  late final _objects = _root['objects'] as Map<String, dynamic>;
  late final _rootId = _root['rootObject'] as String;
  late final _project = _object(_rootId);

  Map<String, dynamic> _object(String id) =>
      _objects[id] as Map<String, dynamic>;

  List<String> _ids(Map<String, dynamic> object, String key) =>
      (object[key] as List? ?? const []).cast<String>();

  List<String> _configurations(Map<String, dynamic> object) => _ids(
    _object(object['buildConfigurationList'] as String),
    'buildConfigurations',
  );

  Map<String, dynamic> _settings(String configuration) =>
      _object(configuration)['buildSettings'] as Map<String, dynamic>;

  /// Fixed ids, so that running the command again finds its own work.
  static String _id(int n) =>
      '584E5053454E5345${n.toRadixString(16).padLeft(8, '0').toUpperCase()}';

  static final _target = _id(1);
  static final _sourceInBuild = _id(2);
  static final _source = _id(3);
  static final _packageInBuild = _id(4);
  static final _packageProduct = _id(5);
  static final _productInBuild = _id(6);
  static final _product = _id(7);
  static final _infoPlist = _id(8);
  static final _entitlements = _id(9);
  static final _xcconfig = _id(10);
  static final _group = _id(11);
  static final _frameworksPhase = _id(12);
  static final _sourcesPhase = _id(13);
  static final _embedPhase = _id(14);
  static final _configurationList = _id(15);
  static final _proxy = _id(16);
  static final _dependency = _id(17);
  static final _package = _id(18);
  static const _firstConfiguration = 32;

  bool get hasExtension => _objects.containsKey(_target);

  late final String _app = () {
    final apps = _ids(_project, 'targets').where(
      (id) =>
          _object(id)['productType'] == 'com.apple.product-type.application',
    );
    if (apps.length != 1) {
      throw SetupException(
        'Expected one app target, found ${apps.length}. Set the extension up by hand, as in '
        'the README.',
      );
    }
    return apps.single;
  }();

  late final List<String> _appConfigurations = _configurations(_object(_app));

  /// A build setting of the app, or else of the whole project.
  String? _setting(String configuration, String key) {
    final name = _object(configuration)['name'];
    final own = _settings(configuration)[key];
    final shared = _configurations(_project)
        .where((id) => _object(id)['name'] == name)
        .map((id) => _settings(id)[key])
        .firstOrNull;
    return (own ?? shared) as String?;
  }

  /// The release build's settings name the groups that the app and extension share.
  late final String _release = _appConfigurations.firstWhere(
    (id) => _object(id)['name'] == 'Release',
    orElse: () => _appConfigurations.first,
  );

  String get bundleId =>
      _setting(_release, 'PRODUCT_BUNDLE_IDENTIFIER') ??
      (throw const SetupException('The app has no bundle ID.'));

  String get infoPlist =>
      _setting(_release, 'INFOPLIST_FILE') ?? 'Runner/Info.plist';

  /// iOS runs one notification extension per app.
  void checkNoOtherExtension() {
    for (final target in _ids(_project, 'targets').map(_object)) {
      if (target['name'] == extensionName) {
        throw const SetupException(
          'A target named $extensionName already exists.',
        );
      }
      for (final configuration in _configurations(target)) {
        final path = _settings(configuration)['INFOPLIST_FILE'];
        if (path is! String) continue;
        final plist = File('${file.parent.parent.path}/$path');
        if (plist.existsSync() &&
            plist.readAsStringSync().contains(
              'com.apple.usernotifications.service',
            )) {
          throw SetupException(
            'The app already has a notification service extension (${target['name']}), and '
            'iOS runs only one. Add the SDK call to it, as in the README.',
          );
        }
      }
    }
  }

  /// Points the extension at the native package at [url].
  void setPackage(String url) => _text = _text.replaceAll(
    RegExp(r'https://github\.com/xnotify-org/xnotify-ios-push-[a-z]+'),
    url,
  );

  /// Gives each app configuration an entitlements file. Returns the files' paths.
  Set<String> ensureEntitlements() {
    final paths = <String>{};
    for (final id in _appConfigurations) {
      var path = _settings(id)['CODE_SIGN_ENTITLEMENTS'] as String?;
      if (path == null) {
        path = 'Runner/Runner.entitlements';
        _edit(
          id,
          (block) => block.replaceFirst(
            'buildSettings = {\n',
            'buildSettings = {\n\t\t\t\tCODE_SIGN_ENTITLEMENTS = $path;\n',
          ),
        );
      }
      paths.add(path);
    }
    return paths;
  }

  /// Adds the extension target and links the native package at [url] to it.
  ///
  /// The package gets a range from [version]'s major version, because the plugin's own exact
  /// version decides for both.
  void addExtension({required String url, required String version}) {
    _section('PBXBuildFile', [
      '$_sourceInBuild = {isa = PBXBuildFile; fileRef = $_source; };',
      '$_packageInBuild = {isa = PBXBuildFile; productRef = $_packageProduct; };',
      '$_productInBuild = {isa = PBXBuildFile; fileRef = $_product; settings = {ATTRIBUTES = (RemoveHeadersOnCopy, ); }; };',
    ]);
    String file(String id, String type, String path) =>
        '$id = {isa = PBXFileReference; lastKnownFileType = $type; path = $path; sourceTree = "<group>"; };';
    _section('PBXFileReference', [
      file(_source, 'sourcecode.swift', 'NotificationService.swift'),
      file(_infoPlist, 'text.plist.xml', 'Info.plist'),
      file(
        _entitlements,
        'text.plist.entitlements',
        '$extensionName.entitlements',
      ),
      file(_xcconfig, 'text.xcconfig', '$extensionName.xcconfig'),
      '$_product = {isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = $extensionName.appex; sourceTree = BUILT_PRODUCTS_DIR; };',
    ]);
    _section('PBXGroup', [
      _entry(_group, 'PBXGroup', {
        'children': [_source, _infoPlist, _entitlements, _xcconfig],
        'path': extensionName,
        'sourceTree': '"<group>"',
      }),
    ]);
    String phase(
      String id,
      String type,
      List<String> files, [
      Map<String, Object> more = const {},
    ]) => _entry(id, type, {
      'buildActionMask': '2147483647',
      ...more,
      'files': files,
      'runOnlyForDeploymentPostprocessing': '0',
    });
    _section('PBXFrameworksBuildPhase', [
      phase(_frameworksPhase, 'PBXFrameworksBuildPhase', [_packageInBuild]),
    ]);
    _section('PBXSourcesBuildPhase', [
      phase(_sourcesPhase, 'PBXSourcesBuildPhase', [_sourceInBuild]),
    ]);
    _section('PBXCopyFilesBuildPhase', [
      phase(
        _embedPhase,
        'PBXCopyFilesBuildPhase',
        [_productInBuild],
        {
          'dstPath': '""',
          'dstSubfolderSpec': '13',
          'name': '"Embed XNotify Extension"',
        },
      ),
    ]);
    _section('PBXNativeTarget', [
      _entry(_target, 'PBXNativeTarget', {
        'buildConfigurationList': _configurationList,
        'buildPhases': [_sourcesPhase, _frameworksPhase],
        'buildRules': <String>[],
        'dependencies': <String>[],
        'name': extensionName,
        'packageProductDependencies': [_packageProduct],
        'productName': extensionName,
        'productReference': _product,
        'productType': '"com.apple.product-type.app-extension"',
      }),
    ]);
    _section('PBXContainerItemProxy', [
      _entry(_proxy, 'PBXContainerItemProxy', {
        'containerPortal': _rootId,
        'proxyType': '1',
        'remoteGlobalIDString': _target,
        'remoteInfo': extensionName,
      }),
    ]);
    _section('PBXTargetDependency', [
      _entry(_dependency, 'PBXTargetDependency', {
        'target': _target,
        'targetProxy': _proxy,
      }),
    ]);
    _section('XCRemoteSwiftPackageReference', [
      _entry(_package, 'XCRemoteSwiftPackageReference', {
        'repositoryURL': '"$url"',
        'requirement': {
          'kind': 'versionRange',
          'maximumVersion': '100.0.0',
          'minimumVersion': '${version.split('.').first}.0.0',
        },
      }),
    ]);
    _section('XCSwiftPackageProductDependency', [
      _entry(_packageProduct, 'XCSwiftPackageProductDependency', {
        'package': _package,
        'productName': 'NotificationSDK',
      }),
    ]);

    // One configuration for each of the app's, flavors included.
    final configurations = {
      for (final (index, app) in _appConfigurations.indexed)
        _id(_firstConfiguration + index): app,
    };
    _section('XCBuildConfiguration', [
      for (final MapEntry(key: id, value: app) in configurations.entries)
        _entry(id, 'XCBuildConfiguration', {
          'baseConfigurationReference': _xcconfig,
          'buildSettings': _extensionSettings(app),
          'name': '"${_object(app)['name']}"',
        }),
    ]);
    _section('XCConfigurationList', [
      _entry(_configurationList, 'XCConfigurationList', {
        'buildConfigurations': [...configurations.keys],
        'defaultConfigurationIsVisible': '0',
        'defaultConfigurationName': 'Release',
      }),
    ]);

    _addToList(_rootId, 'packageReferences', _package);
    _addToList(_rootId, 'targets', _target, last: true); // the app stays first
    _addToList(_project['mainGroup'] as String, 'children', _group);
    _addToList(_project['productRefGroup'] as String, 'children', _product);
    _addToList(_app, 'dependencies', _dependency);
    _embedBeforeFlutter();
  }

  Map<String, Object> _extensionSettings(String app) {
    final team = _setting(app, 'DEVELOPMENT_TEAM');
    final target =
        double.tryParse(_setting(app, 'IPHONEOS_DEPLOYMENT_TARGET') ?? '') ??
        13;
    return {
      'CODE_SIGN_ENTITLEMENTS': '$extensionName/$extensionName.entitlements',
      'CODE_SIGN_STYLE': _setting(app, 'CODE_SIGN_STYLE') ?? 'Automatic',
      if (team != null) 'DEVELOPMENT_TEAM': '"$team"',
      'GENERATE_INFOPLIST_FILE': 'NO',
      'INFOPLIST_FILE': '$extensionName/Info.plist',
      'IPHONEOS_DEPLOYMENT_TARGET': '${target < 13 ? 13.0 : target}',
      'LD_RUNPATH_SEARCH_PATHS': [
        r'"$(inherited)"',
        '"@executable_path/Frameworks"',
        '"@executable_path/../../Frameworks"',
      ],
      'PRODUCT_BUNDLE_IDENTIFIER':
          '"${_setting(app, 'PRODUCT_BUNDLE_IDENTIFIER') ?? bundleId}.$extensionName"',
      'PRODUCT_NAME': r'"$(TARGET_NAME)"',
      'SKIP_INSTALL': 'YES',
      'SWIFT_VERSION': '5.0',
      'TARGETED_DEVICE_FAMILY': '"1,2"',
    };
  }

  /// After Flutter's "Thin Binary" step, Xcode would report a build cycle.
  void _embedBeforeFlutter() {
    final thin = _ids(_object(_app), 'buildPhases').where(
      (id) => '${_object(id)['shellScript'] ?? ''}'.contains('embed_and_thin'),
    );
    if (thin.isEmpty) {
      throw const SetupException(
        "Flutter's build step is missing from the app target.",
      );
    }
    _edit(
      _app,
      (block) => block.replaceFirst(
        '\t\t\t\t${thin.first}',
        '\t\t\t\t$_embedPhase,\n\t\t\t\t${thin.first}',
      ),
    );
  }

  // Text

  /// An object in the project's own format, without the indentation of its first line.
  static String _entry(String id, String type, Map<String, Object> values) =>
      '$id = ${_value({'isa': type, ...values}, 2)};';

  static String _value(Object value, int depth) {
    final indent = '\t' * (depth + 1);
    final end = '\t' * depth;
    return switch (value) {
      Map<String, Object>() =>
        '{\n${[for (final MapEntry(:key, :value) in value.entries) '$indent$key = ${_value(value, depth + 1)};\n'].join()}$end}',
      List<String>() =>
        '(\n${[for (final item in value) '$indent$item,\n'].join()}$end)',
      _ => '$value',
    };
  }

  /// Adds [entries] to a section, which a project without such objects doesn't have.
  void _section(String name, List<String> entries) {
    final body = [for (final entry in entries) '\t\t$entry\n'].join();
    final end = '/* End $name section */';
    final marker = _text.contains(end) ? end : '\t};\n\trootObject';
    if (!_text.contains(marker)) {
      throw const SetupException('This Xcode project has an unknown layout.');
    }
    _text = _text.replaceFirst(
      marker,
      marker == end
          ? '$body$end'
          : '\n/* Begin $name section */\n$body$end\n$marker',
    );
  }

  /// Changes the text of the object [id].
  void _edit(String id, String Function(String block) change) {
    final start = _text.indexOf(
      RegExp('\\n\\t\\t$id (/\\*[^\\n]*\\*/ )?= \\{'),
    );
    final end = start < 0 ? -1 : _text.indexOf('\n\t\t};', start);
    if (end < 0) {
      throw const SetupException('This Xcode project has an unknown layout.');
    }
    final block = _text.substring(start, end);
    final changed = change(block);
    if (changed == block) {
      throw const SetupException('This Xcode project has an unknown layout.');
    }
    _text = _text.replaceRange(start, end, changed);
  }

  void _addToList(String id, String key, String value, {bool last = false}) =>
      _edit(id, (block) {
        final list = RegExp('$key = \\(\\n((?:[^)]*\\n)?)\\t\\t\\t\\);');
        if (!list.hasMatch(block)) {
          return block.replaceFirst(
            '= {\n',
            '= {\n\t\t\t$key = (\n\t\t\t\t$value,\n\t\t\t);\n',
          );
        }
        return block.replaceFirstMapped(list, (match) {
          final line = '\t\t\t\t$value,\n';
          final items = last ? '${match[1]}$line' : '$line${match[1]}';
          return '$key = (\n$items\t\t\t);';
        });
      });

  /// Writes the project. Keeps the original beside it, and puts it back if Xcode couldn't
  /// read the new one. Returns whether anything changed.
  bool save() {
    if (_text == _original) return false;
    final backup = File('${file.path}.xnotify-backup')
      ..writeAsStringSync(_original);
    file.writeAsStringSync(_text);
    if (!Plist(file).isValid) {
      file.writeAsStringSync(_original);
      backup.deleteSync();
      throw const SetupException(
        'The changed Xcode project was not valid, so it was put back.',
      );
    }
    return true;
  }
}
