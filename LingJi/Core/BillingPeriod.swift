import Foundation

/// Represents a user-configured monthly bookkeeping cycle.
/// When `startDay == 1`, it matches a standard calendar month (e.g. 2026年11月).
/// When `startDay == 10`, selecting month 11 yields [11月10日 00:00, 12月10日 00:00),
/// displayed as "11月10日 - 12月9日".
struct BillingPeriod {
    let start: Date
    let end: Date
    let startDay: Int

    init(anchorMonth: Date, startDay: Int, calendar: Calendar = .current) {
        let clampedDay = min(28, max(1, startDay))
        self.startDay = clampedDay

        var comps = calendar.dateComponents([.year, .month], from: anchorMonth)
        comps.day = clampedDay
        comps.hour = 0
        comps.minute = 0
        comps.second = 0

        let startDate = calendar.date(from: comps) ?? calendar.startOfDay(for: anchorMonth)
        let endDate = calendar.date(byAdding: .month, value: 1, to: startDate) ?? startDate
        self.start = startDate
        self.end = endDate
    }

    var inclusiveEnd: Date {
        Calendar.current.date(byAdding: .day, value: -1, to: end) ?? start
    }

    func contains(_ date: Date) -> Bool {
        date >= start && date < end
    }

    var title: String {
        let cal = Calendar.current
        if startDay == 1 {
            return start.formatted(.dateTime.year().month(.wide))
        }
        let sComps = cal.dateComponents([.year, .month, .day], from: start)
        let eComps = cal.dateComponents([.year, .month, .day], from: inclusiveEnd)
        guard let sy = sComps.year, let sm = sComps.month, let sd = sComps.day,
              let ey = eComps.year, let em = eComps.month, let ed = eComps.day else {
            return start.formatted(.dateTime.year().month(.wide))
        }
        if sy != ey {
            return "\(sy)年\(sm)月\(sd)日 - \(ey)年\(em)月\(ed)日"
        }
        return "\(sy)年\(sm)月\(sd)日 - \(em)月\(ed)日"
    }

    /// Resolves which `anchorMonth` contains `date` under the given `startDay`.
    static func anchorMonth(containing date: Date, startDay: Int, calendar: Calendar = .current) -> Date {
        let clampedDay = min(28, max(1, startDay))
        let day = calendar.component(.day, from: date)
        if clampedDay > 1 && day < clampedDay {
            return calendar.date(byAdding: .month, value: -1, to: date) ?? date
        }
        return date
    }
}
