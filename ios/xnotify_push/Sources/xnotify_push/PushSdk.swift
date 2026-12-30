import NotificationSDK
import UIKit
import UserNotifications

/// The parts of the native SDK that live as long as the app, longer than Flutter.
@MainActor
enum PushSdk {
  private(set) static var propertyId: String?
  private static var isConnected = false
  private static var lastUnread: Int?
  private static var tapped: Set<String> = []
  private static var lookedForTapAt = Date.distantPast
  private static var sdk: BellIconSDK { BellIconSDK.shared }

  /// Connects everything that must be ready before a tap that opened the app arrives.
  static func connect() {
    guard !isConnected else { return }
    isConnected = true

    // Shows no permission prompt.
    APNsService.shared.becomeNotificationDelegate()
    // Android's native SDKs find each other without help.
    sdk.eventSink = EventsSink()

    // The SDK may call these on any thread.
    sdk.onDeepLink = { link, messageId in
      let message = XNotifyDeepLink(link, messageId: messageId)
      Task { @MainActor in
        guard !isRepeatedTap(messageId) else { return }
        PushOutbox.send(.deepLink) { $0.onDeepLink(link: message) { _ in } }
      }
      // Dart can't answer in time whether it opened the link. It always gets it.
      return true
    }
    sdk.onCustomData = { event in
      let message = XNotifyCustomData(event)
      Task { @MainActor in
        PushOutbox.send(.customData) { $0.onCustomData(data: message) { _ in } }
      }
    }
    sdk.onInAppNavigate = { screen in
      guard let screen else { return }
      Task { @MainActor in
        PushOutbox.send(.inAppNavigate) { $0.onInAppNavigate(screen: screen) { _ in } }
      }
    }

    // iOS posts these two in apps with and without scenes.
    observe(UIApplication.didBecomeActiveNotification) { _ in didBecomeActive() }
    observe(UIApplication.didEnterBackgroundNotification) { _ in
      sdk.applicationDidEnterBackground()
    }
    observe(.UPDATE_NOTIFICATION_COUNT) { _ in unreadMayHaveChanged() }
    observe(.didReceiveNewMessage) { _ in unreadMayHaveChanged() }
    // A tapped push without a usable link, when `pushTapDestination` is `app`.
    observe(Notification.Name("XNotifyDefaultScreenReceived")) { info in
      guard let messageId = info["messageId"] as? String, !isRepeatedTap(messageId) else { return }
      PushOutbox.send(.pushTap) { $0.onPushTap(messageId: messageId) { _ in } }
    }
  }

