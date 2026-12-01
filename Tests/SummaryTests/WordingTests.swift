import Attribution
import Companies
import Foundation
import Summary
import Testing
import TestSupport

// the sentences come from Resources/wording.toml (owner, 2026-11-24). these tests pin the approved strings,
// check the file against the code's schema, and lint every sentence and label the code can produce

private func containsWord(_ text: String, _ phrase: String) -> Bool {
    let pattern = "\\b" + NSRegularExpression.escapedPattern(for: phrase) + "\\b"
    let regex = try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
}


/// every sentence the code can produce over a grid of inputs, plus every fixed text. the screen's bullets are labels,
/// checked in `labels()`
private func sentences() -> [String] {
    var out: [String] = []
    for (n, d) in [(0, 100), (55, 100), (77, 100), (100, 100), (0, 0)] {
        for reason in CaptureRestReason.allCases {
            if let s = SummaryText.captureRestDetail(coverage: CoverageRatio(numerator: n, denominator: d), reason: reason) { out.append(s) }
        }
    }
    for n in [0, 1, 2] { if let s = SummaryText.noProcessSentence(n) { out.append(s) } }
    out += [SummaryText.possibleExplanation, SummaryText.systemDescription, SummaryText.appleAppsDescription]
    out += Glossary.terms.map(\.text) + Glossary.howToRead
    return out
}

/// labels: not sentences, so they need no full stop
private func labels() -> [String] {
    var out = [SummaryText.appleAppsBreakdownHeading] + Glossary.terms.map(\.term)
    out.append(SummaryText.companyRow(parent: "AdCo Holdings", categories: [.advertising], isOwnCompany: false))
    out.append(SummaryText.companyRow(parent: "Zappy Inc", categories: [], isOwnCompany: true))
    out.append(SummaryText.seenIn(captures: true, report: true))
    out.append(SummaryText.brandText(brand: "YouTube", parent: "Alphabet") ?? "")
    return out
}

@Test func wordingFileLoadsAndMatchesTheSchema() throws {
    let file = try Wording.loadBundled()
    let keys = Set(file.entries.keys), wanted = Set(SummaryText.schema.keys)
    #expect(keys.subtracting(wanted).isEmpty, "keys in the file the code never uses: \(keys.subtracting(wanted).sorted())")
    #expect(wanted.subtracting(keys).isEmpty, "keys the code needs that the file lacks: \(wanted.subtracting(keys).sorted())")
    for (key, text) in file.entries {
        let extra = Wording.placeholders(in: text).subtracting(SummaryText.schema[key] ?? [])
        #expect(extra.isEmpty, "\(key) has placeholders the code never fills: \(extra.sorted())")
    }
    #expect(!Wording.bundled.entries.isEmpty)
}

@Test func wordingParserIsStrict() throws {
    let ok = try Wording(parsing: "# comment\n\n a.b = \"say \\\"hi\\\" \\\\ there\" \n")
    #expect(ok.entries == ["a.b": "say \"hi\" \\ there"])
    #expect(throws: WordingError.badLine(line: 1)) { try Wording(parsing: "a.b \"x\"") }
    #expect(throws: WordingError.badLine(line: 1)) { try Wording(parsing: "a.b = x") }
    #expect(throws: WordingError.badLine(line: 1)) { try Wording(parsing: "a.b = \"x\"y\"") }
    #expect(throws: WordingError.badEscape(line: 1)) { try Wording(parsing: "a.b = \"x\\n\"") }
    #expect(throws: WordingError.duplicateKey(line: 2)) { try Wording(parsing: "a = \"x\"\na = \"y\"") }
    #expect(ok.text("missing") == "[missing]")
    #expect(Wording.placeholders(in: "{a} and {b} or {a}") == ["a", "b"])
}

@Test func wordingOtherStringsExact() {
    #expect(SummaryText.companyRow(parent: "AdCo Holdings", categories: [.advertising, .analytics], isOwnCompany: false) == "AdCo Holdings · Advertising, Analytics")
    #expect(SummaryText.companyRow(parent: "Alphabet", categories: [.advertising], isOwnCompany: true) == "Alphabet · the app's own company · Advertising")
    #expect(SummaryText.companyRow(parent: "Zappy Inc", categories: [.unclassified], isOwnCompany: true) == "Zappy Inc · the app's own company")
    #expect(SummaryText.companyRow(parent: "Wexford", categories: [], isOwnCompany: false) == "Wexford")
    #expect(SummaryText.brandText(brand: "YouTube", parent: "Alphabet") == "YouTube (owned by Alphabet)")
    #expect(SummaryText.brandText(brand: "Alphabet", parent: "Alphabet") == nil)
    #expect(SummaryText.seenIn(captures: false, report: true) == "Seen in your App Privacy Report")
    #expect(SummaryText.captureRestDetail(coverage: CoverageRatio(numerator: 77, denominator: 100), reason: .hiddenByApp)
            == "Of the remaining 23.0%, the largest share went to destinations whose names the app kept hidden.")
    #expect(SummaryText.captureRestDetail(coverage: CoverageRatio(numerator: 5, denominator: 5), reason: .hiddenByApp) == nil)
    #expect(SummaryText.noProcessSentence(0) == nil)
    #expect(SummaryText.noProcessSentence(1) == "iOS gave no app information for 1 connection.")
    #expect(SummaryText.noProcessSentence(4) == "iOS gave no app information for 4 connections.")
    #expect(SummaryText.systemDescription == "iOS background services. Apple servers count as its own company.")
}

