import Attribution
import Companies
import Foundation

/// the largest cause of the part of an app's captured traffic that could not be traced, in tie-break order.
/// shown only behind the (i) icon (owner, 2026-11-24)
public enum CaptureRestReason: String, CaseIterable, Sendable {
    case hiddenByApp, startedBeforeCapture, noName, unknownDestination, possibleOnly
}

/// the summary's words. they live in Resources/wording.toml (`Wording`); this code only chooses which line
/// applies and fills in numbers and names. no speaker ever appears (owner, 2026-11-24)
public enum SummaryText {
    private static var w: Wording { Wording.bundled }

    // MARK: helpers

    /// tenths of a percent, rounded down, so a percent never overstates. nil when there is nothing to divide by
    public static func permille(_ numerator: Int, of denominator: Int) -> Int? {
        guard denominator > 0 else { return nil }
        return min(max(numerator, 0), denominator) * 1000 / denominator
    }

    /// the percent with one decimal (owner, 2026-11-24): "77.3", "0.5", "100.0"
    public static func percentText(_ numerator: Int, of denominator: Int) -> String? {
        permille(numerator, of: denominator).map(tenths)
    }

    static func tenths(_ value: Int) -> String { "\(value / 10).\(value % 10)" }

    /// the year is shown when the two dates are in different years, or not in the current year (`now`)
    public static func period(from start: Date, to end: Date, timeZone: TimeZone, now: Date = Date()) -> String {
        func format(_ pattern: String, _ date: Date) -> String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = timeZone
            f.dateFormat = pattern
            return f.string(from: date)
        }
        let (d1, m1, y1) = (format("d", start), format("MMMM", start), format("yyyy", start))
        let (d2, m2, y2) = (format("d", end), format("MMMM", end), format("yyyy", end))
        if y1 != y2 { return "\(d1) \(m1) \(y1) to \(d2) \(m2) \(y2)" }
        let year = y2 == format("yyyy", now) ? "" : " \(y2)"
        if m1 != m2 { return "\(d1) \(m1) to \(d2) \(m2)\(year)" }
        if d1 != d2 { return "\(d1) to \(d2) \(m1)\(year)" }
        return "\(d1) \(m1)\(year)"
    }

    private static func plural(_ base: String, _ n: Int) -> String { base + (n == 1 ? ".one" : ".other") }

    // MARK: company rows

    /// the own company keeps its categories, so the advertising or tracking count always has a row to point to
    public static func companyRow(parent: String, categories: [CompanyCategory], isOwnCompany: Bool) -> String {
        let labels = categories.filter { $0 != .unclassified }.map(\.label).joined(separator: ", ")
        let values = ["parent": parent, "categories": labels]
        if isOwnCompany { return w.text(labels.isEmpty ? "company.row.own" : "company.row.own.categories", values) }
        return w.text(labels.isEmpty ? "company.row.plain" : "company.row", values)
    }

    public static func brandText(brand: String, parent: String) -> String? {
        brand == parent ? nil : w.text("company.brand", ["brand": brand, "parent": parent])
    }

    public static func seenIn(captures: Bool, report: Bool) -> String {
        precondition(captures || report, "a company is seen in at least one source")
        return w.text(captures && report ? "seen.both" : captures ? "seen.captures" : "seen.report")
    }

    // MARK: possible

    public static var possibleExplanation: String { w.text("possible.explanation") }

    // MARK: how much could be traced

    /// the reason with the most bytes; ties go to the earlier case; nil when nothing is left over
    public static func mainRestReason(summary: CaptureAppSummary) -> CaptureRestReason? {
        let bytes: [(CaptureRestReason, Int)] = [
            (.hiddenByApp, summary.unseen[.echHidden]?.bytes ?? 0),
            (.startedBeforeCapture, summary.unseen[.startedBeforeCapture]?.bytes ?? 0),
            (.noName, (summary.unseen[.noHandshakeUDP]?.bytes ?? 0) + (summary.unseen[.noDNSMatch]?.bytes ?? 0)),
            (.unknownDestination, summary.notIdentified.bytes),
            (.possibleOnly, summary.hinted.bytes),
        ]
        var best: (CaptureRestReason, Int)?
        for entry in bytes where entry.1 > 0 && entry.1 > (best?.1 ?? 0) { best = entry }
        return best?.0
    }

    /// the (i) text: the largest cause of the rest. nil when everything was traced or there is no cause
    public static func captureRestDetail(coverage: CoverageRatio, reason: CaptureRestReason?) -> String? {
        guard let reason, let p = permille(coverage.numerator, of: coverage.denominator), coverage.numerator < coverage.denominator else { return nil }
        return w.text("coverage.reason.\(reason.rawValue)", ["percent": tenths(1000 - p)])
    }

    // MARK: special entries

    public static var systemDescription: String { w.text("special.system") }
    public static var appleAppsDescription: String { w.text("special.apple") }
    public static var appleAppsBreakdownHeading: String { w.text("special.apple.breakdown") }

    public static func noProcessSentence(_ n: Int) -> String? {
        n == 0 ? nil : w.text(plural("noprocess", n), ["count": String(n)])
    }

    // MARK: the file's schema

    /// every key the code uses and the placeholders it may contain. a test checks the file against it both ways
    public static let schema: [String: Set<String>] = {
        var s: [String: Set<String>] = [
            "count.app.one": [], "count.app.other": ["count"], "count.company.one": [], "count.company.other": ["count"],
            "company.row": ["parent", "categories"], "company.row.plain": ["parent"], "company.row.own": ["parent"],
            "company.row.own.categories": ["parent", "categories"], "company.brand": ["brand", "parent"],
            "seen.both": [], "seen.captures": [], "seen.report": [],
            "possible.explanation": [],
            "special.system": [], "special.apple": [], "special.apple.breakdown": [],
            "noprocess.one": [], "noprocess.other": ["count"], 
            "howto.1": [], "howto.2": [], "howto.3": [], "howto.heading": [],
            "list.row": ["companies", "tracking"], "list.tracking.none": [], "list.tracking.one": [],
            "list.tracking.other": ["count"], "list.untraced.one": [], "list.untraced.other": ["count"],
            "list.nothing": [], "empty.state": [],
            "overview.bullet.companies.none": ["companies"], "overview.bullet.companies.one": ["companies"],
            "overview.bullet.companies.other": ["companies", "count"], "overview.bullet.untraced.none": [],
            "overview.bullet.untraced.one": [], "overview.bullet.untraced.other": ["count"],
            "overview.bullet.captures": ["period"], "overview.bullet.report": ["period"],
            "detail.heading.tracking": [], "detail.heading.other": [], "detail.heading.untraced": [], "detail.heading.traced": [],
            "detail.untraced.none": [], "detail.untraced.one": [], "detail.untraced.other": ["count"],
            "detail.untraced.kind.one": ["kind"], "detail.untraced.kind.other": ["kind", "count"],
            "detail.untraced.withkinds": ["destinations", "kinds"],
            "detail.traced.captures": ["percent"], "detail.traced.captures.all": [],
            "detail.traced.report": ["identified", "total"], "detail.traced.report.single": ["identified"],
            "detail.traced.report.help": [], "detail.possible": ["names"],
            "rating.grade.none": ["grade"], "rating.grade.one": ["grade"], "rating.grade.other": ["grade", "count"],
            "rating.notenough": ["percent"],
            "toggle.dataAmounts": [], "data.share": ["percent"], "data.share.small": [],
            "tips.heading": [], "tip.backgroundRefresh": [], "tip.tracking": [], "tips.checked.ios": [], "tips.checked.date": [],
        ]
        for reason in CaptureRestReason.allCases { s["coverage.reason.\(reason.rawValue)"] = ["percent"] }
        for category in CompanyCategory.allCases where category != .unclassified {
            s["kind.\(category.rawValue).one"] = []
            s["kind.\(category.rawValue).other"] = []
        }
        for n in 1...Glossary.termCount {
            s["glossary.\(n).term"] = []
            s["glossary.\(n).text"] = []
        }
        return s
    }()
}