  private static func observe(
    _ name: Notification.Name, _ handler: @escaping @MainActor ([AnyHashable: Any]) -> Void
  ) {
    NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
      let info = note.userInfo ?? [:]
      MainActor.assumeIsolated { handler(info) }
    }
  }

  static func initialize(propertyId: String, eventKey: String?, options: OptionsMessage) {
    connect()  // for an app without the launch call in its AppDelegate
    self.propertyId = propertyId

    // Off by default on iOS. While it is off, no login, tag or profile call reaches the
    // server.
    sdk.setIdentityEnabled(true)
    if let ingestKey = options.ingestKey {
      sdk.setIngestKey(ingestKey)
    }
    if !options.allowedUrlSchemes.isEmpty {
      sdk.setAllowedUrlSchemes(options.allowedUrlSchemes)
    }
    let destination: PushClickDestination
    switch options.pushTapDestination {
    case .inbox: destination = .notificationsView
    case .app: destination = .defaultScreen("app")
    }
    sdk.initializeSDK(
      propertyId: propertyId,
      accentColor: options.accentColor,
      pushClickDestination: destination,
      enableSocket: options.enableSocket,
      enableChannelSettings: options.showChannelSettings,
      pushTray: options.showNotificationsInForeground,
      deepLinkBaseUrl: options.deepLinkBaseUrl,
      showTabs: options.showTabs
    )
    // Asks for notification permission and gets the device token.
    APNsService.shared.configure()
    if let eventKey {
      let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
      sdk.configureInApp(InAppConfig(eventKey: eventKey, appVersion: version ?? ""))
    }
    // Dart starts after iOS has said this.
    if UIApplication.shared.applicationState == .active {
      didBecomeActive()
    }
  }

  private static func didBecomeActive() {
    guard propertyId != nil else { return }
    sdk.applicationDidBecomeActive()
    sdk.checkNotificationStatus()
    // Copies what the notification extension saved into the inbox and unread count.
    APNsService.shared.syncDismissedPushesFromAppGroup()
    unreadMayHaveChanged()
    // Opens a push that was tapped before the SDK could.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
      MainActor.assumeIsolated { lookedForTapAt = Date() }
      APNsService.shared.processPendingPushTapIfReady()
    }
  }

  /// Up to 4.3.10, the native SDK opens a tapped push but still remembers it as unopened, so
  /// it opens it again when `didBecomeActive` looks for such a tap. The same message at any
  /// other time is a real one, for example a second tap in the inbox.
  private static func isRepeatedTap(_ messageId: String?) -> Bool {
    guard let messageId else { return false }
    let isFirst = tapped.insert(messageId).inserted
    return !isFirst && Date().timeIntervalSince(lookedForTapAt) < 2
  }

  // MARK: Pushes

  /// Handles a push that iOS gives to the app itself. Returns false if it isn't ours.
  static func receive(
    _ userInfo: [AnyHashable: Any], completion: @escaping (UIBackgroundFetchResult) -> Void
  ) -> Bool {
    // Changed reminder or in-app rules: the SDK syncs and calls completion itself.
    if sdk.handleResyncPush(userInfo, completion: completion) { return true }

    let messageId = ["messageId", "mkey", "id"].lazy.compactMap { userInfo[$0] as? String }.first
    guard let messageId, userInfo["gcm.message_id"] == nil else { return false }

    UNUserNotificationCenter.current().getNotificationSettings { settings in
      switch settings.authorizationStatus {
      case .authorized, .provisional, .ephemeral:
        APNsService.shared.handlePushPayload(
          userInfo: userInfo,
          launchedFromTap: false,
          showLocalNotification: true,
          showInAppDialog: false
        ) { handled in
          DispatchQueue.main.async { completion(handled ? .newData : .noData) }
        }
      default:
        // Tells XNotify that notifications are off, so the message is reported correctly.
        BellIconSDK.shared.markNotificationPermissionDisabled(messageId: messageId) {
          BellIconSDK.shared.checkNotificationStatus()
          DispatchQueue.main.async { completion(.newData) }
        }
      }
    }
    return true
  }

  // MARK: Unread count

  /// Dart has started to listen, so it needs the count even if it is the same.
  static func sendUnreadCount() {
    lastUnread = nil
    sendUnreadCountIfChanged()
  }

  private static func unreadMayHaveChanged() {
    sendUnreadCountIfChanged()
    // The SDK can announce a message just before it has saved it.
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
      MainActor.assumeIsolated { sendUnreadCountIfChanged() }
    }
  }

  private static func sendUnreadCountIfChanged() {
    guard propertyId != nil, PushOutbox.isListening(.unreadCount) else { return }
    let count = sdk.getUnreadCount()
    guard count != lastUnread else { return }
    lastUnread = count
    PushOutbox.send(.unreadCount) { $0.onUnreadCount(count: Int64(count)) { _ in } }
  }
}

extension XNotifyDeepLink {
  init(_ link: XPushLink, messageId: String?) {
    let type: XNotifyLinkType
    switch link.type {
    case .https: type = .https
    case .http: type = .http
    case .appLink: type = .appLink
    case .slug: type = .slug
    @unknown default: type = .slug
    }
    self.init(
      url: link.raw, type: type, scheme: link.scheme, host: link.host, path: link.path,
      query: link.query, messageId: messageId)
  }
}

extension XNotifyCustomData {
  init(_ event: XNotifyCustomDataEvent) {
    let source: XNotifyCustomDataSource
    switch event.source {
    case .pushTap: source = .pushTap
    case .receivedInApp: source = .receivedInApp
    case .onAppOpen: source = .onAppOpen
    case .inboxTap: source = .inboxTap
    @unknown default: source = .onAppOpen
    }
    self.init(
      json: event.customData, source: source, messageId: event.messageId,
      campaignId: event.campaignId, buttonId: event.buttonId)
  }
}
