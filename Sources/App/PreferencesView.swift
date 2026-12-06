import AppKit
import SwiftUI
import ServiceManagement
import UsageCore

struct PreferencesView: View {
    @ObservedObject var store: UsageStore

    @AppStorage(PrefKey.refreshInterval) private var refreshInterval = PrefKey.defaultRefreshInterval
    @AppStorage(PrefKey.showMenuBarNames) private var showMenuBarNames = PrefKey.defaultShowMenuBarNames
    @AppStorage(PrefKey.showMenuBarWeekly) private var showMenuBarWeekly = PrefKey.defaultShowMenuBarWeekly
    @AppStorage(PrefKey.showMenuBarMascot) private var showMenuBarMascot = PrefKey.defaultShowMenuBarMascot
    @AppStorage(PrefKey.showMenuBarRing) private var showMenuBarRing = PrefKey.defaultShowMenuBarRing
    @AppStorage(PrefKey.showMenuBarPercent) private var showMenuBarPercent = PrefKey.defaultShowMenuBarPercent
    @AppStorage(PrefKey.showMenuBarWeeklyRing) private var showMenuBarWeeklyRing = PrefKey.defaultShowMenuBarWeeklyRing
    @AppStorage(PrefKey.sessionGlyph) private var sessionGlyph = true
    @AppStorage(PrefKey.weeklyGlyph) private var weeklyGlyph = true
    @AppStorage(PrefKey.sessionPaceSlow) private var sessionPaceSlow = true
    @AppStorage(PrefKey.sessionPaceSteady) private var sessionPaceSteady = true
    @AppStorage(PrefKey.sessionPaceFast) private var sessionPaceFast = true
    @AppStorage(PrefKey.weeklyPaceSlow) private var weeklyPaceSlow = true
    @AppStorage(PrefKey.weeklyPaceSteady) private var weeklyPaceSteady = true
    @AppStorage(PrefKey.weeklyPaceFast) private var weeklyPaceFast = true
    @AppStorage(PrefKey.fableRing) private var fableRing = false
    @AppStorage(PrefKey.fablePercent) private var fablePercent = true
    @AppStorage(PrefKey.fableGlyph) private var fableGlyph = true
    @AppStorage(PrefKey.fablePaceSlow) private var fablePaceSlow = true
    @AppStorage(PrefKey.fablePaceSteady) private var fablePaceSteady = true
    @AppStorage(PrefKey.fablePaceFast) private var fablePaceFast = true
    @AppStorage(PrefKey.notifyPaceFast) private var notifyPaceFast = PrefKey.defaultNotifyPaceFast
    @AppStorage(PrefKey.trackCodex) private var trackCodex = PrefKey.defaultTrackCodex
    @AppStorage(PrefKey.showCodexInMenuBar) private var showCodexInMenuBar = PrefKey.defaultShowCodexInMenuBar
    @AppStorage(PrefKey.trackOpenCode) private var trackOpenCode = PrefKey.defaultTrackOpenCode
    @AppStorage(PrefKey.showOpenCodeInMenuBar) private var showOpenCodeInMenuBar = PrefKey.defaultShowOpenCodeInMenuBar

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchError: String?

