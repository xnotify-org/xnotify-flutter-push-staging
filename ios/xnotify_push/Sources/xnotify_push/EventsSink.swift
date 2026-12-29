import Foundation
import NotificationSDK

/// Passes what Push reports, such as a tapped push's campaign, to the Events plugin.
///
/// Neither plugin may depend on the other, so this finds Events by its class name and
/// calls it through the Objective-C runtime.
final class EventsSink: PushEventSink {
  private let events: NSObject.Type

  /// Nil in an app without the Events plugin.
  init?() {
    guard let events = NSClassFromString("XNotifyEventsPlugin") as? NSObject.Type,
      events.responds(to: NSSelectorFromString("xnotifyTrack:properties:"))
    else { return nil }
    self.events = events
  }

  func track(_ eventName: String, properties: [String: Any?]) {
    events.perform(
      NSSelectorFromString("xnotifyTrack:properties:"),
      with: eventName, with: Self.objects(properties))
  }

  func saveCampaignId(_ campaignId: String) {
    events.perform(NSSelectorFromString("xnotifySaveCampaignId:"), with: campaignId)
  }

  func clearCampaignId() {
    events.perform(NSSelectorFromString("xnotifyClearCampaignId"))
  }

  func identify(externalId: String?, phone: String?, email: String?, traits: [String: Any?]) {
    var user: [String: Any] = ["traits": Self.objects(traits)]
    user["externalId"] = externalId
    user["phone"] = phone
    user["email"] = email
    events.perform(NSSelectorFromString("xnotifyIdentify:"), with: user)
  }

  func flush() {
    events.perform(NSSelectorFromString("xnotifyFlush"))
  }

  /// Objective-C dictionaries have no nil. The Events plugin turns NSNull back into it.
  private static func objects(_ map: [String: Any?]) -> [String: Any] {
    map.mapValues { $0 ?? NSNull() }
  }
}
