import AppKit
import SwiftUI

struct ClockPopupView: View {
    @ObservedObject var calendarService: CalendarService
    let worldClocks: [WorldClockConfig]
    let onOpenNotifications: () -> Void
    let onClose: () -> Void

    @State private var displayedMonthOffset = 0

    private let now = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            PopupRowButton(title: "Notifications", systemImage: "bell.fill") {
                onClose()
                onOpenNotifications()
            }

            PopupDivider()

            // Month header with prev/next arrows
            HStack {
                Text(monthTitle)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
                Spacer()
                Button { displayedMonthOffset -= 1 } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)

                if displayedMonthOffset != 0 {
                    Button { displayedMonthOffset = 0 } label: {
                        Text("Today")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button { displayedMonthOffset += 1 } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.top, 2)

            // Calendar grid (Monday first)
            CalendarGridView(monthOffset: displayedMonthOffset)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)

            PopupDivider()

            PopupSectionHeader(title: "TODAY")
            if !calendarService.hasAccess {
                PopupRowButton(title: "Allow Calendar access…", systemImage: "calendar") {
                    calendarService.requestAccess()
                }
            } else if calendarService.todayEvents.isEmpty {
                Text("No more events today")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
            } else {
                ForEach(calendarService.todayEvents) { event in
                    PopupRowButton(title: event.title, trailingText: event.timeLabel) {
                        onClose()
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
                    }
                }
            }

            if !worldClocks.isEmpty {
                PopupDivider()
                PopupSectionHeader(title: "WORLD CLOCKS")
                ForEach(worldClocks) { clock in
                    HStack {
                        Text(worldClockLabel(for: clock))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.88))
                        Spacer()
                        Text(worldClockTime(for: clock))
                            .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                }
            }

            PopupDivider()

            PopupRowButton(title: "Open Calendar", systemImage: "calendar") {
                onClose()
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
            }
            PopupRowButton(title: "Date & Time Settings…", systemImage: "gearshape") {
                onClose()
                if let url = URL(string: "x-apple.systempreferences:com.apple.Date-Time-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .frame(width: 266)
    }

    private var targetMonthDate: Date {
        Calendar.current.date(byAdding: .month, value: displayedMonthOffset, to: now) ?? now
    }

    private var monthTitle: String {
        let fmt = DateFormatter()
        fmt.dateFormat = displayedMonthOffset == 0 ? "EEEE d MMMM yyyy" : "MMMM yyyy"
        return fmt.string(from: targetMonthDate)
    }

    private func worldClockTime(for clock: WorldClockConfig) -> String {
        let fmt = DateFormatter()
        fmt.timeZone = TimeZone(identifier: clock.timeZone) ?? .gmt
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: now)
    }

    private func worldClockLabel(for clock: WorldClockConfig) -> String {
        let localFmt = DateFormatter()
        localFmt.dateFormat = "EEE"
        let zoneFmt = DateFormatter()
        zoneFmt.timeZone = TimeZone(identifier: clock.timeZone) ?? .gmt
        zoneFmt.dateFormat = "EEE"
        let zoneDay = zoneFmt.string(from: now)
        if zoneDay != localFmt.string(from: now) {
            return "\(clock.label) · \(zoneDay)"
        }
        return clock.label
    }
}

private struct CalendarGridView: View {
    let monthOffset: Int

    private let headers = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

    var body: some View {
        let cal = mondayCalendar()
        let today = Date()
        let baseMonth = cal.date(byAdding: .month, value: monthOffset, to: today) ?? today
        let comps = cal.dateComponents([.year, .month], from: baseMonth)
        let firstOfMonth = cal.date(from: comps) ?? today
        let daysInMonth = cal.range(of: .day, in: .month, for: firstOfMonth)?.count ?? 30
        // Weekday with Monday = 0 ... Sunday = 6
        let rawWeekday = cal.component(.weekday, from: firstOfMonth)
        let leadingBlanks = (rawWeekday + 5) % 7
        let todayComps = cal.dateComponents([.year, .month, .day], from: today)

        let cells: [Int?] = Array(repeating: nil, count: leadingBlanks) + (1...daysInMonth).map { Optional($0) }
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

        VStack(spacing: 4) {
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(headers, id: \.self) { h in
                    Text(h)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.45))
                        .frame(height: 18)
                }
            }
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day {
                        let isToday = (comps.year == todayComps.year && comps.month == todayComps.month && day == todayComps.day)
                        Text("\(day)")
                            .font(.system(size: 11.5, weight: isToday ? .bold : .regular).monospacedDigit())
                            .foregroundStyle(isToday ? .white : .white.opacity(0.86))
                            .frame(width: 26, height: 22)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isToday ? Color(red: 0.48, green: 0.64, blue: 0.97) : Color.clear)
                            )
                    } else {
                        Color.clear.frame(height: 22)
                    }
                }
            }
        }
    }

    private func mondayCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        return cal
    }
}
