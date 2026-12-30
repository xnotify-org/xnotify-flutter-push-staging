package ai.xnotify.flutter.push

import android.app.Activity
import android.app.Application
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import com.xpush.sdk.NotificationManager
import com.xpush.sdk.PushClickDestination
import com.xpush.sdk.XPush
import com.xpush.sdk.XPushDeepLinkHandler
import com.xpush.sdk.customdata.XNotifyCustomDataEvent
import com.xpush.sdk.customdata.XNotifyCustomDataListener
import com.xpush.sdk.deeplink.LinkType
import com.xpush.sdk.deeplink.XPushLink
import com.xpush.sdk.inapp.InAppConfig
import com.xpush.sdk.inapp.InAppMessaging

/** Runs [PushSdk.connect] when Android creates the app's process, before any screen or push. */
class XNotifyPushStartup : ContentProvider() {
  override fun onCreate(): Boolean {
    PushSdk.connect(context!!.applicationContext as Application)
    return true
  }

  override fun query(
    uri: Uri,
    projection: Array<String>?,
    selection: String?,
    selectionArgs: Array<String>?,
    sortOrder: String?,
  ): Cursor? = null

  override fun getType(uri: Uri): String? = null

  override fun insert(uri: Uri, values: ContentValues?): Uri? = null

  override fun delete(uri: Uri, selection: String?, selectionArgs: Array<String>?) = 0

  override fun update(
    uri: Uri,
    values: ContentValues?,
    selection: String?,
    selectionArgs: Array<String>?,
  ) = 0
}

/** The parts of the native SDK that live as long as the app's process, longer than Flutter. */
internal object PushSdk : Application.ActivityLifecycleCallbacks {
  private val main = Handler(Looper.getMainLooper())
  private lateinit var app: Application
  private var start: ((Activity) -> Unit)? = null
  private var startedWith: Activity? = null
  private var flutterActivity: Activity? = null
  private var isFlutterResumed = false
  private var inAppScreen: String? = null
  private var lastUnread: Int? = null

  var propertyId: String? = null
    private set

  fun connect(application: Application) {
    app = application
    // First, so that the SDK hears about the app's screens before we do.
    NotificationManager.setApplicationContext(application)
    XPush.setDeepLinkHandler(
      object : XPushDeepLinkHandler {
        override fun onDeepLink(context: Context, link: XPushLink, messageId: String?): Boolean {
          PushOutbox.send(PushStream.DEEP_LINK) { it.onDeepLink(link.toDart(messageId)) {} }
          main.post(::showFlutter)
          // Dart can't answer in time whether it opened the link. It always gets it.
          return true
        }
      }
    )
    NotificationManager.setCustomDataListener(
      object : XNotifyCustomDataListener {
        override fun onCustomData(event: XNotifyCustomDataEvent) =
          PushOutbox.send(PushStream.CUSTOM_DATA) { it.onCustomData(event.toDart()) {} }
      }
    )
    InAppMessaging.setNavigationHandler { _, screen ->
      if (screen != null) {
        PushOutbox.send(PushStream.IN_APP_NAVIGATE) { it.onInAppNavigate(screen) {} }
      }
    }
    NotificationManager.onUnreadCountChanged = { unreadMayHaveChanged() }
    application.registerActivityLifecycleCallbacks(this)
  }

  /** The inbox, or nothing at all, can be on the screen when the app has to show a link. */
  private fun showFlutter() {
    if (isFlutterResumed) return
    app.packageManager
      .getLaunchIntentForPackage(app.packageName)
      ?.addFlags(
        Intent.FLAG_ACTIVITY_NEW_TASK or
          Intent.FLAG_ACTIVITY_CLEAR_TOP or
          Intent.FLAG_ACTIVITY_SINGLE_TOP
      )
      ?.let(app::startActivity)
  }

  fun initialize(propertyId: String, eventKey: String?, options: OptionsMessage) {
    val activity =
      flutterActivity ?: throw FlutterError("no_activity", "The app has no screen yet", null)
    this.propertyId = propertyId
    if (options.allowedUrlSchemes.isNotEmpty()) {
      NotificationManager.setAllowedUrlSchemes(options.allowedUrlSchemes)
    }
    val start = { screen: Activity ->
      startedWith = screen
      // First. The SDK fetches in-app messages while it initializes, and skips that without this.
      if (eventKey != null) {
        val version = app.packageManager.getPackageInfo(app.packageName, 0).versionName
        NotificationManager.configureInApp(
          InAppConfig(eventKey = eventKey, appVersion = version.orEmpty())
        )
      }
      NotificationManager.initialize(
        activity = screen,
        property_id = propertyId,
        colorCode = options.accentColor,
        titleInbox = "Inbox",
        enableSocket = options.enableSocket,
        channelConfig = options.showChannelSettings,
        ingestKey = options.ingestKey,
        pushTray = options.showNotificationsInForeground,
        deepLinkBaseUrl = options.deepLinkBaseUrl,
        eventKey = eventKey,
        showTabs = options.showTabs,
        pushClickDestination =
          when (options.pushTapDestination) {
            XNotifyPushTapDestination.INBOX -> PushClickDestination.INBOX
            XNotifyPushTapDestination.APP -> PushClickDestination.HOST_APP
          },
      )
    }
    start(activity)
    this.start = start
    unreadMayHaveChanged()
  }

