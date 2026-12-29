import 'dart:convert';
import 'dart:io';

import 'setup_exception.dart';

/// An Info.plist, entitlements or project file, read and changed with macOS's `plutil`,
/// which leaves the rest of the file as it is.
class Plist {
  Plist(this.file);

  final File file;

  static const _empty = '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict/></plist>
''';

  void createIfMissing() {
    if (!file.existsSync()) file.writeAsStringSync(_empty);
  }

  Map<String, dynamic> read() =>
      jsonDecode(_plutil(['-convert', 'json', '-o', '-', file.path]))
          as Map<String, dynamic>;

  void set(String key, Object value) => _plutil([
    '-replace',
    // A dot would mean a key inside another one.
    key.replaceAll('.', r'\.'),
    ...value is String ? ['-string', value] : ['-json', jsonEncode(value)],
    file.path,
  ]);

  /// Adds [value] to the list at [key], unless it is there.
  void addTo(String key, String value) {
    final list = read()[key] as List? ?? const [];
    if (!list.contains(value)) set(key, [...list, value]);
  }

  bool get isValid =>
      Process.runSync('plutil', ['-lint', file.path]).exitCode == 0;

  static String _plutil(List<String> arguments) {
    final result = Process.runSync('plutil', arguments);
    if (result.exitCode != 0) {
      throw SetupException(
        'plutil ${arguments.join(' ')}: ${result.stderr}${result.stdout}',
      );
    }
    return result.stdout as String;
  }
}
