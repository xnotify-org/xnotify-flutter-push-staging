package ai.xnotify.flutter.push

import android.content.Context
import android.content.ContextWrapper
import com.google.firebase.messaging.RemoteMessage
import com.xpush.sdk.MyFirebaseMessagingService

/**
 * For apps that have their own Firebase messaging service. Android gives messages to only one
 * service, so such an app removes the plugin's from its manifest and forwards to this object from
 * its own. The README shows how.
 */
object XNotifyPushMessaging {
  /**
   * Call it from `onMessageReceived`, on the thread that runs there. Returns whether the message was
   * from XNotify; if not, it is the app's own.
   */
  @JvmStatic
  fun handleMessage(context: Context, message: RemoteMessage): Boolean {
    val isOurs = !message.data["mkey"].isNullOrEmpty() || message.data["xn_type"] == "resync"
    if (isOurs) service(context).onMessageReceived(message)
    return isOurs
  }

  /** Call it from `onNewToken`, for every token. */
  @JvmStatic
  fun handleNewToken(context: Context, token: String) = service(context).onNewToken(token)

  /** A service that Android didn't create has no context, and the SDK's needs one. */
  private fun service(context: Context) =
    MyFirebaseMessagingService().also {
      ContextWrapper::class
        .java
        .getDeclaredMethod("attachBaseContext", Context::class.java)
        .apply { isAccessible = true }
        .invoke(it, context.applicationContext)
    }
}
