@preconcurrency import EventKit
import Foundation

struct CalendarEventItem: Identifiable, Equatable {
    let id: String
    let timeLabel: String
    let title: String
}

@MainActor
final class CalendarService: ObservableObject {
    @Published private(set) var hasAccess: Bool = false
    @Published private(set) var todayEvents: [CalendarEventItem] = []

    private let store = EKEventStore()

    init() {
        refresh()
    }

    func refresh() {
        let status = EKEventStore.authorizationStatus(for: .event)
        hasAccess = (status == .fullAccess)
        guard hasAccess else {
            todayEvents = []
            return
        }

        let cal = Calendar.current
        let now = Date()
        let startOfDay = cal.startOfDay(for: now)
        guard let endOfDay = cal.date(byAdding: .day, value: 1, to: startOfDay) else { return }

        let predicate = store.predicateForEvents(withStart: startOfDay, end: endOfDay, calendars: nil)
        let events = store.events(matching: predicate)
            .filter { $0.isAllDay || $0.endDate >= now }
            .sorted { $0.startDate < $1.startDate }

        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"

        todayEvents = events.prefix(6).map { event in
            let when = event.isAllDay ? "all-day" : fmt.string(from: event.startDate)
            return CalendarEventItem(
                id: event.eventIdentifier ?? UUID().uuidString,
                timeLabel: when,
                title: event.title ?? "(no title)"
            )
        }
    }

    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] granted, _ in
            Task { @MainActor in
                self?.hasAccess = granted
                self?.refresh()
            }
        }
    }
}
