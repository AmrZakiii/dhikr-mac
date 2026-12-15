import SwiftUI

/// Localized formatting and label helpers shared by MenuBar, ManualCounter, PlanEditor, and Onboarding.
enum UIFormat {
    static func dhikrCount(_ n: Int) -> String {
        let key: String
        switch n {
        case 0: key = "count.dhikr.zero"
        case 1: key = "count.dhikr.one"
        case 2: key = "count.dhikr.two"
        case 3...10: key = "count.dhikr.few"
        case 11...99: key = "count.dhikr.many"
        default:
            let mod100 = n % 100
            if mod100 >= 3 && mod100 <= 10 {
                key = "count.dhikr.few"
            } else if mod100 >= 11 && mod100 <= 99 {
                key = "count.dhikr.many"
            } else {
                key = "count.dhikr.other"
            }
        }
        return L10n.t(key, "Popover", "\(n)")
    }

    static func reminderCount(_ n: Int) -> String {
        let key: String
        switch n {
        case 0: key = "count.reminder.zero"
        case 1: key = "count.reminder.one"
        case 2: key = "count.reminder.two"
        case 3...10: key = "count.reminder.few"
        case 11...99: key = "count.reminder.many"
        default:
            let mod100 = n % 100
            if mod100 >= 3 && mod100 <= 10 {
                key = "count.reminder.few"
            } else if mod100 >= 11 && mod100 <= 99 {
                key = "count.reminder.many"
            } else {
                key = "count.reminder.other"
            }
        }
        return L10n.t(key, "Popover", "\(n)")
    }

    static func pauseReasonLabel(_ reason: PauseReason) -> String {
        switch reason {
        case .manual: return L10n.t("pause.reason.manual", "Popover")
        case .sleep: return L10n.t("pause.reason.sleep", "Popover")
        case .inactive: return L10n.t("pause.reason.inactive", "Popover")
        case .quietHours: return L10n.t("pause.reason.quietHours", "Popover")
        case .permissionDenied: return L10n.t("pause.reason.permissionDenied", "Popover")
        case .launchRecovery: return L10n.t("pause.reason.launchRecovery", "Popover")
        }
    }

    static func pauseReasonsSummary(_ reasons: Set<PauseReason>) -> String {
        let order: [PauseReason] = [.permissionDenied, .launchRecovery, .manual, .quietHours, .sleep, .inactive]
        let separator = L10n.language == .ar ? "، " : ", "
        let joined = order.filter { reasons.contains($0) }.map(pauseReasonLabel).joined(separator: separator)
        return L10n.t("pause.reasons.prefix", "Popover", joined)
    }

    static func sessionStateLabel(_ state: SessionState) -> String {
        switch state {
        case .active: return L10n.t("state.active", "Popover")
        case .paused: return L10n.t("state.paused", "Popover")
        case .completed: return L10n.t("state.completed", "Popover")
        case .ended: return L10n.t("state.ended", "Popover")
        case .timeExpired: return L10n.t("state.timeExpired", "Popover")
        }
    }

    static func sessionStateColor(_ state: SessionState) -> Color {
        switch state {
        case .active: return DS.accent
        case .paused: return DS.warning
        case .completed: return DS.accent
        case .ended: return DS.secondaryText
        case .timeExpired: return DS.warning
        }
    }

    static func coordinatorErrorTitle(_ error: CoordinatorError) -> String {
        switch error {
        case .persistenceFailed:
            return L10n.t("banner.error.title", "Popover")
        case .sessionAlreadyActive, .noSession, .staleAction, .invalidPlan:
            return L10n.t("banner.error.actionTitle", "Popover")
        }
    }

    static func coordinatorErrorMessage(_ error: CoordinatorError) -> String {
        switch error {
        case .persistenceFailed:
            return L10n.t("banner.error.generic", "Popover")
        case .sessionAlreadyActive:
            return L10n.t("banner.error.alreadyActive", "Popover")
        case .noSession:
            return L10n.t("banner.error.noSession", "Popover")
        case .staleAction:
            return L10n.t("banner.error.stale", "Popover")
        case .invalidPlan(let planError):
            return planErrorMessage(planError)
        }
    }

    static func planErrorMessage(_ error: PlanError) -> String {
        switch error {
        case .noPositiveTarget:
            return L10n.t("error.noPositiveTarget", "Plan")
        case .negativeTarget:
            return L10n.t("error.negativeTarget", "Plan")
        case .invalidDuration:
            return L10n.t("error.invalidDuration", "Plan")
        case .invalidBatchSize:
            return L10n.t("error.invalidBatchSize", "Plan")
        case .emptyPhrase:
            return L10n.t("error.emptyPhrase", "Plan")
        case .intervalTooShort:
            return L10n.t("error.intervalTooShort", "Plan")
        case .targetBelowConfirmed:
            return L10n.t("error.targetBelowConfirmed", "Plan")
        }
    }

    static func modeTitle(_ mode: ReminderMode) -> String {
        switch mode {
        case .single: return L10n.t("mode.single.title", "Plan")
        case .grouped: return L10n.t("mode.grouped.title", "Plan")
        case .smartMix: return L10n.t("mode.smartMix.title", "Plan")
        }
    }

    static func modeDescription(_ mode: ReminderMode) -> String {
        switch mode {
        case .single: return L10n.t("mode.single.desc", "Plan")
        case .grouped: return L10n.t("mode.grouped.desc", "Plan")
        case .smartMix: return L10n.t("mode.smartMix.desc", "Plan")
        }
    }
}

private struct ScrollContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Uses native `ScrollView` in the live app and a top-aligned clipped container in `#if SNAPSHOT`
/// because macOS SwiftUI `ImageRenderer` renders `NSScrollView`-backed `ScrollView` blank.
struct AdaptiveScrollView<Content: View>: View {
    let showsIndicators: Bool
    let maxHeight: CGFloat?
    let content: Content

    @State private var measuredHeight: CGFloat = 0

    init(
        showsIndicators: Bool = true,
        maxHeight: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.showsIndicators = showsIndicators
        self.maxHeight = maxHeight
        self.content = content()
    }

    var body: some View {
        #if SNAPSHOT
        Color.clear
            .overlay(alignment: .top) {
                content
                    .frame(maxWidth: .infinity, alignment: .top)
            }
            .clipped()
        #else
        ScrollView(.vertical, showsIndicators: showsIndicators) {
            content
                .fixedSize(horizontal: false, vertical: true)
                .background(
                    GeometryReader { proxy in
                        Color.clear
                            .preference(key: ScrollContentHeightKey.self, value: proxy.size.height)
                    }
                )
        }
        .scrollDisabled(isScrollDisabled)
        .frame(height: resolvedFixedHeight, alignment: .top)
        .frame(idealHeight: resolvedIdealHeight, maxHeight: maxHeight)
        .onPreferenceChange(ScrollContentHeightKey.self) { height in
            if height > 0, abs(measuredHeight - height) > 0.5 {
                measuredHeight = height
            }
        }
        #endif
    }

    #if !SNAPSHOT
    private var resolvedFixedHeight: CGFloat? {
        guard let maxHeight, measuredHeight > 0 else { return nil }
        return min(measuredHeight, maxHeight)
    }

    private var resolvedIdealHeight: CGFloat? {
        guard maxHeight == nil, measuredHeight > 0 else { return nil }
        return measuredHeight
    }

    private var isScrollDisabled: Bool {
        guard let maxHeight, measuredHeight > 0 else { return false }
        return measuredHeight <= maxHeight
    }
    #endif
}
