package ai.xnotify.flutter.push

import android.os.Handler
import android.os.Looper

/**
 * What the native SDK reports, on its way to Dart. The SDK can report before Flutter runs, so each
 * thing is held here until Dart listens to its stream. Used on the main thread only, except [send].
 */
internal object PushOutbox {
  /** Enough for any launch. An app that never listens must not fill the memory. */
  private const val MAX_HELD = 100

  private val main = Handler(Looper.getMainLooper())
  private val held = ArrayDeque<Pair<PushStream, (PushFlutterApi) -> Unit>>()
  private val listeners = mutableMapOf<PushStream, PushFlutterApi>()

  /** Can be called on any thread. */
  fun send(stream: PushStream, message: (PushFlutterApi) -> Unit) {
    if (Looper.myLooper() != Looper.getMainLooper()) {
      main.post { send(stream, message) }
      return
    }
    val dart = listeners[stream]
    if (dart != null) {
      message(dart)
      return
    }
    if (held.size == MAX_HELD) held.removeFirst()
    held += stream to message
  }

  fun isListening(stream: PushStream) = stream in listeners

  fun startListening(stream: PushStream, dart: PushFlutterApi) {
    listeners[stream] = dart
    val waiting = held.filter { it.first == stream }
    held.removeAll(waiting)
    waiting.forEach { (_, message) -> message(dart) }
  }

  fun stopListening(stream: PushStream, dart: PushFlutterApi) {
    if (listeners[stream] === dart) listeners.remove(stream)
  }

  /** [dart] is gone, with its Flutter engine. */
  fun forget(dart: PushFlutterApi) {
    listeners.values.removeAll { it === dart }
  }
}