@Test func wordingLintEverySentence() {
    let all = sentences(), shown = all + labels()
    #expect(all.count > 20)
    for s in shown {
        for phrase in Glossary.bannedPhrases { #expect(!containsWord(s, phrase), "banned \"\(phrase)\": \(s)") }
        for speaker in Glossary.bannedSpeakers { #expect(!containsWord(s, speaker), "speaker \"\(speaker)\": \(s)") }
        #expect(!s.contains("{") && !s.contains("}"), "unfilled placeholder: \(s)")
        #expect(!(s.hasPrefix("[") && s.hasSuffix("]")), "missing key: \(s)")
        #expect(!s.isEmpty)
    }
    for s in all {
        #expect(s.hasSuffix("."), "no full stop: \(s)")
        #expect(!(s.first?.isNumber ?? false), "starts with a number: \(s)")
    }
}

@Test func wordingPercentHasOneDecimalRoundsDownAndClamps() {
    #expect(SummaryText.percentText(2, of: 3) == "66.6")
    #expect(SummaryText.percentText(1, of: 0) == nil)
    #expect(SummaryText.percentText(0, of: 5) == "0.0")
    #expect(SummaryText.percentText(7, of: 5) == "100.0")
    #expect(SummaryText.percentText(1, of: 200) == "0.5")
}

@Test func wordingPeriods() throws {
    let utc = try #require(TimeZone(identifier: "UTC"))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    func day(_ y: Int, _ m: Int, _ d: Int) throws -> Date { try #require(calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))) }
    let now = try day(2026, 12, 10)
    #expect(SummaryText.period(from: try day(2026, 11, 14), to: try day(2026, 11, 14), timeZone: utc, now: now) == "14 November")
    #expect(SummaryText.period(from: try day(2026, 11, 14), to: try day(2026, 11, 21), timeZone: utc, now: now) == "14 to 21 November")
    #expect(SummaryText.period(from: try day(2026, 11, 28), to: try day(2026, 12, 3), timeZone: utc, now: now) == "28 November to 3 December")
    #expect(SummaryText.period(from: try day(2025, 12, 28), to: try day(2026, 1, 3), timeZone: utc, now: now) == "28 December 2025 to 3 January 2026")
    // a period from an earlier year shows its year (review of PR #9)
    #expect(SummaryText.period(from: try day(2025, 11, 14), to: try day(2025, 11, 21), timeZone: utc, now: now) == "14 to 21 November 2025")
}

@Test func wordingGlossaryHasSixTerms() {
    #expect(Glossary.terms.map(\.term) == ["Company", "Advertising or tracking", "The app's own company", "Apple system and Apple apps", "Not traced", "Possible"])
    #expect(Glossary.howToRead.count == 3)
    #expect(Glossary.terms[4].text == "A destination that could not be traced to any company. It stays in the count, so the numbers never look more complete than they are.")
}

@Test func wordingMainRestReasonUsesTheLargestCause() throws {
    // the 3.1 scenario's Zappy: hidden 700, started before 600, not identified 600, hinted 400
    let curated = try CuratedList(parsing: SummaryCorpus.curatedTSV)
    let trackers = try TrackerList(parsing: SummaryCorpus.trackerTSV,
        categories: try TrackerCategoryMap(parsing: SummaryCorpus.trackerCategoriesTSV),
        aliases: try TrackerOwnerAliases(parsing: SummaryCorpus.trackerAliasesTSV))
    let flows = SummaryCorpus.flows()
    let s = SummaryBuilder.build(flows: flows, index: HostnameIndex(SummaryCorpus.observations(), flows: flows),
        classifier: CompanyClassifier(curated: curated, trackers: trackers), apps: try AppTable(parsing: SummaryCorpus.appsTSV))
    let zappy = try #require(s.apps.first { $0.key == SummaryCorpus.Expected.Zappy.key })
    #expect(SummaryText.mainRestReason(summary: zappy) == .hiddenByApp)
    #expect(SummaryText.mainRestReason(summary: try #require(s.apps.first { $0.name == "Bobber" })) == .unknownDestination)
}

@Test func wordingNamesAreNeverSearchedForPlaceholders() {
    // review of PR #9: a filled-in value like an app named "{count} Timer" is never searched for placeholders
    #expect(Wording(entries: ["k": "{a} then {b}"]).text("k", ["a": "{b}", "b": "x"]) == "{b} then x")
}

@Test func wordingFileWithAByteOrderMarkLoads() throws {
    #expect(try Wording(parsing: "\u{FEFF}# comment\na = \"x\"\n").entries == ["a": "x"])
}

