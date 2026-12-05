import Foundation
import Testing
@testable import UsageCore

@Suite struct OpenCodeLimitsTests {
    // Shape of `opencode api GET /api/experimental/usage/limits`, with made-up
    // ids and paths. Percentages may be integers or decimals, and reset times
    // are Unix milliseconds.
    private let sample = """
    {"location":{"directory":"/Users/example"},\
    "data":{"workspace":{"id":"org_EXAMPLE","name":"Personal",\
    "usageURL":"https://opencode.ai/console/org_EXAMPLE/activity/overview"},\
    "go":{"rolling":{"percent":74,"limited":false,"resetsAt":1796507770000},\
    "weekly":{"percent":29,"limited":false,"resetsAt":1796601600000},\
    "monthly":{"percent":14,"limited":false,"resetsAt":1799142945000}},\
    "budgets":[]}}
    """

    @Test func parsesTheFullSample() throws {
        let limits = try OpenCodeLimits.parse(response: Data(sample.utf8))
        #expect(limits.workspaceName == "Personal")

        let rolling = try #require(limits.rolling)
        #expect(rolling.usedPercent == 74)
        #expect(!rolling.limited)
        #expect(rolling.resetsAt == Date(timeIntervalSince1970: 1_796_507_770))

        let weekly = try #require(limits.weekly)
        #expect(weekly.usedPercent == 29)
        #expect(weekly.resetsAt == Date(timeIntervalSince1970: 1_796_601_600))

        let monthly = try #require(limits.monthly)
        #expect(monthly.usedPercent == 14)
        #expect(monthly.resetsAt == Date(timeIntervalSince1970: 1_799_142_945))
    }

    @Test func acceptsIntegerAndDecimalPercents() throws {
        let line = #"{"data":{"go":{"rolling":{"percent":12,"limited":false,"resetsAt":1796507770000},"weekly":{"percent":12.5,"limited":false,"resetsAt":1796601600000},"monthly":{"percent":0,"limited":false,"resetsAt":1799142945000}}}}"#
        let limits = try OpenCodeLimits.parse(response: Data(line.utf8))
        #expect(limits.rolling?.usedPercent == 12)
        #expect(limits.weekly?.usedPercent == 12.5)
        #expect(limits.monthly?.usedPercent == 0.0)
    }

    @Test func absentWindowsAreNil() throws {
        let line = #"{"data":{"workspace":{"name":"Personal"},"go":{"rolling":{"percent":7,"limited":false,"resetsAt":1796507770000},"weekly":null}}}"#
        let limits = try OpenCodeLimits.parse(response: Data(line.utf8))
        #expect(limits.rolling?.usedPercent == 7)
        #expect(limits.weekly == nil)
        #expect(limits.monthly == nil)
    }

    @Test func aLoneWeeklyWindowIsKept() throws {
        let line = #"{"data":{"go":{"weekly":{"percent":25,"limited":false,"resetsAt":1796601600000}}}}"#
        let limits = try OpenCodeLimits.parse(response: Data(line.utf8))
        #expect(limits.rolling == nil)
        #expect(limits.weekly?.usedPercent == 25)
        #expect(limits.monthly == nil)
    }

    @Test func windowWithoutPercentIsIgnored() throws {
        let line = #"{"data":{"go":{"rolling":{"percent":7,"limited":false},"weekly":{"limited":true}}}}"#
        let limits = try OpenCodeLimits.parse(response: Data(line.utf8))
        #expect(limits.rolling?.usedPercent == 7)
        #expect(limits.rolling?.resetsAt == nil)
        #expect(limits.weekly == nil)
    }

    @Test func ignoresUnknownFields() throws {
        let line = #"{"data":{"go":{"rolling":{"percent":5,"limited":false,"resetsAt":1796507770000,"extra":{"nested":true}},"futureWindow":{"percent":99}},"budgets":[{"amount":1}],"unknown":"x"},"meta":{"requestId":"req_EXAMPLE"}}"#
        let limits = try OpenCodeLimits.parse(response: Data(line.utf8))
        #expect(limits.rolling?.usedPercent == 5)
        #expect(limits.weekly == nil)
        #expect(limits.monthly == nil)
    }

