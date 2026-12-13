import EventKit
import Foundation

/// Names meetings after the calendar event happening right now, so a new
/// meeting starts as "Design sync" instead of "Meeting".
///
/// Uses Apple's EventKit, which reads the calendars already on your Mac
/// (iCloud, Google, Outlook accounts added in System Settings). Ellie only
/// reads the title of the current event. Off until you turn it on in Settings.
enum CalendarNamer {
    private static let store = EKEventStore()

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "nameFromCalendar") && hasAccess }
        set { UserDefaults.standard.set(newValue, forKey: "nameFromCalendar") }
    }

    static var hasAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    /// Shows the macOS calendar permission prompt. Returns whether it was allowed.
    static func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToEvents()) ?? false
    }

    struct StartingEvent {
        let id: String
        let title: String
        let start: Date
        let end: Date
        /// A Zoom, Meet, Teams or Webex link found in the event, if any.
        let joinURL: URL?
    }

    /// An event starting within the next minute, or that started in the last
    /// two, for the "Join & take notes" card.
    static func startingEvent(at now: Date = .now) -> StartingEvent? {
        guard isEnabled else { return nil }
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-3 * 60),
                                                 end: now.addingTimeInterval(2 * 60), calendars: nil)
        let event = store.events(matching: predicate).first { event in
            !event.isAllDay
                && event.startDate <= now.addingTimeInterval(60)
                && event.startDate >= now.addingTimeInterval(-120)
                && event.endDate > now
        }
        guard let event, let title = event.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            return nil
        }
        // Recurring events share an identifier, so add the start time.
        let id = (event.eventIdentifier ?? title) + "@\(event.startDate.timeIntervalSince1970)"
        return StartingEvent(id: id, title: title, start: event.startDate, end: event.endDate, joinURL: joinURL(in: event))
    }

    /// Video call links usually hide in the event's URL, location or notes.
    static func joinURL(in event: EKEvent) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com"]
        if let url = event.url, hosts.contains(where: { url.host?.hasSuffix($0) == true }) { return url }
        let text = [event.location, event.notes].compactMap { $0 }.joined(separator: " ")
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
        return matches.compactMap(\.url).first { url in hosts.contains { url.host?.hasSuffix($0) == true } }
    }

    /// The title of the event happening now, or starting in the next few
    /// minutes. All-day events (birthdays, holidays) are skipped.
    static func currentEventTitle(at now: Date = .now) -> String? {
        guard isEnabled else { return nil }
        let soon = now.addingTimeInterval(10 * 60)
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-4 * 3600), end: soon, calendars: nil)
        let candidates = store.events(matching: predicate).filter { event in
            !event.isAllDay && event.startDate <= soon && event.endDate > now
        }
        // Prefer the one that started most recently (the meeting you're joining).
        let best = candidates.max { $0.startDate < $1.startDate }
        let title = best?.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (title?.isEmpty ?? true) ? nil : title
    }
}
