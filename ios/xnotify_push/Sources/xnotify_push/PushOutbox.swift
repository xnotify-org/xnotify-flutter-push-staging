import Foundation

/// What the native SDK reports, on its way to Dart. The SDK can report before Flutter
/// runs, so each thing is held here until Dart listens to its stream.
@MainActor
enum PushOutbox {
  typealias Message = (PushFlutterApi) -> Void

  /// Enough for any launch. An app that never listens must not fill the memory.
  private static let maxHeld = 100

  private static var held: [(stream: PushStream, message: Message)] = []
  private static var listeners: [PushStream: PushFlutterApi] = [:]

  static func send(_ stream: PushStream, _ message: @escaping Message) {
    if let dart = listeners[stream] {
      message(dart)
      return
    }
    if held.count == maxHeld { held.removeFirst() }
    held.append((stream, message))
  }

  static func isListening(_ stream: PushStream) -> Bool {
    listeners[stream] != nil
  }

  static func startListening(_ stream: PushStream, _ dart: PushFlutterApi) {
    listeners[stream] = dart
    let waiting = held.filter { $0.stream == stream }
    held.removeAll { $0.stream == stream }
    waiting.forEach { $0.message(dart) }
  }

  static func stopListening(_ stream: PushStream, _ dart: PushFlutterApi) {
    if listeners[stream] === dart { listeners[stream] = nil }
  }

  /// `dart` is gone, with its Flutter engine.
  static func forget(_ dart: PushFlutterApi) {
    listeners = listeners.filter { $0.value !== dart }
  }
}
