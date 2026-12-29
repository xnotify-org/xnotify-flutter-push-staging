package ai.xnotify.flutter.push

import android.Manifest
import android.app.Activity
import android.app.Application
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Looper
import androidx.test.core.app.ApplicationProvider
import com.google.firebase.messaging.RemoteMessage
import com.tencent.mmkv.MMKV
import com.xpush.sdk.XPush
import com.xpush.sdk.customdata.XNotifyCustomDataEvent
import com.xpush.sdk.deeplink.LinkType
import com.xpush.sdk.deeplink.XPushLink
import com.xpush.sdk.inapp.InAppMessaging
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import java.lang.reflect.Proxy
import java.nio.ByteBuffer
import java.time.Duration
import kotlin.concurrent.thread
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.Implements

class FlutterScreen : Activity()

/** Leaves the SDK's storage empty, because its native code runs on Android only. */
@Implements(MMKV::class)
class NoStorage

/**
 * Runs the bridge against the real native SDK. The SDK's storage needs an Android device, so what
 * comes after `initialize` is tested by the example app's integration test.
 */
@RunWith(RobolectricTestRunner::class)
@Config(
  sdk = [34],
  shadows = [NoStorage::class],
  instrumentedPackages = ["com.tencent.mmkv"],
)
class XNotifyPushPluginTest {
  private val application: Application = ApplicationProvider.getApplicationContext()
  private val plugin = XNotifyPushPlugin()

  /** What Dart received: the method and its value. */
  private val received = mutableListOf<Pair<String, Any?>>()

  private val messenger =
    object : BinaryMessenger {
      override fun send(channel: String, message: ByteBuffer?) = send(channel, message, null)

      override fun send(
        channel: String,
        message: ByteBuffer?,
        callback: BinaryMessenger.BinaryReply?,
      ) {
        assertEquals(Looper.getMainLooper(), Looper.myLooper())
        message!!.flip()
        val arguments = PushFlutterApi.codec.decodeMessage(message) as List<*>
        received += channel.substringAfterLast('.') to arguments.single()
      }

      override fun setMessageHandler(
        channel: String,
        handler: BinaryMessenger.BinaryMessageHandler?,
      ) = Unit
    }

  private val options =
    OptionsMessage(
      accentColor = "#017AFF",
      enableSocket = false,
      showTabs = true,
      showChannelSettings = false,
      showNotificationsInForeground = true,
      pushTapDestination = XNotifyPushTapDestination.APP,
      deepLinkBaseUrl = null,
      allowedUrlSchemes = listOf("tel"),
      ingestKey = null,
    )

  private val engine: FlutterPlugin.FlutterPluginBinding by lazy {
    val constructor = FlutterPlugin.FlutterPluginBinding::class.java.constructors.single()
    val arguments =
      constructor.parameterTypes.map {
        when (it) {
          Context::class.java -> application
          BinaryMessenger::class.java -> messenger
          else -> null
        }
      }
    constructor.newInstance(*arguments.toTypedArray()) as FlutterPlugin.FlutterPluginBinding
  }

  @Before
  fun setUp() {
    // Android runs this when it creates the process. Robolectric doesn't.
    Robolectric.setupContentProvider(XNotifyPushStartup::class.java)
    plugin.onAttachedToEngine(engine)
  }

  @After
  fun tearDown() {
    plugin.onDetachedFromActivity()
    plugin.onDetachedFromEngine(engine)
  }

  private fun open(intent: Intent = Intent()): Activity {
    val screen = Robolectric.buildActivity(FlutterScreen::class.java, intent)
    val binding =
      Proxy.newProxyInstance(
        javaClass.classLoader,
        arrayOf(ActivityPluginBinding::class.java),
      ) { _, method, _ ->
        if (method.name == "getActivity") screen.get() else null
      }
    plugin.onAttachedToActivity(binding as ActivityPluginBinding)
    screen.setup()
    return screen.get()
  }

