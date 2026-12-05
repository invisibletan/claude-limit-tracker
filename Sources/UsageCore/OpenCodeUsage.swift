import Foundation

/// OpenCode Go plan limits, as returned by the OpenCode CLI's
/// `/api/experimental/usage/limits` endpoint.
///
/// The endpoint is experimental, so parsing is deliberately forgiving: unknown
/// fields are ignored and any window may be absent or null.
public struct OpenCodeLimits: Sendable, Equatable {
    public struct Window: Sendable, Equatable {
        /// 0–100 as reported (not clamped).
        public var usedPercent: Double
        /// True when this window is exhausted.
        public var limited: Bool
        public var resetsAt: Date?

        public init(usedPercent: Double, limited: Bool, resetsAt: Date?) {
            self.usedPercent = usedPercent
            self.limited = limited
            self.resetsAt = resetsAt
        }
    }

    /// e.g. "Personal".
    public var workspaceName: String?
    /// The 5-hour window.
    public var rolling: Window?
    public var weekly: Window?
    public var monthly: Window?

    public init(workspaceName: String?, rolling: Window?, weekly: Window?, monthly: Window?) {
        self.workspaceName = workspaceName
        self.rolling = rolling
        self.weekly = weekly
        self.monthly = monthly
    }

    /// Parses the single JSON object printed by
    /// `opencode api GET /api/experimental/usage/limits`.
    public static func parse(response data: Data) throws -> OpenCodeLimits {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw OpenCodeError.malformedResponse
        }
        guard let rawData = root["data"] else { throw OpenCodeError.noUsageData }
        if rawData is NSNull { throw OpenCodeError.noUsageData }
        guard let payload = rawData as? [String: Any] else { throw OpenCodeError.malformedResponse }

        let workspace = payload["workspace"] as? [String: Any]
        let workspaceName = workspace?["name"] as? String

        // A missing or null `go` object means this sign-in has no Go subscription.
        guard let rawGo = payload["go"] else { throw OpenCodeError.noUsageData }
        if rawGo is NSNull { throw OpenCodeError.noUsageData }
        guard let go = rawGo as? [String: Any] else { throw OpenCodeError.malformedResponse }

        let limits = OpenCodeLimits(
            workspaceName: workspaceName,
            rolling: window(go["rolling"]),
            weekly: window(go["weekly"]),
            monthly: window(go["monthly"])
        )
        guard limits.rolling != nil || limits.weekly != nil || limits.monthly != nil else {
            throw OpenCodeError.noUsageData
        }
        return limits
    }

    private static func window(_ raw: Any?) -> Window? {
        guard let dict = raw as? [String: Any],
              let percent = dict["percent"] as? NSNumber else { return nil }
        var resetsAt: Date?
        if let epoch = (dict["resetsAt"] as? NSNumber)?.doubleValue, epoch > 0 {
            // Unix milliseconds per the endpoint; tolerate seconds too.
            resetsAt = Date(timeIntervalSince1970: epoch > 1e12 ? epoch / 1000 : epoch)
        }
        let limited = (dict["limited"] as? NSNumber)?.boolValue ?? (dict["limited"] as? Bool) ?? false
        return Window(usedPercent: percent.doubleValue, limited: limited, resetsAt: resetsAt)
    }
}

public enum OpenCodeError: Error, Equatable, LocalizedError, Sendable {
    case notInstalled
    case timeout
    case exited(status: Int32, detail: String)
    case malformedResponse
    case noUsageData

    public var errorDescription: String? {
        switch self {
        case .notInstalled:
            return "OpenCode CLI not found — install it from opencode.ai."
        case .timeout:
            return "OpenCode didn't answer in time."
        case .exited(let status, let detail):
            return detail.isEmpty ? "OpenCode exited (\(status))." : "OpenCode exited (\(status)): \(detail)"
        case .malformedResponse:
            return "Unexpected reply from OpenCode."
        case .noUsageData:
            return "OpenCode Go reported no usage data for this sign-in."
        }
    }
}

/// What the panel and menu bar show for OpenCode Go: the rolling (5-hour),
/// weekly and monthly windows mapped onto the 5-hour, weekly and third meter
/// slots, titled by their real meaning.
public struct OpenCodeSnapshot: Sendable {
    public var usage: UsageSnapshot
    /// nil when the rolling window is absent.
    public var sessionTitle: String?
    /// nil when the weekly window is absent.
    public var weeklyTitle: String?
    /// nil when the monthly window is absent.
    public var monthlyTitle: String?
    public var workspaceName: String?
    /// e.g. "5-hour limit reached" when any window is exhausted.
    public var limitReachedText: String?

