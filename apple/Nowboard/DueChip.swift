// A task's due date as a small chip ("Today", "Tomorrow", "Wed", "Fri 12 Dec"), drawn the same everywhere: on Suggested
// rows, on Today and Backlog cards and on the Tasks page. The words and how urgent the date is come from NowboardKit
// (`DueDate.label`, tested); this file only draws them, with colours from the theme. A date that has passed is shown in
// red (the red of the category palette; the themes have no separate warning colour).

import NowboardKit
import SwiftUI

struct DueChip: View {
    @Environment(BoardStore.self) private var store
    /// `YYYY-MM-DD`.
    let due: String
    /// On a card with an ink background (the focus card): light chip colours.
    var inverted = false

    var body: some View {
        let theme = store.theme
        // Redrawn every minute, so "Tomorrow" becomes "Today" at midnight without anything else changing.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if let label = DueDate.label(due: due, today: DueDate.today(now: context.date)) {
                let colors = colors(for: label.urgency, theme: theme)
                Text(label.text)
                    .font(theme.font(11, .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(colors.text)
                    .background(colors.fill, in: RoundedRectangle(cornerRadius: theme.radiusSmall))
                    .fixedSize()
                    .help(label.full)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Due \(label.full)")
            }
        }
    }

    private func colors(for urgency: DueDate.Urgency, theme: Theme) -> (text: Color, fill: Color) {
        switch urgency {
        case .overdue:
            return (Palette.red.strong(in: theme), Palette.red.tint(in: theme))
        case .today:
            return inverted ? (theme.ink, theme.bg) : (theme.onAccent, theme.accent)
        case .tomorrow, .soon:
            return inverted ? (theme.bg, theme.bg.opacity(0.2)) : (theme.accent, theme.accent.opacity(0.16))
        case .later:
            return inverted ? (theme.bg, theme.bg.opacity(0.2)) : (theme.ink, theme.ink.opacity(0.08))
        }
    }
}

#if os(macOS)
    import AppKit

    /// The chip as a button: clicking it opens a small date picker next to it (change the date, or remove it).
    struct DueChipButton: View {
        @Environment(BoardStore.self) private var store
        let task: BoardTask
        @State private var picking = false

        var body: some View {
            if let due = task.due {
                Button { picking = true } label: { DueChip(due: due) }
                    .buttonStyle(.pointer)
                    .popover(isPresented: $picking, arrowEdge: .bottom) {
                        DueDatePicker(taskID: task.id) { picking = false }
                            .padding(12)
                            .environment(store)
                    }
            }
        }
    }

    /// A graphical calendar with quick buttons. Picking a day sets it at once; **Remove date** clears it.
    struct DueDatePicker: View {
        @Environment(BoardStore.self) private var store
        let taskID: String
        /// Called when the picker is done (a day was chosen or the date removed).
        var finished: () -> Void
        @State private var chosen = Date()
        /// Ignores the change that setting `chosen` from the task itself would cause.
        @State private var ready = false

        var body: some View {
            let theme = store.theme
            let current = store.task(taskID)?.due
            VStack(alignment: .leading, spacing: 10) {
                DatePicker("Due date", selection: $chosen, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .frame(width: 200)
                HStack(spacing: 8) {
                    quick("Today", offset: 0, theme: theme)
                    quick("Tomorrow", offset: 1, theme: theme)
                    Spacer(minLength: 0)
                    if current != nil {
                        Button("Remove date") { apply(nil) }
                            .buttonStyle(.pointer)
                            .font(theme.font(12, .medium))
                            .foregroundStyle(theme.muted)
                    }
                }
            }
            .onAppear {
                if let due = current, let date = DueDatePicker.date(from: due) { chosen = date }
                // One moment later: setting `chosen` above must not count as the person picking a day.
                Task { @MainActor in ready = true }
            }
            .onChange(of: chosen) { _, new in
                guard ready else { return }
                let day = DueDate.today(now: new, timeZone: .autoupdatingCurrent)
                // Picking the day it already is changes nothing.
                if day != store.task(taskID)?.due { apply(day) }
            }
        }

        private func quick(_ title: String, offset: Int, theme: Theme) -> some View {
            Button(title) {
                apply(DueDate.adding(days: offset, to: DueDate.today()))
            }
            .buttonStyle(.pointer)
            .font(theme.font(12, .semibold))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(theme.well, in: RoundedRectangle(cornerRadius: theme.radiusSmall))
        }

        private func apply(_ due: String?) {
            store.setDue(taskID, to: due)
            finished()
        }

        /// Midday of that day on the device's calendar (midday, so a time zone shift can't move it to another day).
        static func date(from iso: String) -> Date? {
            guard let c = DueDate.components(iso) else { return nil }
            return Calendar.current.date(from: DateComponents(year: c.year, month: c.month, day: c.day, hour: 12))
        }
    }
#endif
