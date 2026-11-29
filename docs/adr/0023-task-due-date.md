# 0023. Tasks get an optional due date

- **Date:** 2026-11-29
- **Status:** Accepted

## Context

A person types "remind me, I have to do this next week on Wednesday" into the capture bar. The task should land in Suggested with that day shown, highlighted, and Suggested should show the nearest dates first. The task file format ([task format](../task-format.md)) has no date: only `created` and `done`, both timestamps. Adding a field to the file format is a decision (this repo's rule: format changes update the spec, the fixtures, `tasks.rs` and `NowboardKit` together). The Tauri app is frozen ([ADR 0006](0006-native-swiftui-app.md)) and must not lose a field it doesn't know.

## Decision

1. **A new optional field `due: YYYY-MM-DD`**: a calendar day, no time and no time zone. A value that isn't exactly that shape or isn't a real date (`soon`, `2026-02-30`, `2026-12-03T10:00`) reads as missing. Obsidian reads the unquoted form as a date property, so the field is useful there too.
2. **Who writes it:** a **save never touches `due`** in an existing file, for any writer: a save writes the whole task from memory, memory can be older than the file, and a save that wrote `due` would erase or overwrite a date that Obsidian, an agent or a sync set meanwhile (the review reproduced this on the first version). The SwiftUI app changes the date in its own step (`TaskFolder.setDue`), which re-reads the file and changes only `due`. A new task is written with its date. The Tauri app only reads the field; its page doesn't know about dates and would otherwise send "no date" back. A `due` that doesn't read as a date is left exactly as it is by every writer, so someone's hand-written `due: week 49` is never erased.
3. **The classifier** may add `due` and `due_text` (the words that gave the date) to a task result. The prompt gets today's date, weekday and time zone and the rules for resolving phrases. The model's answer is **checked before use** by a pure function: a real date, today or later, at most two years ahead; anything else means no date. The words are kept in the task's notes (`Due: “next week on Wednesday”`), so nothing the person wrote is only in a field the model could have got wrong. The model gets no say in the title beyond leaving the date words out when it sets the date.
4. **Showing it:** a chip (`Today`, `Tomorrow`, the weekday for the next six days, otherwise weekday, day, month, plus the year when it isn't this year), in theme colours, on Suggested rows, Today and Backlog cards and the Tasks page. A date that has passed is red (the red of the category palette; the themes have no warning colour). Suggested shows dated tasks first, soonest first. The date is changed or removed in a calendar from the card menu on the Mac, or by clicking the chip on a Suggested row.
5. **Not built:** reminders and notifications.

## What we measured

Fourteen made-up phrases (German and English: tomorrow, the day after tomorrow, next week plus a weekday, a bare weekday, day.month, month and day, "in 3 days", a day already past this year, a vague "sometime", and no date), asked through `claude -p` with today fixed to Sunday 2026-11-29 in Europe/Berlin. **All 14 gave the date a careful reader gets** (`fixtures/capture/due-phrases.json`); 3.5 to 7.2 seconds each, about as long as a classification without dates. One run each, synthetic phrases, one afternoon: this shows the prompt works on these, not how often it fails on real captures.

## Alternatives considered

- **A full date-time (`due: 2026-12-02T09:00`):** the person's examples name days, not hours. A time would need a time zone rule and invites reminders. A day is enough, and the field can grow a time later.
- **Reusing `created`/`done`, or putting the date in the title or the body only:** nothing could sort or highlight it, and Obsidian couldn't query it.
- **Letting the model write the date into the task unchecked:** a wrong Wednesday would be shown with confidence. The check, the words in the notes and showing the date as a chip the person can change are the guard.
- **Allowing dates in the past:** a model resolving "Wednesday" to last Wednesday is far likelier than a task made already late, so a past date is dropped. A person who means a past date can set it in the calendar.
- **Letting the Tauri app write dates:** it is frozen; it would need the page to carry the field.

## Consequences

- Old files and old apps are fine: the field is optional, and the Tauri app keeps it.
- The words "Today", "Tomorrow" and "Yesterday" on the chip are English like the rest of the app; the weekday and month names follow the system language and region, so a German Mac shows "Today" next to "Mi., 3. Dez.".
- "Today" for reading a date out of a capture is the day it was typed, so a capture that waited offline still means the day it was written.
- "Overdue" depends on the device's calendar day when drawn. The chip redraws every minute, so "Tomorrow" turns into "Today" at midnight.
- The iPhone app shows the chips and the order but cannot change a date yet (the calendar is in the Mac card menu).
- Phrases the model resolves differently from a person (a bare weekday said on that weekday, "next Monday") will sometimes be one week off. The notes keep the words and the chip can be changed.
- Revisit if people want times, repeats or reminders.