  private fun runMain() = shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(2))

  private fun openLink(url: String) =
    XPush.deepLinkHandler!!.onDeepLink(
      application,
      XPushLink(url, LinkType.SLUG, null, null, url, mapOf("a" to "1")),
      "m1",
    )

  @Test
  fun `the process start connects the SDK, and links wait for Dart`() {
    // From a network thread, as the SDK does.
    thread { assertTrue(openLink("offers/12")) }.join()
    runMain()
    assertEquals(emptyList<Any>(), received)

    plugin.setListening(PushStream.PUSH_TAP, true)
    assertEquals(emptyList<Any>(), received)
    plugin.setListening(PushStream.DEEP_LINK, true)
    val link =
      XNotifyDeepLink(
        url = "offers/12",
        type = XNotifyLinkType.SLUG,
        scheme = null,
        host = null,
        path = "offers/12",
        query = mapOf("a" to "1"),
        messageId = "m1",
      )
    assertEquals(listOf("onDeepLink" to link), received)

    // Only once, also after the app stopped and started to listen.
    plugin.setListening(PushStream.DEEP_LINK, false)
    openLink("next")
    plugin.setListening(PushStream.DEEP_LINK, true)
    assertEquals(listOf("offers/12", "next"), received.map { (it.second as XNotifyDeepLink).url })
  }

  @Test
  fun `a link brings the app to the front only when it is not there`() {
    shadowOf(application.packageManager).apply {
      val main = android.content.ComponentName(application, FlutterScreen::class.java)
      addActivityIfNotPresent(main)
      addIntentFilterForActivity(
        main,
        android.content.IntentFilter(Intent.ACTION_MAIN).apply {
          addCategory(Intent.CATEGORY_LAUNCHER)
        },
      )
    }
    openLink("a")
    runMain()
    assertEquals(
      FlutterScreen::class.java.name,
      shadowOf(application).nextStartedActivity.component!!.className,
    )
    open()
    openLink("b")
    runMain()
    assertNull(shadowOf(application).nextStartedActivity)
  }

  @Test
  fun `custom data and screens from in-app messages reach Dart`() {
    val event =
      XNotifyCustomDataEvent(XNotifyCustomDataEvent.Source.INBOX_TAP, "m", null, "{}", "b")
    assertEquals(
      XNotifyCustomData("{}", XNotifyCustomDataSource.INBOX_TAP, "m", null, "b"),
      event.toDart(),
    )
    plugin.setListening(PushStream.IN_APP_NAVIGATE, true)
    val handler =
      InAppMessaging::class.java.methods
        .single { it.name == "access\$getNavigationHandler\$p" }
        .invoke(null) as Function2<String?, String?, Unit>
    handler("navigate", "offers")
    handler("navigate", null)
    assertEquals(listOf("onInAppNavigate" to "offers"), received)
  }

  @Test
  fun `a push tap is read once, at launch and while running`() {
    fun tapped(id: String) = Intent().putExtra("xnotify_message_id", id)
    open(tapped("m1"))
    plugin.setListening(PushStream.PUSH_TAP, true)
    assertFalse(plugin.onNewIntent(tapped("m2")))
    plugin.onNewIntent(Intent())
    plugin.onNewIntent(tapped("old").addFlags(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY))
    assertEquals(listOf("onPushTap" to "m1", "onPushTap" to "m2"), received)
  }

  @Test
  fun `permission is asked once and answers everyone`() {
    val screen = open()
    val answers = mutableListOf<Boolean>()
    plugin.requestPermission { answers += it.getOrThrow() }
    plugin.requestPermission { answers += it.getOrThrow() }
    val request = shadowOf(screen).lastRequestedPermission
    assertEquals(listOf(Manifest.permission.POST_NOTIFICATIONS), request.requestedPermissions.toList())
    assertEquals(emptyList<Boolean>(), answers)

    assertFalse(plugin.onRequestPermissionsResult(1, arrayOf(), intArrayOf()))
    shadowOf(application.getSystemService(android.app.NotificationManager::class.java))
      .setNotificationsEnabled(false)
    assertTrue(
      plugin.onRequestPermissionsResult(
        request.requestCode,
        request.requestedPermissions,
        intArrayOf(PackageManager.PERMISSION_DENIED),
      )
    )
    assertEquals(listOf(false, false), answers)
  }

  @Test
  fun `the inbox opens`() {
    val screen = open()
    plugin.openInbox()
    assertEquals(
      "com.xpush.sdk.NotificationMainActivity",
      shadowOf(screen).nextStartedActivity.component!!.className,
    )
  }

  @Test
  fun `an app's own Firebase service can forward`() {
    val ours = RemoteMessage.Builder("x").addData("xn_type", "resync").build()
    val other = RemoteMessage.Builder("x").addData("a", "b").build()
    assertFalse(XNotifyPushMessaging.handleMessage(application, other))
    // Reaching the SDK's storage shows that it got a context.
    assertThrows(RuntimeException::class.java) {
      XNotifyPushMessaging.handleMessage(application, ours)
    }
  }

  @Test
  fun `an Events plugin from another environment is refused`() {
    open()
    val info =
      shadowOf(application.packageManager).getInternalMutablePackageInfo(application.packageName)
    val metaData = info.applicationInfo!!.metaData
    val push = metaData.getString("ai.xnotify.flutter.push.environment")!!

    metaData.putString("ai.xnotify.flutter.events.environment", "other")
    val error = assertThrows(FlutterError::class.java) { plugin.initialize("p", null, options) }
    assertEquals("environment_mismatch", error.code)
    assertTrue(error.message!!, push in error.message!! && "other" in error.message!!)
  }

  @Test
  fun `starting needs a screen`() {
    val error = assertThrows(FlutterError::class.java) { plugin.initialize("p", "e", options) }
    assertEquals("no_activity", error.code)
  }
}
