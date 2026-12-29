import Flutter
import NotificationSDK
import UIKit
import UserNotifications

/// Passes the calls from Dart to the native SDK.
///
/// The Events plugin finds this class by its Objective-C name when both are installed.
@objc(XNotifyPushPlugin)
public final class XNotifyPushPlugin: NSObject, FlutterPlugin, PushHostApi {
  private let dart: PushFlutterApi
  private var sdk: BellIconSDK { BellIconSDK.shared }

  private init(messenger: FlutterBinaryMessenger) {
    dart = PushFlutterApi(binaryMessenger: messenger)
  }

  /// Gets the SDK ready for a push tap that opens the app.
  ///
  /// Call it from the AppDelegate's `application(_:didFinishLaunchingWithOptions:)`,
  /// first. Flutter loads plugins after that, when iOS may already have dropped the tap.
  /// The `setup_ios` command adds this call.
  @MainActor
  public static func applicationWillFinishLaunching() {
    PushSdk.connect()
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = XNotifyPushPlugin(messenger: registrar.messenger())
    PushHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: plugin)
    registrar.addApplicationDelegate(plugin)
    registrar.publish(plugin)
    refreshAppDelegate()
  }

  /// The application may not keep its delegate alive once it has been set again.
  private static var appDelegate: UIApplicationDelegate?

  /// iOS asks an app delegate which methods it has only when it is set. Flutter's says that
  /// it receives background pushes once a plugin does, which is later. So set it again.
  private static func refreshAppDelegate() {
    MainActor.assumeIsolated {
      let application = UIApplication.shared
      appDelegate = application.delegate
      application.delegate = nil
      application.delegate = appDelegate
    }
  }

  public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
    PushHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: nil)
    MainActor.assumeIsolated { PushOutbox.forget(dart) }
  }

  // MARK: Calls from iOS

  public func application(
    _ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    APNsService.shared.setDeviceToken(deviceToken)
  }

  public func application(
    _ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) -> Bool {
    MainActor.assumeIsolated { PushSdk.receive(userInfo, completion: completionHandler) }
  }

  // MARK: Calls from Dart

  func initialize(propertyId: String, eventKey: String?, options: OptionsMessage) throws {
    try checkEnvironments()
    MainActor.assumeIsolated {
      PushSdk.initialize(propertyId: propertyId, eventKey: eventKey, options: options)
    }
  }

  @objc static func xnotifyEnvironment() -> String {
    nativeEnvironment
  }

  /// An app must not mix, for example, staging Push with global Events.
  private func checkEnvironments() throws {
    let selector = NSSelectorFromString("xnotifyEnvironment")
    guard let events = NSClassFromString("XNotifyEventsPlugin") as? NSObject.Type,
      events.responds(to: selector),
      let environment = events.perform(selector)?.takeUnretainedValue() as? String,
      environment != nativeEnvironment
    else { return }
    throw PigeonError(
      code: "environment_mismatch",
      message: "xnotify_push is for \(nativeEnvironment), but xnotify_events is for "
        + "\(environment). Install both from the same environment.",
      details: nil)
  }

  func setListening(stream: PushStream, listening: Bool) throws {
    MainActor.assumeIsolated {
      guard listening else { return PushOutbox.stopListening(stream, dart) }
      PushOutbox.startListening(stream, dart)
      if stream == .unreadCount { PushSdk.sendUnreadCount() }
    }
  }

  /// While the prompt from `initialize` is open, iOS answers this together with it.
  func requestPermission(completion: @escaping (Result<Bool, Error>) -> Void) {
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) {
      granted, _ in
      DispatchQueue.main.async { completion(.success(granted)) }
    }
  }

  func identify(externalId: String?, phone: String?, email: String?, identityToken: String?) throws {
    sdk.identify(
      externalId: externalId, phone: phone, email: email,
      propertyId: MainActor.assumeIsolated { PushSdk.propertyId }, identityToken: identityToken)
  }

  func updateContact(
    phone: String?, email: String?, externalId: String?, identityToken: String?,
    completion: @escaping (Result<Bool, Error>) -> Void
  ) {
    sdk.updateContact(
      phone: phone, email: email, externalId: externalId, identityToken: identityToken
    ) { updated in
      DispatchQueue.main.async { completion(.success(updated)) }
    }
  }

  func logout(completion: @escaping (Result<Bool, Error>) -> Void) {
    sdk.deactivateSubscriber(reason: "user_request") { done in
      DispatchQueue.main.async { completion(.success(done)) }
    }
  }

  func openInbox() throws {
    sdk.openInbox()
  }

  func getUnreadCount() throws -> Int64 {
    MainActor.assumeIsolated { Int64(BellIconSDK.shared.getUnreadCount()) }
  }

  func addTags(tags: [String]) throws {
    sdk.addTags(tags)
  }

  func removeTags(tags: [String]) throws {
    sdk.removeTags(tags)
  }

  func getTags(completion: @escaping (Result<[String], Error>) -> Void) {
    sdk.getTagsResult { result in
      DispatchQueue.main.async {
        switch result {
        case .success(let tags):
          completion(.success(tags))
        case .failure(let error) where "\(error)" == "notIdentified":
          // Before login. Android answers with an empty list there, so iOS does too.
          completion(.success([]))
        case .failure(let error):
          completion(
            .failure(
              PigeonError(
                code: "get_tags_failed", message: error.localizedDescription, details: nil)))
        }
      }
    }
  }

  func setProfile(fields: [String: String]) throws {
    sdk.setProfile(fields)
  }

  func removeProfileKeys(keys: [String]) throws {
    sdk.removeProfileKeys(keys)
  }

  func track(name: String, properties: [String: Any?]) throws {
    sdk.trackInApp(name, properties: Self.withoutNulls(properties))
  }

  func setInAppScreen(name: String?) throws {
    sdk.setInAppScreen(name)
  }

  func setInAppUserProperties(properties: [String: Any?]) throws {
    sdk.setInAppUserProperties(Self.withoutNulls(properties))
  }

  func setTrackingEnabled(enabled: Bool) throws {
    sdk.setTrackingEnabled(enabled)
  }

  /// The SDK blocks here until the data is gone.
  func deleteLocalData(completion: @escaping (Result<Void, Error>) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
      BellIconSDK.shared.deleteLocalData()
      // The login switch may be part of that data. See `PushSdk.initialize`.
      BellIconSDK.shared.setIdentityEnabled(true)
      DispatchQueue.main.async { completion(.success(())) }
    }
  }

  /// The SDK takes no nil values here, so a Dart null means "leave it out".
  private static func withoutNulls(_ map: [String: Any?]) -> [String: Any] {
    map.compactMapValues { $0 is NSNull ? nil : $0 }
  }
}