    public init(
        usage: UsageSnapshot,
        sessionTitle: String?,
        weeklyTitle: String?,
        monthlyTitle: String?,
        workspaceName: String?,
        limitReachedText: String?
    ) {
        self.usage = usage
        self.sessionTitle = sessionTitle
        self.weeklyTitle = weeklyTitle
        self.monthlyTitle = monthlyTitle
        self.workspaceName = workspaceName
        self.limitReachedText = limitReachedText
    }

    public static func build(from limits: OpenCodeLimits, now: Date = Date(), calendar: Calendar = .current) -> OpenCodeSnapshot {
        func meter(_ window: OpenCodeLimits.Window?, windowSeconds: Double) -> Meter {
            guard let window else { return Meter(percent: nil, resetText: "") }
            var pace: Pace?
            if let resetsAt = window.resetsAt {
                pace = Pace.compute(percent: window.usedPercent, resetsAt: resetsAt, windowSeconds: windowSeconds, now: now)
            }
            return Meter(
                percent: min(100, max(0, window.usedPercent)),
                resetText: Format.reset(window.resetsAt, now: now),
                pace: pace
            )
        }

        let monthlySeconds: Double
        if let resetsAt = limits.monthly?.resetsAt {
            monthlySeconds = monthlyWindowSeconds(resetsAt: resetsAt, calendar: calendar)
        } else {
            monthlySeconds = 30 * 86400
        }
        let monthly = limits.monthly.map { meter($0, windowSeconds: monthlySeconds) }

        return OpenCodeSnapshot(
            usage: UsageSnapshot(
                fiveHour: meter(limits.rolling, windowSeconds: UsageWindow.fiveHour.seconds),
                weekly: meter(limits.weekly, windowSeconds: UsageWindow.weekly.seconds),
                tertiary: monthly,
                tertiaryLabel: monthly == nil ? nil : "M:",
                activityLevel: min(1, max(0, (limits.rolling?.usedPercent ?? 0) / 100)),
                updatedAt: now
            ),
            sessionTitle: limits.rolling == nil ? nil : "5-hour limit",
            weeklyTitle: limits.weekly == nil ? nil : "Weekly limit",
            monthlyTitle: limits.monthly == nil ? nil : "Monthly limit",
            workspaceName: limits.workspaceName,
            limitReachedText: reachedText(limits)
        )
    }

    /// The calendar month that ends at `resetsAt` — its start is one month
    /// earlier on the same local-calendar day (28–31 days, DST aware).
    public static func monthlyWindowSeconds(resetsAt: Date, calendar: Calendar = .current) -> Double {
        guard let start = calendar.date(byAdding: .month, value: -1, to: resetsAt) else {
            return 30 * 86400
        }
        return max(1, resetsAt.timeIntervalSince(start))
    }

    private static func reachedText(_ limits: OpenCodeLimits) -> String? {
        var reached: [String] = []
        if limits.rolling?.limited == true { reached.append("5-hour limit") }
        if limits.weekly?.limited == true { reached.append("Weekly limit") }
        if limits.monthly?.limited == true { reached.append("Monthly limit") }
        guard !reached.isEmpty else { return nil }
        let joined: String
        if reached.count == 1 {
            joined = reached[0]
        } else {
            joined = reached.dropLast().joined(separator: ", ") + " and " + (reached.last ?? "")
        }
        return joined + " reached"
    }
}

/// Reads OpenCode Go limits through the locally installed `opencode` CLI.
/// OpenCode owns sign-in and token refresh, so the tracker never touches its
/// credentials.
public enum OpenCodeCLI {
    /// Finds and asks the installed `opencode`.
    public static func fetchLimits(timeout: TimeInterval = 20) async throws -> OpenCodeLimits {
        guard let executable = locate() else { throw OpenCodeError.notInstalled }
        return try await readLimits(executable: executable, timeout: timeout)
    }