  // The activity that shows Flutter

  fun attach(activity: Activity) {
    flutterActivity = activity
    readPushTap(activity.intent)
    // The SDK holds on to the activity it was started with. Give it the new one.
    if (activity !== startedWith) start?.invoke(activity)
  }

  fun detach(activity: Activity) {
    if (flutterActivity === activity) {
      flutterActivity = null
      isFlutterResumed = false
    }
  }

  /** A push tap opens the app with the message ID in the intent. */
  fun readPushTap(intent: Intent?) {
    val messageId = intent?.getStringExtra(PushClickDestination.EXTRA_MESSAGE_ID) ?: return
    // Read once. Android also repeats the old intent when the app is reopened from the
    // recent apps list.
    intent.removeExtra(PushClickDestination.EXTRA_MESSAGE_ID)
    if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
    PushOutbox.send(PushStream.PUSH_TAP) { it.onPushTap(messageId) {} }
  }

  fun setInAppScreen(name: String?) {
    inAppScreen = name
    NotificationManager.setInAppScreen(name)
  }

  override fun onActivityResumed(activity: Activity) {
    if (activity !== flutterActivity) return
    isFlutterResumed = true
    // The SDK forgets the name whenever a native screen pauses, such as the inbox.
    inAppScreen?.let(NotificationManager::setInAppScreen)
    // It doesn't report messages that were read in the inbox.
    unreadMayHaveChanged()
  }

  override fun onActivityPaused(activity: Activity) {
    if (activity === flutterActivity) isFlutterResumed = false
  }

  override fun onActivityCreated(activity: Activity, state: Bundle?) = Unit

  override fun onActivityStarted(activity: Activity) = Unit

  override fun onActivityStopped(activity: Activity) = Unit

  override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) = Unit

  override fun onActivityDestroyed(activity: Activity) = Unit

  // Unread count

  /** Dart has started to listen, so it needs the count even if it is the same. */
  fun sendUnreadCount() {
    lastUnread = null
    sendUnreadCountIfChanged()
  }

  private fun unreadMayHaveChanged() {
    main.post(::sendUnreadCountIfChanged)
    // The SDK can announce a message just before it has saved it.
    main.postDelayed(::sendUnreadCountIfChanged, 1000)
  }

  private fun sendUnreadCountIfChanged() {
    if (start == null || !PushOutbox.isListening(PushStream.UNREAD_COUNT)) return
    val count = NotificationManager.getUnreadCount(app)
    if (count == lastUnread) return
    lastUnread = count
    PushOutbox.send(PushStream.UNREAD_COUNT) { it.onUnreadCount(count.toLong()) {} }
  }
}

internal fun XPushLink.toDart(messageId: String?) =
  XNotifyDeepLink(
    url = raw,
    type =
      when (type) {
        LinkType.HTTPS -> XNotifyLinkType.HTTPS
        LinkType.HTTP -> XNotifyLinkType.HTTP
        LinkType.APP_LINK -> XNotifyLinkType.APP_LINK
        LinkType.SLUG -> XNotifyLinkType.SLUG
      },
    scheme = scheme,
    host = host,
    path = path,
    query = query,
    messageId = messageId,
  )

internal fun XNotifyCustomDataEvent.toDart() =
  XNotifyCustomData(
    json = customData,
    source =
      when (source) {
        XNotifyCustomDataEvent.Source.PUSH_TAP -> XNotifyCustomDataSource.PUSH_TAP
        XNotifyCustomDataEvent.Source.RECEIVED_IN_APP -> XNotifyCustomDataSource.RECEIVED_IN_APP
        XNotifyCustomDataEvent.Source.ON_APP_OPEN -> XNotifyCustomDataSource.ON_APP_OPEN
        XNotifyCustomDataEvent.Source.INBOX_TAP -> XNotifyCustomDataSource.INBOX_TAP
      },
    messageId = messageId,
    campaignId = campaignId,
    buttonId = buttonId,
  )
