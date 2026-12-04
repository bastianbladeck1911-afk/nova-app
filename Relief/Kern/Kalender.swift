import EventKit
import Foundation

/// Termine und Erinnerungen liegen in Apple Kalender und Erinnerungen – dort zeigen Uhr, iPhone und Siri sie von selbst.
/// Nova liest den heutigen Tag und trägt ein, worum du bittest.
@MainActor
final class Kalender {
    static let shared = Kalender()
    private let ablage = EKEventStore()
    private(set) var darfTermine = false
    private(set) var darfErinnerungen = false

    /// Fragt beim ersten Mal um Erlaubnis. Ohne Erlaubnis bleibt die jeweilige Liste leer.
    func bitte() async {
        darfTermine = (try? await ablage.requestFullAccessToEvents()) ?? false
        darfErinnerungen = (try? await ablage.requestFullAccessToReminders()) ?? false
    }

    func termineHeute(jetzt: Date = Date()) -> [Termin] {
        guard darfTermine else { return [] }
        let k = Calendar.current
        let anfang = k.startOfDay(for: jetzt)
        guard let ende = k.date(byAdding: .day, value: 1, to: anfang) else { return [] }
        return ablage.events(matching: ablage.predicateForEvents(withStart: anfang, end: ende, calendars: nil))
            .filter { !$0.isAllDay }
            .sorted { $0.startDate < $1.startDate }
            .map { e in
                let von = k.dateComponents([.hour, .minute], from: max(e.startDate, anfang))
                let bis = e.endDate >= ende ? 24 * 60 : (k.component(.hour, from: e.endDate) * 60 + k.component(.minute, from: e.endDate))
                return Termin(von: (von.hour ?? 0) * 60 + (von.minute ?? 0), bis: bis, titel: e.title ?? "Termin", ort: e.location ?? "")
            }
    }

    func erinnerungenOffen() async -> [Erinnerung] {
        guard darfErinnerungen else { return [] }
        let k = Calendar.current
        let bisMorgen = k.date(byAdding: .day, value: 1, to: k.startOfDay(for: Date()))
        let suche = ablage.predicateForIncompleteReminders(withDueDateStarting: nil, ending: bisMorgen, calendars: nil)
        let gefunden: [(String, String, Date?)] = await withCheckedContinuation { c in
            ablage.fetchReminders(matching: suche) { liste in
                c.resume(returning: (liste ?? []).map { r in
                    (r.calendarItemIdentifier, r.title ?? "Erinnerung", r.dueDateComponents.flatMap { Calendar.current.date(from: $0) })
                })
            }
        }
        return gefunden.sorted { ($0.2 ?? .distantFuture) < ($1.2 ?? .distantFuture) }.prefix(8).map { e in
            var bis = ""
            if let d = e.2 {
                let t = k.dateComponents([.hour, .minute], from: d)
                if d < k.startOfDay(for: Date()) { bis = "überfällig" }
                else if (t.hour ?? 0) + (t.minute ?? 0) > 0 { bis = "bis " + uhrzeit((t.hour ?? 0) * 60 + (t.minute ?? 0)) }
            }
            return Erinnerung(id: e.0, titel: e.1, bis: bis)
        }
    }

    /// Für den Überblick auf dem Nova-Server: Termine von heute und morgen, offene fällige Erinnerungen.
    /// Ohne Erlaubnis fehlt der Eintrag ganz – dann behauptet Nova nicht, es gäbe nichts.
    func fuerNova(jetzt: Date = Date()) async -> [String: Any] {
        var aus: [String: Any] = [:]
        let k = Calendar.current
        let anfang = k.startOfDay(for: jetzt)
        guard let ende = k.date(byAdding: .day, value: 2, to: anfang) else { return aus }
        let format = ISO8601DateFormatter()
        format.timeZone = .current
        if darfTermine {
            aus["termine"] = ablage.events(matching: ablage.predicateForEvents(withStart: anfang, end: ende, calendars: nil))
                .sorted { $0.startDate < $1.startDate }.prefix(40)
                .map { e -> [String: Any] in
                    ["id": e.eventIdentifier ?? "", "titel": e.title ?? "Termin", "beginn": format.string(from: e.startDate),
                     "ende": format.string(from: e.endDate), "ganztags": e.isAllDay, "ort": e.location ?? "", "kalender": e.calendar?.title ?? ""]
                }
        }
        if darfErinnerungen {
            let suche = ablage.predicateForIncompleteReminders(withDueDateStarting: nil, ending: ende, calendars: nil)
            let liste: [[String]] = await withCheckedContinuation { c in
                ablage.fetchReminders(matching: suche) { gefunden in
                    c.resume(returning: (gefunden ?? []).prefix(40).map { r in
                        let faellig = r.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
                        return [r.calendarItemIdentifier, r.title ?? "Erinnerung", faellig.map { format.string(from: $0) } ?? "", r.calendar?.title ?? ""]
                    })
                }
            }
            aus["erinnerungen"] = liste.map { ["id": $0[0], "titel": $0[1], "faellig": $0[2], "liste": $0[3]] }
        }
        return aus
    }

    func hakeAb(_ id: String, erledigt: Bool) {
        guard darfErinnerungen, let r = ablage.calendarItem(withIdentifier: id) as? EKReminder else { return }
        r.isCompleted = erledigt
        try? ablage.save(r, commit: true)
    }

    /// Trägt einen Termin ein. Gibt false zurück, wenn die Erlaubnis fehlt oder der Kalender es ablehnt.
    func legeTerminAn(titel: String, von: Date, bis: Date?) -> Bool {
        guard darfTermine, let ziel = ablage.defaultCalendarForNewEvents else { return false }
        let e = EKEvent(eventStore: ablage)
        e.title = titel
        e.startDate = von
        e.endDate = bis ?? von.addingTimeInterval(3600)
        e.calendar = ziel
        e.addAlarm(EKAlarm(relativeOffset: -30 * 60))
        return (try? ablage.save(e, span: .thisEvent, commit: true)) != nil
    }

    func legeErinnerungAn(titel: String, wann: Date?) -> Bool {
        guard darfErinnerungen, let ziel = ablage.defaultCalendarForNewReminders() else { return false }
        let r = EKReminder(eventStore: ablage)
        r.title = titel
        r.calendar = ziel
        if let wann {
            r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: wann)
            r.addAlarm(EKAlarm(absoluteDate: wann))
        }
        return (try? ablage.save(r, commit: true)) != nil
    }
}