    /// The `opencode` binary: PATH first, then the usual install spots — launchd
    /// gives GUI apps only /usr/bin:/bin:/usr/sbin:/sbin.
    public static func locate(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: String = NSHomeDirectory(),
        isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }
    ) -> URL? {
        var dirs = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        dirs += ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.opencode/bin", "\(home)/.local/bin"]
        for dir in dirs where !dir.isEmpty {
            let path = (dir as NSString).appendingPathComponent("opencode")
            if isExecutable(path) { return URL(fileURLWithPath: path) }
        }
        return nil
    }

    /// The child's environment, with a PATH that can run a `#!/usr/bin/env node`
    /// launcher: the binary's own directory first, then Homebrew, then the
    /// inherited PATH.
    public static func childEnvironment(executable: URL, base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = base
        var dirs = [executable.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin"]
        dirs += (base["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin").split(separator: ":").map(String.init)
        var seen = Set<String>()
        env["PATH"] = dirs.filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: ":")
        return env
    }

    /// Runs `<executable> api GET /api/experimental/usage/limits`. Blocking work
    /// stays on a GCD thread, off the Swift concurrency pool.
    public static func readLimits(executable: URL, timeout: TimeInterval = 20) async throws -> OpenCodeLimits {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(with: Result { try run(executable: executable, timeout: timeout) })
            }
        }
    }

    private static func run(executable: URL, timeout: TimeInterval) throws -> OpenCodeLimits {
        let process = Process()
        process.executableURL = executable
        process.arguments = ["api", "GET", "/api/experimental/usage/limits"]
        process.environment = childEnvironment(executable: executable)
        process.standardInput = FileHandle.nullDevice
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors

        let collector = OutputCollector()
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                collector.outputClosed()
            } else {
                collector.receiveOutput(data)
            }
        }
        errors.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                collector.errorsClosed()
            } else {
                collector.receiveErrors(data)
            }
        }
        defer {
            output.fileHandleForReading.readabilityHandler = nil
            errors.fileHandleForReading.readabilityHandler = nil
        }
        do {
            try process.run()
        } catch {
            throw OpenCodeError.exited(status: -1, detail: error.localizedDescription)
        }
        defer {
            if process.isRunning { process.terminate() }
        }

        guard collector.wait(timeout: timeout) else {
            process.terminate()
            _ = waitForExit(process, within: 1)
            throw OpenCodeError.timeout
        }
        guard let status = waitForExit(process, within: 2) else {
            throw OpenCodeError.exited(status: -1, detail: collector.errorText)
        }
        if status != 0 {
            throw OpenCodeError.exited(status: status, detail: collector.errorText)
        }
        return try OpenCodeLimits.parse(response: collector.output)
    }

    private static func waitForExit(_ process: Process, within seconds: TimeInterval) -> Int32? {
        let deadline = Date().addingTimeInterval(seconds)
        while process.isRunning, Date() < deadline { usleep(20_000) }
        return process.isRunning ? nil : process.terminationStatus
    }

    /// Collects both pipes; the call is complete once both reach EOF.
    /// Thread-safe because the pipes' readability handlers run on their own
    /// queues.
    private final class OutputCollector: @unchecked Sendable {
        private let lock = NSLock()
        private let done = DispatchSemaphore(value: 0)
        private var out = Data()
        private var err = Data()
        private var outClosed = false
        private var errClosed = false
        private var finished = false
        private let limit = 1_048_576

        func receiveOutput(_ data: Data) {
            lock.lock(); defer { lock.unlock() }
            guard out.count < limit else { return }
            out.append(data)
        }

        func receiveErrors(_ data: Data) {
            lock.lock(); defer { lock.unlock() }
            guard err.count < limit else { return }
            err.append(data)
        }

        func outputClosed() {
            lock.lock(); defer { lock.unlock() }
            guard !outClosed else { return }
            outClosed = true
            finishIfCompleteLocked()
        }

        func errorsClosed() {
            lock.lock(); defer { lock.unlock() }
            guard !errClosed else { return }
            errClosed = true
            finishIfCompleteLocked()
        }

        private func finishIfCompleteLocked() {
            guard outClosed, errClosed, !finished else { return }
            finished = true
            done.signal()
        }

        /// True when both pipes closed before the timeout.
        func wait(timeout: TimeInterval) -> Bool {
            done.wait(timeout: .now() + timeout) == .success
        }

        var output: Data {
            lock.lock(); defer { lock.unlock() }
            return out
        }

        /// The last few lines of stderr, enough to say why the CLI died.
        var errorText: String {
            lock.lock(); defer { lock.unlock() }
            let text = String(decoding: err, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.split(separator: "\n").suffix(3).joined(separator: " · ")
        }
    }
}
