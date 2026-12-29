package ai.xnotify.flutter.push

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.xpush.sdk.NotificationMainActivity
import com.xpush.sdk.NotificationManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry

/** Passes the calls from Dart to the native SDK. */
class XNotifyPushPlugin :
  FlutterPlugin,
  ActivityAware,
  PluginRegistry.NewIntentListener,
  PluginRegistry.RequestPermissionsResultListener,
  PushHostApi {
  private lateinit var context: Context
  private lateinit var dart: PushFlutterApi
  private var activity: ActivityPluginBinding? = null
  private val permissionCallbacks = mutableListOf<(Result<Boolean>) -> Unit>()
  private val main = Handler(Looper.getMainLooper())
  private val sdk = NotificationManager

  override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    context = binding.applicationContext
    dart = PushFlutterApi(binding.binaryMessenger)
    PushHostApi.setUp(binding.binaryMessenger, this)
  }

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    PushHostApi.setUp(binding.binaryMessenger, null)
    PushOutbox.forget(dart)
  }

  override fun onAttachedToActivity(binding: ActivityPluginBinding) {
    activity = binding
    binding.addOnNewIntentListener(this)
    binding.addRequestPermissionsResultListener(this)
    PushSdk.attach(binding.activity)
  }

  override fun onDetachedFromActivity() {
    val binding = activity ?: return
    binding.removeOnNewIntentListener(this)
    binding.removeRequestPermissionsResultListener(this)
    PushSdk.detach(binding.activity)
    activity = null
    answerPermission()
  }

  override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
    onAttachedToActivity(binding)

  override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

  override fun onNewIntent(intent: Intent): Boolean {
    PushSdk.readPushTap(intent)
    return false // others may want it too
  }

  // Calls from Dart

  override fun initialize(propertyId: String, eventKey: String?, options: OptionsMessage) {
    checkEnvironments()
    PushSdk.initialize(propertyId, eventKey, options)
  }

  /** An app must not mix, for example, staging Push with global Events. */
  private fun checkEnvironments() {
    val metaData =
      context.packageManager
        .getApplicationInfo(context.packageName, PackageManager.GET_META_DATA)
        .metaData
    val push = metaData?.getString("ai.xnotify.flutter.push.environment")
    val events = metaData?.getString("ai.xnotify.flutter.events.environment") ?: return
    if (push != events) {
      throw FlutterError(
        "environment_mismatch",
        "xnotify_push is for $push, but xnotify_events is for $events. Install both from the " +
          "same environment.",
      )
    }
  }

  override fun setListening(stream: PushStream, listening: Boolean) {
    if (!listening) return PushOutbox.stopListening(stream, dart)
    PushOutbox.startListening(stream, dart)
    if (stream == PushStream.UNREAD_COUNT) PushSdk.sendUnreadCount()
  }

  override fun requestPermission(callback: (Result<Boolean>) -> Unit) {
    val permission = Manifest.permission.POST_NOTIFICATIONS
    val mustAsk =
      Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
        context.checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED
    if (!mustAsk) return callback(Result.success(areNotificationsEnabled()))
    val activity = activity?.activity
    if (activity == null) {
      return callback(Result.failure(FlutterError("no_activity", "The app has no screen yet")))
    }
    permissionCallbacks += callback
    // One dialog answers everyone who asked meanwhile.
    if (permissionCallbacks.size == 1) {
      activity.requestPermissions(arrayOf(permission), PERMISSION_REQUEST)
    }
  }

  override fun onRequestPermissionsResult(
    requestCode: Int,
    permissions: Array<out String>,
    grantResults: IntArray,
  ): Boolean {
    if (requestCode != PERMISSION_REQUEST) return false
    answerPermission()
    return true
  }

  private fun answerPermission() {
    val callbacks = permissionCallbacks.toList()
    permissionCallbacks.clear()
    callbacks.forEach { it(Result.success(areNotificationsEnabled())) }
  }

  private fun areNotificationsEnabled() =
    context.getSystemService(android.app.NotificationManager::class.java).areNotificationsEnabled()

  override fun identify(
    externalId: String?,
    phone: String?,
    email: String?,
    identityToken: String?,
  ) =
    sdk.identify(
      context,
      externalId = externalId,
      phone = phone,
      email = email,
      propertyId = PushSdk.propertyId,
      identityToken = identityToken,
    )

  override fun updateContact(
    phone: String?,
    email: String?,
    externalId: String?,
    identityToken: String?,
    callback: (Result<Boolean>) -> Unit,
  ) =
    sdk.updateContact(
      context,
      phone = phone,
      email = email,
      externalId = externalId,
      identityToken = identityToken,
    ) { updated ->
      main.post { callback(Result.success(updated)) }
    }

  override fun logout(callback: (Result<Boolean>) -> Unit) =
    sdk.deactivateSubscriber(context, "user_request") { done ->
      // Until registration has finished, the SDK leaves the user in place.
      if (!done) sdk.clearIdentity(context)
      main.post { callback(Result.success(done)) }
    }

  /** The SDK's own `showInbox` opens one unread message, not the inbox. */
  override fun openInbox() {
    val inbox = Intent(context, NotificationMainActivity::class.java)
    val activity = activity?.activity
    if (activity != null) {
      activity.startActivity(inbox)
    } else {
      context.startActivity(inbox.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
  }

  override fun getUnreadCount(): Long = sdk.getUnreadCount(context).toLong()

  override fun addTags(tags: List<String>) = sdk.addTags(context, tags)

  override fun removeTags(tags: List<String>) = sdk.removeTags(context, tags)

  override fun getTags(callback: (Result<List<String>>) -> Unit) =
    sdk.getTagsResult(context) { result ->
      main.post {
        callback(
          result.recoverCatching { throw FlutterError("get_tags_failed", it.message ?: "$it") }
        )
      }
    }

  override fun setProfile(fields: Map<String, String>) = sdk.setProfile(context, fields)

  override fun removeProfileKeys(keys: List<String>) = sdk.removeProfileKeys(context, keys)

  override fun track(name: String, properties: Map<String, Any?>) = sdk.track(name, properties)

  override fun setInAppScreen(name: String?) = PushSdk.setInAppScreen(name)

  override fun setInAppUserProperties(properties: Map<String, Any?>) =
    sdk.setInAppUserProperties(properties)

  override fun setTrackingEnabled(enabled: Boolean) = sdk.setTrackingEnabled(context, enabled)

  override fun deleteLocalData(callback: (Result<Unit>) -> Unit) {
    sdk.deleteLocalData(context)
    callback(Result.success(Unit))
  }

  private companion object {
    const val PERMISSION_REQUEST = 0x584E
  }
}
