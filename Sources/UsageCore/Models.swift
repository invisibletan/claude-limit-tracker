import Foundation

/// One limit meter (5-hour, weekly, or a source-specific third window).
public struct Meter: Sendable {
    /// 0–100, nil when unknown.
    public var percent: Double?
    /// e.g. "resets in 49 min" / "resets Sat 20:00"
    public var resetText: String
    /// How fast this window is being consumed; nil when unknown/too early.
    public var pace: Pace?

    public init(percent: Double?, resetText: String, pace: Pace? = nil) {
        self.percent = percent
        self.resetText = resetText
        self.pace = pace
    }
}

/// What the menu bar shows for one account: name (optional), session (5-hour)
/// percent + pace, and weekly percent + pace.
public struct MenuBarEntry: Sendable, Equatable {
    public var name: String?
    public var sessionPercent: Double?
    public var sessionPace: Pace.State?
    public var weeklyPercent: Double?
    public var weeklyPace: Pace.State?
    public var fableWeeklyPercent: Double?
    public var fableWeeklyPace: Pace.State?
    /// A source-specific third meter beyond the 5-hour and weekly windows
    /// (OpenCode Go's monthly window). Claude and Codex leave this nil.
    public var tertiaryPercent: Double?
    public var tertiaryPace: Pace.State?
    /// Menu bar prefix for `tertiary`, e.g. "M:". Nil when there is no meter.
    public var tertiaryLabel: String?
    /// Last successful fetch is too old — the segment renders dimmed.
    public var isStale: Bool
    /// Fixed segment label drawn regardless of the names toggle ("CX"/"OC").
    public var tag: String?
    /// False when the source has no weekly window — the W: group is skipped
    /// instead of rendering a "W:–%" placeholder.
    public var showsWeekly: Bool
    /// False when the source has no session window — the first group is skipped.
    public var showsSession: Bool

    public init(
        name: String?,
        snapshot: UsageSnapshot?,
        isStale: Bool = false,
        tag: String? = nil,
        showsWeekly: Bool = true,
        showsSession: Bool = true
    ) {
        self.tag = tag
        self.showsWeekly = showsWeekly
        self.showsSession = showsSession
        self.name = name
        self.sessionPercent = snapshot?.fiveHour.percent
        self.sessionPace = snapshot?.fiveHour.pace?.state
        self.weeklyPercent = snapshot?.weekly.percent
        self.weeklyPace = snapshot?.weekly.pace?.state
        self.fableWeeklyPercent = snapshot?.fableWeekly?.percent
        self.fableWeeklyPace = snapshot?.fableWeekly?.pace?.state
        self.tertiaryPercent = snapshot?.tertiary?.percent
        self.tertiaryPace = snapshot?.tertiary?.pace?.state
        self.tertiaryLabel = snapshot?.tertiaryLabel
        self.isStale = isStale
    }
}

/// The full state rendered by the menu bar UI.
public struct UsageSnapshot: Sendable {
    public var fiveHour: Meter
    public var weekly: Meter
    /// "Current week (Fable)" — nil when the probe couldn't see the Fable
    /// window (Haiku fallback, plan without Fable). Nil means unknown, not 0%.
    public var fableWeekly: Meter?
    /// A general third meter for sources with another window (OpenCode Go's
    /// monthly limit). Claude uses `fableWeekly` instead; Codex leaves it nil.
    public var tertiary: Meter?
    /// Menu bar prefix for `tertiary` (e.g. "M:"), nil when it has no meter.
    public var tertiaryLabel: String?
    /// 0–1 signal driving the menu bar mascot's spin speed (higher = busier).
    public var activityLevel: Double
    public var updatedAt: Date

    public init(
        fiveHour: Meter,
        weekly: Meter,
        fableWeekly: Meter? = nil,
        tertiary: Meter? = nil,
        tertiaryLabel: String? = nil,
        activityLevel: Double = 0,
        updatedAt: Date
    ) {
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.fableWeekly = fableWeekly
        self.tertiary = tertiary
        self.tertiaryLabel = tertiaryLabel
        self.activityLevel = activityLevel
        self.updatedAt = updatedAt
    }
}