    // Add-account form
    @State private var showAddForm = false
    @State private var newName = ""
    @State private var newToken = ""
    @State private var addStatus: String?
    @State private var addStatusIsError = false
    @State private var isTesting = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ClawdView(size: 26)
                Text("Claude Usage Tracker").font(.headline)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)

            Form {
                Section("Accounts (\(store.accounts.count)/\(AccountStore.maxAccounts))") {
                    ForEach($store.accounts) { $account in
                        HStack(spacing: 8) {
                            TextField("Name", text: $account.name)
                                .onChange(of: account.name) { _, _ in store.persistAccounts() }
                            Toggle("Menu bar", isOn: $account.showInMenuBar)
                                .toggleStyle(.checkbox)
                                .onChange(of: account.showInMenuBar) { _, _ in store.persistAccounts() }
                            Button(role: .destructive) { remove(account) } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }

                    if showAddForm {
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("Account name", text: $newName)
                            SecureField("Token", text: $newToken, prompt: Text("paste from `claude setup-token`"))
                            HStack {
                                Button("Add & test") { addAndTest() }
                                    .disabled(isTesting || newToken.trimmingCharacters(in: .whitespaces).isEmpty)
                                Button("Cancel") { resetAddForm() }
                                if let addStatus {
                                    Text(addStatus).font(.caption)
                                        .foregroundStyle(addStatusIsError ? .red : .green)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    } else {
                        Button("Add account…") {
                            newName = "Account \(store.accounts.count + 1)"
                            showAddForm = true
                        }
                        .disabled(store.accounts.count >= AccountStore.maxAccounts)
                    }

                    Text("Run `claude setup-token` in a terminal and paste the result. Each account reads its own exact 5-hour and weekly limits from Anthropic's rate-limit headers. Tokens are per-account, stored in a chmod-600 file, never the Keychain.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Codex") {
                    Toggle("Track Codex usage", isOn: $trackCodex)
                        .onChange(of: trackCodex) { _, enabled in
                            if enabled { Task { await store.refresh() } } else { store.codex = nil }
                        }
                    Toggle("Show on menu bar (CX)", isOn: $showCodexInMenuBar)
                        .disabled(!trackCodex)
                    if trackCodex, let status = codexStatus {
                        Text(status.text).font(.caption)
                            .foregroundStyle(status.isError ? .red : .green)
                            .textSelection(.enabled)
                    }
                    Text("Shows the same limits as `codex /status` (5-hour and weekly) by asking your installed Codex CLI — sign in once with `codex login`. Codex keeps its own sign-in; this app never reads or stores OpenAI credentials. The CX segment follows the Session and Weekly element settings below.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("OpenCode Go") {
                    Toggle("Track OpenCode Go usage", isOn: $trackOpenCode)
                        .onChange(of: trackOpenCode) { _, enabled in
                            if enabled { Task { await store.refresh() } } else { store.openCode = nil }
                        }
                    Toggle("Show on menu bar (OC)", isOn: $showOpenCodeInMenuBar)
                        .disabled(!trackOpenCode)
                    if trackOpenCode, let status = openCodeStatus {
                        Text(status.text).font(.caption)
                            .foregroundStyle(status.isError ? .red : .green)
                            .textSelection(.enabled)
                    }
                    Text("Shows the OpenCode Go 5-hour, weekly and monthly limits by asking your installed `opencode` CLI. OpenCode keeps its own sign-in; this app never reads or stores its credentials. The OC segment's 5-hour and weekly meters follow the Session and Weekly element settings below; its monthly M: group follows the third-window (F:) settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Menu bar") {
                    Toggle("Clawd mascot", isOn: $showMenuBarMascot)
                    Toggle("Account names", isOn: $showMenuBarNames)
                }

                Section("Session (5-hour) on menu bar") {
                    LabeledContent("Elements") {
                        HStack(spacing: 10) {
                            Toggle("Ring", isOn: $showMenuBarRing)
                            Toggle("Percent", isOn: $showMenuBarPercent)
                            Toggle("Glyph", isOn: $sessionGlyph)
                        }
                        .toggleStyle(.checkbox)
                    }
                    LabeledContent("Visible when pace is") {
                        HStack(spacing: 10) {
                            Toggle("🐢 Slow", isOn: $sessionPaceSlow)
                            Toggle("= Steady", isOn: $sessionPaceSteady)
                            Toggle("🔥 Fast", isOn: $sessionPaceFast)
                        }
                        .toggleStyle(.checkbox)
                    }
                }

                Section("Weekly (W:) on menu bar") {
                    LabeledContent("Elements") {
                        HStack(spacing: 10) {
                            Toggle("Ring", isOn: $showMenuBarWeeklyRing)
                            Toggle("Percent", isOn: $showMenuBarWeekly)
                            Toggle("Glyph", isOn: $weeklyGlyph)
                        }
                        .toggleStyle(.checkbox)
                    }
                    LabeledContent("Visible when pace is") {
                        HStack(spacing: 10) {
                            Toggle("🐢 Slow", isOn: $weeklyPaceSlow)
                            Toggle("= Steady", isOn: $weeklyPaceSteady)
                            Toggle("🔥 Fast", isOn: $weeklyPaceFast)
                        }
                        .toggleStyle(.checkbox)
                    }
                    Text("Elements pick what renders (glyphs are monochrome flame / equals / tortoise; % turns red past 80%). \"Visible when pace is\" filters the whole group — while a window's pace is an unchecked state, that account's group is hidden; fresh windows with unknown pace always show. The item never goes empty: if every group is hidden the mascot appears; with the mascot hidden and all rings + percents off, the session ring returns; with no accounts the mascot always shows.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Current week (Fable) (F:) on menu bar") {
                    LabeledContent("Elements") {
                        HStack(spacing: 10) {
                            Toggle("Ring", isOn: $fableRing)
                            Toggle("Percent", isOn: $fablePercent)
                            Toggle("Glyph", isOn: $fableGlyph)
                        }
                        .toggleStyle(.checkbox)
                    }
                    LabeledContent("Visible when pace is") {
                        HStack(spacing: 10) {
                            Toggle("🐢 Slow", isOn: $fablePaceSlow)
                            Toggle("= Steady", isOn: $fablePaceSteady)
                            Toggle("🔥 Fast", isOn: $fablePaceFast)
                        }
                        .toggleStyle(.checkbox)
                    }
                    Text("The Fable-model weekly window (claude.ai's \"Current week (Fable)\"). Read from the same rate-limit headers via a 1-token Fable probe; if that probe can't run (plan without Fable, capacity), the app falls back to a Haiku probe and this group hides until the window is visible again.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Notifications") {
                    Toggle("Notify when a limit crosses to Fast (and back below)", isOn: $notifyPaceFast)
                        .onChange(of: notifyPaceFast) { _, enabled in
                            if enabled { store.requestNotificationAuthorization() }
                        }
                    Text("A macOS notification fires the moment any window (5-hour, weekly, Current week (Fable), Codex, or OpenCode Go) starts burning 🔥 Fast, and again when it eases back below Fast. macOS asks for notification permission the first time. A window resetting is not treated as \"back below Fast\".")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Behavior") {
                    HStack {
                        Text("Refresh every")
                        TextField("", value: $refreshInterval, format: .number)
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 50)
                        Text("seconds")
                        Spacer()
                    }
                    Toggle("Launch at login", isOn: $launchAtLogin)
                        .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                    if let launchError {
                        Text(launchError).font(.caption).foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 480, height: min(760, (NSScreen.main?.visibleFrame.height ?? 880) - 120))
    }

    private var codexStatus: (text: String, isError: Bool)? {
        guard let codex = store.codex else { return nil }
        if let error = codex.error { return (error, true) }
        guard let snapshot = codex.snapshot else { return nil }
        return ("Connected" + (snapshot.planName.map { " · \($0) plan" } ?? ""), false)
    }

    private var openCodeStatus: (text: String, isError: Bool)? {
        guard let openCode = store.openCode else { return nil }
        if let error = openCode.error { return (error, true) }
        guard let snapshot = openCode.snapshot else { return nil }
        let workspace = snapshot.workspaceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = workspace.flatMap { $0.isEmpty ? nil : $0 }
        return ("Connected" + (name.map { " · \($0)" } ?? ""), false)
    }

    private func remove(_ account: Account) {
        store.accounts.removeAll { $0.id == account.id }
        store.persistAccounts()
        store.usage[account.id] = nil
    }

    private func addAndTest() {
        let name = newName.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Account \(store.accounts.count + 1)" : newName
        let token = newToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return }
        isTesting = true
        addStatus = "Testing…"
        addStatusIsError = false
        Task {
            defer { isTesting = false }
            do {
                let usage = try await RateLimitUsage.fetchUsage(token: token)
                store.accounts.append(Account(name: name, token: token, showInMenuBar: true))
                store.persistAccounts()
                await store.refresh()
                let summary = usage.windows.map { "\($0.label) \(Format.percent($0.utilization))" }
                    .joined(separator: ", ")
                addStatus = "Added — \(summary)."
                resetAddForm(keepStatus: true)
            } catch {
                addStatus = error.localizedDescription
                addStatusIsError = true
            }
        }
    }

    private func resetAddForm(keepStatus: Bool = false) {
        showAddForm = false
        newName = ""
        newToken = ""
        if !keepStatus { addStatus = nil }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchError = nil
        } catch {
            launchError = "Launch at login needs the bundled app (build.sh): \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