    @Test func carriesTheLimitedFlag() throws {
        let line = #"{"data":{"go":{"rolling":{"percent":100,"limited":true,"resetsAt":1796507770000},"monthly":{"percent":80}}}}"#
        let limits = try OpenCodeLimits.parse(response: Data(line.utf8))
        #expect(limits.rolling?.limited == true)
        #expect(limits.monthly?.limited == false)
        #expect(limits.weekly == nil)
    }

    @Test func toleratesSecondsResetTimesToo() throws {
        let line = #"{"data":{"go":{"rolling":{"percent":1,"limited":false,"resetsAt":1796507770}}}}"#
        let limits = try OpenCodeLimits.parse(response: Data(line.utf8))
        #expect(limits.rolling?.resetsAt == Date(timeIntervalSince1970: 1_796_507_770))
    }

    @Test func noGoObjectMeansNoUsageData() {
        #expect(throws: OpenCodeError.noUsageData) {
            try OpenCodeLimits.parse(response: Data(#"{"data":{"workspace":{"name":"Personal"},"go":null}}"#.utf8))
        }
        #expect(throws: OpenCodeError.noUsageData) {
            try OpenCodeLimits.parse(response: Data(#"{"data":{"workspace":{"name":"Personal"}}}"#.utf8))
        }
        #expect(throws: OpenCodeError.noUsageData) {
            try OpenCodeLimits.parse(response: Data(#"{"data":{"go":{"rolling":null,"weekly":null,"monthly":null}}}"#.utf8))
        }
        #expect(throws: OpenCodeError.noUsageData) {
            try OpenCodeLimits.parse(response: Data(#"{"data":null}"#.utf8))
        }
    }

    @Test func garbageThrowsMalformed() {
        #expect(throws: OpenCodeError.malformedResponse) {
            try OpenCodeLimits.parse(response: Data("not json".utf8))
        }
        #expect(throws: OpenCodeError.malformedResponse) {
            try OpenCodeLimits.parse(response: Data("[]".utf8))
        }
        #expect(throws: OpenCodeError.malformedResponse) {
            try OpenCodeLimits.parse(response: Data(#"{"data":"nope"}"#.utf8))
        }
        #expect(throws: OpenCodeError.malformedResponse) {
            try OpenCodeLimits.parse(response: Data(#"{"data":{"go":"nope"}}"#.utf8))
        }
    }
}

@Suite struct OpenCodeSnapshotTests {
    private let now = Date(timeIntervalSince1970: 1_796_500_000)

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func window(_ percent: Double, limited: Bool = false, resetsIn seconds: TimeInterval) -> OpenCodeLimits.Window {
        .init(usedPercent: percent, limited: limited, resetsAt: now.addingTimeInterval(seconds))
    }

    @Test func mapsAllThreeWindows() {
        let limits = OpenCodeLimits(
            workspaceName: "Personal",
            rolling: window(50, resetsIn: 2.5 * 3600),
            weekly: window(50, resetsIn: 3.5 * 86400),
            monthly: window(50, resetsIn: 15 * 86400)
        )
        let snap = OpenCodeSnapshot.build(from: limits, now: now, calendar: calendar)
        #expect(snap.sessionTitle == "5-hour limit")
        #expect(snap.weeklyTitle == "Weekly limit")
        #expect(snap.monthlyTitle == "Monthly limit")
        #expect(snap.workspaceName == "Personal")
        #expect(snap.usage.fiveHour.percent == 50)
        #expect(snap.usage.weekly.percent == 50)
        #expect(snap.usage.tertiary?.percent == 50)
        #expect(snap.usage.tertiaryLabel == "M:")
        #expect(snap.usage.fableWeekly == nil)
        #expect(snap.usage.updatedAt == now)
        // Exactly halfway through each fixed-length window → an even burn.
        #expect(snap.usage.fiveHour.pace?.state == .steady)
        #expect(snap.usage.weekly.pace?.state == .steady)
        #expect(snap.usage.fiveHour.resetText == "resets in 2h 30m")
    }

    @Test func missingWindowsHideTheirTitlesAndMeters() {
        let limits = OpenCodeLimits(
            workspaceName: nil,
            rolling: window(40, resetsIn: 3600),
            weekly: nil,
            monthly: nil
        )
        let snap = OpenCodeSnapshot.build(from: limits, now: now, calendar: calendar)
        #expect(snap.sessionTitle == "5-hour limit")
        #expect(snap.weeklyTitle == nil)
        #expect(snap.monthlyTitle == nil)
        #expect(snap.usage.weekly.percent == nil)
        #expect(snap.usage.tertiary == nil)
        #expect(snap.usage.tertiaryLabel == nil)
    }

    @Test func percentsAreClampedAndLimitedWindowsAreNamed() {
        let limits = OpenCodeLimits(
            workspaceName: nil,
            rolling: window(130, limited: true, resetsIn: 600),
            weekly: window(-5, resetsIn: 86400),
            monthly: window(50, limited: true, resetsIn: 15 * 86400)
        )
        let snap = OpenCodeSnapshot.build(from: limits, now: now, calendar: calendar)
        #expect(snap.usage.fiveHour.percent == 100)
        #expect(snap.usage.weekly.percent == 0)
        #expect(snap.limitReachedText == "5-hour limit and Monthly limit reached")
    }

    @Test func monthlyPaceUsesTheCalendarMonthEndingAtReset() throws {
        let resets = Date(timeIntervalSince1970: 1_799_142_945)
        let start = try #require(calendar.date(byAdding: .month, value: -1, to: resets))
        let midpoint = start.addingTimeInterval(resets.timeIntervalSince(start) / 2)
        let seconds = OpenCodeSnapshot.monthlyWindowSeconds(resetsAt: resets, calendar: calendar)
        #expect(seconds > 28.0 * 86400)
        #expect(seconds < 32.0 * 86400)

        let limits = OpenCodeLimits(
            workspaceName: nil,
            rolling: nil,
            weekly: nil,
            monthly: .init(usedPercent: 50, limited: false, resetsAt: resets)
        )
        let snap = OpenCodeSnapshot.build(from: limits, now: midpoint, calendar: calendar)
        #expect(snap.usage.tertiary?.pace?.state == .steady)
    }

    @Test func menuBarEntryCarriesTheTagAndThirdMeter() {
        let limits = OpenCodeLimits(
            workspaceName: nil,
            rolling: window(50, resetsIn: 2.5 * 3600),
            weekly: window(50, resetsIn: 3.5 * 86400),
            monthly: window(14, resetsIn: 15 * 86400)
        )
        let snap = OpenCodeSnapshot.build(from: limits, now: now, calendar: calendar)
        let entry = MenuBarEntry(name: nil, snapshot: snap.usage, tag: "OC",
                                 showsWeekly: snap.weeklyTitle != nil)
        #expect(entry.tag == "OC")
        #expect(entry.showsWeekly)
        #expect(entry.tertiaryPercent == 14)
        #expect(entry.tertiaryLabel == "M:")
    }
}

@Suite struct OpenCodeLocateTests {
    private let home = "/Users/x"

    @Test func usesPATHFirst() {
        let found = OpenCodeCLI.locate(
            environment: ["PATH": "/a:/b"], home: home,
            isExecutable: { $0 == "/b/opencode" || $0 == "/opt/homebrew/bin/opencode" })
        #expect(found?.path == "/b/opencode")
    }

    @Test func fallsBackToHomebrewUnderLaunchdsPATH() {
        let found = OpenCodeCLI.locate(
            environment: ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"], home: home,
            isExecutable: { $0 == "/opt/homebrew/bin/opencode" })
        #expect(found?.path == "/opt/homebrew/bin/opencode")
    }

    @Test func findsTheOpenCodeDirectoryBeforeLocalBin() {
        let found = OpenCodeCLI.locate(
            environment: [:], home: home,
            isExecutable: { $0 == "/Users/x/.opencode/bin/opencode" || $0 == "/Users/x/.local/bin/opencode" })
        #expect(found?.path == "/Users/x/.opencode/bin/opencode")
    }

    @Test func findsUserLevelLocalInstall() {
        let found = OpenCodeCLI.locate(
            environment: [:], home: home,
            isExecutable: { $0 == "/Users/x/.local/bin/opencode" })
        #expect(found?.path == "/Users/x/.local/bin/opencode")
    }

    @Test func nilWhenNotInstalled() {
        #expect(OpenCodeCLI.locate(environment: ["PATH": "/usr/bin"], home: home, isExecutable: { _ in false }) == nil)
    }

    @Test func childPATHCanFindNode() {
        let env = OpenCodeCLI.childEnvironment(
            executable: URL(fileURLWithPath: "/Users/x/.opencode/bin/opencode"),
            base: ["PATH": "/usr/bin:/bin", "HOME": "/Users/x"])
        let dirs = (env["PATH"] ?? "").split(separator: ":").map(String.init)
        #expect(dirs.first == "/Users/x/.opencode/bin")
        #expect(dirs.contains("/opt/homebrew/bin"))
        #expect(dirs.contains("/usr/bin"))
        #expect(Set(dirs).count == dirs.count)
        #expect(env["HOME"] == "/Users/x")
    }
}

@Suite struct OpenCodeCLITests {
    /// A stand-in `opencode` executable that answers the usage command.
    private func fakeOpenCode(_ body: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fake-opencode-\(UUID().uuidString)")
        try ("#!/bin/bash\n" + body + "\n").write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private func responder(json: String) -> String {
        """
        if [ "$1" != "api" ] || [ "$2" != "GET" ] || [ "$3" != "/api/experimental/usage/limits" ]; then
          echo "unexpected args: $*" >&2
          exit 2
        fi
        printf '%s\\n' '\(json)'
        """
    }

    @Test func readsLimitsOverTheCLI() async throws {
        let json = #"{"data":{"workspace":{"name":"Personal"},"go":{"rolling":{"percent":74,"limited":false,"resetsAt":1796507770000},"weekly":null,"monthly":null}}}"#
        let exe = try fakeOpenCode(responder(json: json))
        defer { try? FileManager.default.removeItem(at: exe) }
        let limits = try await OpenCodeCLI.readLimits(executable: exe, timeout: 10)
        #expect(limits.workspaceName == "Personal")
        #expect(limits.rolling?.usedPercent == 74)
        #expect(limits.weekly == nil)
    }

    @Test func malformedOutputThrows() async throws {
        let exe = try fakeOpenCode("printf 'not json\\n'")
        defer { try? FileManager.default.removeItem(at: exe) }
        await #expect(throws: OpenCodeError.malformedResponse) {
            try await OpenCodeCLI.readLimits(executable: exe, timeout: 10)
        }
    }

    @Test func nonZeroExitKeepsStderr() async throws {
        let exe = try fakeOpenCode(#"echo "not signed in" >&2; exit 7"#)
        defer { try? FileManager.default.removeItem(at: exe) }
        await #expect(throws: OpenCodeError.exited(status: 7, detail: "not signed in")) {
            try await OpenCodeCLI.readLimits(executable: exe, timeout: 10)
        }
    }

    @Test func silentCLITimesOutPromptly() async throws {
        let exe = try fakeOpenCode("exec sleep 30")
        defer { try? FileManager.default.removeItem(at: exe) }
        let start = Date()
        await #expect(throws: OpenCodeError.timeout) {
            try await OpenCodeCLI.readLimits(executable: exe, timeout: 0.5)
        }
        #expect(Date().timeIntervalSince(start) < 5)
    }
}
