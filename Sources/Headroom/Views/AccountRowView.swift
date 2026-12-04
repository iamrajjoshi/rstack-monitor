import SwiftUI
import HeadroomCore

struct AccountRowView: View {
    let account: Account
    let usage: AccountUsage?
    let renewal: RenewalSchedule?
    let refresh: () -> Void
    let remove: () -> Void
    let signIn: () -> Void
    let isSigningIn: Bool
    let editRenewal: () -> Void
    let resetMessage: String?
    let isRedeemingReset: Bool
    let redeemReset: () -> Void

    @State private var confirmingRemoval = false
    @State private var confirmingReset = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(account.email)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let badge = account.planBadge {
                    Text(badge)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule().fill(Color.primary.opacity(0.08))
                        )
                        .fixedSize()
                }

                Spacer(minLength: 4)

                if account.needsReauth && !account.provider.isLocal {
                    Button("sign in", action: signIn)
                        .buttonStyle(.borderless)
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .help("Sign in to \(account.email) again in your browser")
                        .disabled(isSigningIn || confirmingRemoval || confirmingReset)
                }

                if let resets {
                    Button { confirmingReset = true } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.tertiary)
                    .help(resets.usableNow
                        ? "Reset \(account.email)'s limits"
                        : (resets.blockedReason ?? "Not usable right now"))
                    .disabled(!resets.usableNow || confirmingRemoval || confirmingReset || isRedeemingReset)
                }

                Button(action: editRenewal) {
                    Image(systemName: renewal == nil ? "calendar" : "calendar.badge.clock")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(renewalStatus?.isAlerting == true
                    ? AnyShapeStyle(Color.orange)
                    : AnyShapeStyle(.tertiary))
                .help(renewal == nil
                    ? "Set when \(account.email) renews"
                    : "Change when \(account.email) renews")
                .disabled(confirmingRemoval || confirmingReset)

                Button(action: refresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.tertiary)
                .help("Check \(account.email) now")
                .disabled(confirmingRemoval || confirmingReset)

                Button { confirmingRemoval = true } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.tertiary)
                .help("Remove \(account.email)")
                .disabled(confirmingRemoval || confirmingReset)
            }

            if confirmingRemoval {
                confirmation
            } else if confirmingReset, let resets {
                resetConfirmation(resets)
            } else {
                ForEach(Array(windows.enumerated()), id: \.offset) { _, window in
                    WindowLine(window: window, provider: account.provider)
                }

                if let renewal {
                    // Colour only inside the account's own lead window. A date
                    // two months out is information, not a warning, and a panel
                    // that colours everything teaches the eye to skip it.
                    Text(RenewalLine.text(for: renewal))
                        .font(.system(size: 10))
                        .foregroundStyle(renewalStatus?.isAlerting == true ? Color.orange : .secondary)
                        .lineLimit(1)
                }

                if let resets {
                    Text(ResetLine.text(for: resets))
                        .font(.system(size: 10))
                        .foregroundStyle(ResetLine.isUrgent(resets) ? Color.orange : .secondary)
                        .lineLimit(1)
                }

                if let resetMessage {
                    Text(resetMessage)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let note {
                    Text(note)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
        .contentShape(Rectangle())
        .contextMenu {
            Button("Remove account") { confirmingRemoval = true }
                .disabled(confirmingReset || isRedeemingReset)
        }
        // Closes once the claim has come back; the outcome then shows as
        // `resetMessage` under the bars.
        .onChange(of: isRedeemingReset) { _, redeeming in
            if !redeeming { confirmingReset = false }
        }
        // A poll landing while the confirmation is open can take `resets` away
        // entirely — none left, expired, or `needsReauth` flipping true. Left
        // open, the row would be stuck: every other button disabled by
        // `confirmingReset`, no `resets` left to draw the confirmation itself,
        // and no Cancel visible to get out of it.
        .onChange(of: resets == nil) { _, gone in
            if gone { confirmingReset = false }
        }
    }

    private var confirmation: some View {
        HStack(spacing: 10) {
            Text("Remove it?")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Button("Cancel") { confirmingRemoval = false }
                .buttonStyle(.borderless)
            Button("Remove") { remove() }
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
        }
        .font(.system(size: 10))
    }

    private func resetConfirmation(_ resets: ResetCredits) -> some View {
        HStack(spacing: 10) {
            Text(isRedeemingReset ? "Resetting…" : ResetLine.confirmation(for: resets, usage: usage))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Cancel") { confirmingReset = false }
                .buttonStyle(.borderless)
                .disabled(isRedeemingReset)
            Button("Reset") { redeemReset() }
                .buttonStyle(.borderless)
                .foregroundStyle(.orange)
                // `resets` can turn unusable (cooldown, paused, …) while the
                // confirmation sits open — a poll landing in between — and the
                // button must stop offering to spend something the provider
                // would refuse.
                .disabled(isRedeemingReset || !resets.usableNow)
        }
        .font(.system(size: 10))
    }

    // MARK: - Data

    /// Every window the provider reported, in the order they matter: the
    /// session window first, then the week, then whatever per-model limits came
    /// back. Empty when there is nothing to show — the note then explains why.
    private var windows: [LimitWindow] {
        guard !account.needsReauth, let usage else { return [] }
        if case .error = usage.staleness { return [] }
        return usage.windows
    }

    /// One sentence, and only when it adds something the lines above do not
    /// already say. See `AccountNote` — the branches live in the core so they
    /// can be tested without a running app.
    private var note: String? {
        AccountNote.text(for: account, usage: usage)
    }

    private var renewalStatus: RenewalStatus? {
        renewal?.status(now: Date())
    }

    /// The resets worth offering: none for an account that has to sign in
    /// again, and none past their expiry — a cached reading can outlive them
    /// (see `ResetCredits.current(now:)`).
    private var resets: ResetCredits? {
        guard !account.needsReauth else { return nil }
        return usage?.resets?.current()
    }
}

private struct WindowLine: View {
    let window: LimitWindow
    let provider: Provider

    private var pace: WindowPace? {
        WindowPace.compute(for: window)
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(window.label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 72, alignment: .leading)

            Bar(value: window.percent, color: color, pace: pace)

            Text("\(Int(window.percent))%")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(window.percent >= 80 ? color : .primary)
                .lineLimit(1)
                .frame(width: 38, alignment: .trailing)

            if let resetsAt = window.resetsAt {
                Text(ResetFormatter.string(for: resetsAt))
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: 72, alignment: .trailing)
            }
        }
        .help(pace?.helpText ?? "")
    }

    private var color: Color {
        if window.percent >= 100 { return .red }
        if window.percent >= 80 { return .orange }
        return ProviderLogos.accentColor(for: provider).opacity(0.85)
    }
}

private struct Bar: View {
    let value: Double
    let color: Color
    let pace: WindowPace?

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.12))
                    .frame(height: 5)
                if value > 0 {
                    Capsule()
                        .fill(color)
                        .frame(width: max(3, geometry.size.width * min(max(value / 100, 0), 1)), height: 5)
                }
                if let pace, pace.elapsedFraction > 0.02, pace.elapsedFraction < 0.98 {
                    Rectangle()
                        .fill(pace.isAheadOfPace ? Color.orange : Color.primary.opacity(0.45))
                        .frame(width: 1.5, height: 8)
                        .offset(x: geometry.size.width * pace.elapsedFraction - 0.75)
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 8)
    }
}
