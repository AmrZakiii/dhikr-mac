import Charts
import SwiftUI

private enum HistoryRange: Int, CaseIterable, Hashable {
    case sevenDays = 7
    case thirtyDays = 30

    var days: Int { rawValue }
}

private struct DailyBarPoint: Identifiable {
    let day: Date
    let total: Int
    let isToday: Bool
    let shortLabel: String
    let fullDateLabel: String

    var id: Date { day }
}

private enum HistoryLoadResult {
    case loaded(events: [CompletionEvent], sessions: [EngineState])
    case failed(String)
}

struct HistoryView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.colorSchemeContrast) private var contrast

    @ObservedObject var coordinator: SessionCoordinator
    @ObservedObject var settings: SettingsStore

    let referenceDate: Date?

    @State private var selectedRange: HistoryRange = .sevenDays
    @State private var showChartTable: Bool = false
    @State private var filterByDate: Bool = false
    @State private var filterDate: Date = Date()
    @State private var visibleSessionLimit: Int = 50
    @State private var reloadToken: Int = 0

    private static let maxLoadedSessions = 1000
    private static let sessionPageSize = 50

    init(
        coordinator: SessionCoordinator,
        settings: SettingsStore,
        referenceDate: Date? = nil
    ) {
        self.coordinator = coordinator
        self.settings = settings
        self.referenceDate = referenceDate
    }

    private var effectiveNow: Date {
        referenceDate ?? Date()
    }

    private var calendar: Calendar {
        Calendar.current
    }

    var body: some View {
        // Observe reactive dependencies so stats refresh automatically on session/standalone/language/retry changes.
        let _ = settings.language
        let _ = coordinator.state
        let _ = coordinator.standaloneEventsVersion
        let _ = reloadToken

        let loadResult = loadHistoryData()

        MainWindowScrollContainer {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                headerRow

                switch loadResult {
                case .failed(let message):
                    errorStateCard(message: message)

                case .loaded(let allEvents, let sessions):
                    let stats = HistoryStats.compute(events: allEvents, now: effectiveNow, calendar: calendar)
                    let dailyRaw = HistoryStats.dailyTotals(
                        events: allEvents,
                        calendar: calendar,
                        days: selectedRange.days,
                        now: effectiveNow
                    )
                    let rangeTotal = dailyRaw.reduce(0) { $0 + $1.total }
                    let standaloneTotal = allEvents
                        .filter { $0.sessionId == nil }
                        .reduce(0) { $0 + $1.count }
                    let chartPoints = makeChartPoints(from: dailyRaw)
                    let targetSession = coordinator.state ?? sessions.first
                    let filteredSessions = filterSessions(sessions)
                    let visibleSessions = Array(filteredSessions.prefix(visibleSessionLimit))
                    let hasMoreSessions = filteredSessions.count > visibleSessions.count

                    statTilesRow(stats: stats, rangeTotal: rangeTotal)

                    if standaloneTotal > 0 {
                        standaloneSummaryLine(total: standaloneTotal)
                    }

                    dailyChartCard(points: chartPoints, hasAnyEvents: !allEvents.isEmpty)
                    todayByPhraseCard(sessionState: targetSession)
                    previousSessionsCard(
                        sessions: visibleSessions,
                        totalSessionsCount: sessions.count,
                        hasMore: hasMoreSessions
                    )
                }
            }
            .padding(.horizontal, DS.Spacing.xl)
            .padding(.vertical, DS.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(DS.background)
        .onAppear {
            if let referenceDate {
                filterDate = referenceDate
            }
        }
        .onChange(of: filterByDate) { _, _ in
            visibleSessionLimit = Self.sessionPageSize
        }
        .onChange(of: filterDate) { _, _ in
            visibleSessionLimit = Self.sessionPageSize
        }
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(alignment: .center, spacing: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(L10n.t("history.title", "History"))
                    .font(DS.Font.title)
                    .foregroundStyle(DS.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Text(L10n.t("history.subtitle", "History"))
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: DS.Spacing.md)

            PillPicker(
                options: HistoryRange.allCases,
                selection: $selectedRange
            ) { range in
                switch range {
                case .sevenDays:
                    return L10n.t("history.range.7days.western", "History")
                case .thirtyDays:
                    return L10n.t("history.range.30days", "History")
                }
            }
            .frame(width: 176)
            .accessibilityLabel(L10n.t("history.range.picker", "History"))
        }
    }

    // MARK: - Stat Tiles

    private func statTilesRow(stats: HistoryStats, rangeTotal: Int) -> some View {
        HStack(spacing: DS.Spacing.md) {
            StatTile(
                caption: L10n.t("history.stat.today", "History"),
                value: Self.formatCount(stats.today)
            )
            StatTile(
                caption: selectedRange == .sevenDays
                    ? L10n.t("history.stat.week", "History")
                    : L10n.t("history.stat.30days", "History"),
                value: Self.formatCount(rangeTotal)
            )
            StatTile(
                caption: L10n.t("history.stat.lifetime", "History"),
                value: Self.formatCount(stats.lifetime)
            )
        }
    }

    private func standaloneSummaryLine(total: Int) -> some View {
        HStack(spacing: DS.Spacing.xs) {
            Image(systemName: "hand.tap")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DS.secondaryText)
                .accessibilityHidden(true)

            Text(L10n.t("history.standalone.total", "History", Self.formatCount(total)))
                .font(DS.Font.meta.monospacedDigit())
                .foregroundStyle(DS.secondaryText)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.Spacing.xs)
        .accessibilityElement(children: .combine)
    }

    private func errorStateCard(message: String) -> some View {
        DSCard(padding: DS.Spacing.xl) {
            VStack(spacing: DS.Spacing.md) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(DS.warningText)
                    .accessibilityHidden(true)

                VStack(spacing: DS.Spacing.xs) {
                    Text(L10n.t("history.error.title", "History"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(DS.primaryText)
                        .multilineTextAlignment(.center)

                    Text(message)
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button(L10n.t("history.error.retry", "History")) {
                    reloadToken += 1
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.Spacing.md)
        }
    }

    // MARK: - Daily Chart

    private func dailyChartCard(points: [DailyBarPoint], hasAnyEvents: Bool) -> some View {
        DSCard(padding: DS.Spacing.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack {
                    SectionCaption(L10n.t("history.chart.title", "History"))
                    Spacer()
                }

                if !hasAnyEvents {
                    emptyStateBlock(
                        title: L10n.t("history.chart.empty", "History"),
                        detail: L10n.t("history.chart.empty.detail", "History")
                    )
                } else {
                    barChart(points: points)

                    Rectangle()
                        .fill(DS.dividerColor(for: contrast))
                        .frame(height: 1)

                    DisclosureGroup(isExpanded: $showChartTable) {
                        VStack(spacing: DS.Spacing.xs) {
                            HStack {
                                Text(L10n.t("history.chart.table.day", "History"))
                                    .font(DS.Font.caption)
                                    .foregroundStyle(DS.secondaryText)
                                Spacer()
                                Text(L10n.t("history.chart.table.count", "History"))
                                    .font(DS.Font.caption)
                                    .foregroundStyle(DS.secondaryText)
                            }
                            .padding(.top, DS.Spacing.xs)

                            ForEach(points.reversed()) { point in
                                HStack {
                                    Text(point.fullDateLabel)
                                        .font(DS.Font.body)
                                        .foregroundStyle(DS.primaryText)
                                    Spacer()
                                    Text(Self.formatCount(point.total))
                                        .font(DS.Font.counter(13, weight: .semibold))
                                        .foregroundStyle(point.isToday ? DS.accentText : DS.primaryText)
                                }
                                .padding(.vertical, 3)
                                .accessibilityElement(children: .combine)
                                .accessibilityLabel(point.fullDateLabel)
                                .accessibilityValue(Self.localizedRecitationCount(point.total))
                            }
                        }
                        .padding(.top, DS.Spacing.xs)
                    } label: {
                        Text(L10n.t("history.chart.table.toggle", "History"))
                            .font(DS.Font.bodyMedium)
                            .foregroundStyle(DS.primaryText)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func barChart(points: [DailyBarPoint]) -> some View {
        let dayAxis = L10n.t("history.chart.axis.day", "History")
        let countAxis = L10n.t("history.chart.axis.count", "History")
        let maxTotal = max(points.map(\.total).max() ?? 0, 1)
        let yDomainMax = max(10, Int((Double(maxTotal) * 1.12).rounded(.up)))

        // SwiftUI Charts mirrors its x-axis naturally in RTL, so chronological order places
        // Today on the right in English (LTR) and on the left in Arabic (RTL, time right→left).
        Group {
            if selectedRange == .sevenDays {
                Chart(points) { point in
                    BarMark(
                        x: .value(dayAxis, point.shortLabel),
                        y: .value(countAxis, point.total)
                    )
                    .foregroundStyle(point.isToday ? DS.chartToday : DS.chartBar)
                    .cornerRadius(6)
                    .accessibilityLabel(point.fullDateLabel)
                    .accessibilityValue(Self.localizedRecitationCount(point.total))
                }
                .chartXAxis {
                    AxisMarks { value in
                        AxisValueLabel {
                            if let label = value.as(String.self) {
                                let isToday = label == L10n.t("history.chart.today", "History")
                                Text(label)
                                    .font(DS.Font.meta)
                                    .fontWeight(isToday ? .semibold : .regular)
                                    .foregroundStyle(isToday ? DS.primaryText : DS.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            } else {
                let indexed = Array(points.enumerated())
                let tickIndices = stride(from: 0, to: points.count, by: 5).map { $0 }
                Chart(indexed, id: \.offset) { offset, point in
                    BarMark(
                        x: .value(dayAxis, offset),
                        y: .value(countAxis, point.total)
                    )
                    .foregroundStyle(point.isToday ? DS.chartToday : DS.chartBar)
                    .cornerRadius(3)
                    .accessibilityLabel(point.fullDateLabel)
                    .accessibilityValue(Self.localizedRecitationCount(point.total))
                }
                .chartXScale(domain: -0.5...(Double(max(points.count - 1, 0)) + 0.5))
                .chartXAxis {
                    AxisMarks(values: tickIndices) { value in
                        AxisValueLabel {
                            if let idx = value.as(Int.self), idx >= 0, idx < points.count {
                                Text(shortDayMonth(points[idx].day))
                                    .font(DS.Font.meta.monospacedDigit())
                                    .foregroundStyle(DS.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
        .chartYScale(domain: 0...yDomainMax)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75))
                    .foregroundStyle(DS.dividerColor(for: contrast))
                AxisValueLabel {
                    if let intVal = value.as(Int.self) {
                        Text(Self.formatCount(intVal))
                            .font(DS.Font.meta.monospacedDigit())
                            .foregroundStyle(DS.secondaryText)
                    }
                }
            }
        }
        .frame(height: 155)
    }

    // MARK: - Today By Phrase

    private func todayByPhraseCard(sessionState: EngineState?) -> some View {
        DSCard(padding: DS.Spacing.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack(alignment: .firstTextBaseline) {
                    SectionCaption(L10n.t("history.todayByPhrase.title", "History"))
                    Spacer()
                    if let sessionState, !calendar.isDate(sessionState.session.startedAt, inSameDayAs: effectiveNow) {
                        Text("\(L10n.t("history.todayByPhrase.recentCaption", "History")) · \(shortDate(sessionState.session.startedAt))")
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.secondaryText)
                    }
                }

                if let sessionState {
                    let rows = HistoryStats.perTarget(state: sessionState)
                    if rows.isEmpty {
                        emptyStateBlock(
                            title: L10n.t("history.todayByPhrase.empty", "History"),
                            detail: nil
                        )
                    } else {
                        VStack(spacing: DS.Spacing.md) {
                            ForEach(rows, id: \.target.id) { item in
                                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                                    HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.md) {
                                        Text(item.target.phraseSnapshot)
                                            .font(DS.Font.bodyMedium)
                                            .foregroundStyle(DS.primaryText)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .multilineTextAlignment(.leading)

                                        Spacer(minLength: DS.Spacing.sm)

                                        Text("\(item.confirmed)/\(item.target.targetCount)")
                                            .font(DS.Font.counter(12.5, weight: .semibold))
                                            .foregroundStyle(DS.secondaryText)
                                    }

                                    LinearProgressBar(
                                        value: item.confirmed,
                                        total: item.target.targetCount,
                                        height: 6
                                    )
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(
                                    L10n.t(
                                        "history.todayByPhrase.a11y",
                                        "History",
                                        item.target.phraseSnapshot,
                                        item.confirmed,
                                        item.target.targetCount
                                    )
                                )
                            }
                        }
                    }
                } else {
                    emptyStateBlock(
                        title: L10n.t("history.todayByPhrase.empty", "History"),
                        detail: nil
                    )
                }
            }
        }
    }

    // MARK: - Previous Sessions

    private func previousSessionsCard(
        sessions: [EngineState],
        totalSessionsCount: Int,
        hasMore: Bool
    ) -> some View {
        DSCard(padding: DS.Spacing.lg) {
            VStack(alignment: .leading, spacing: DS.Spacing.md) {
                HStack(alignment: .center, spacing: DS.Spacing.sm) {
                    SectionCaption(L10n.t("history.sessions.title", "History"))

                    Spacer(minLength: DS.Spacing.sm)

                    if filterByDate {
                        DatePicker(
                            L10n.t("history.sessions.filter.date", "History"),
                            selection: $filterDate,
                            displayedComponents: .date
                        )
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .accessibilityLabel(L10n.t("history.sessions.filter.date", "History"))

                        Button(L10n.t("history.sessions.filter.clear", "History")) {
                            filterByDate = false
                        }
                        .buttonStyle(.plain)
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.accentText)
                    } else if totalSessionsCount > 0 {
                        Button {
                            filterDate = effectiveNow
                            filterByDate = true
                        } label: {
                            Label(
                                L10n.t("history.sessions.filter.byDate", "History"),
                                systemImage: "calendar"
                            )
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.accentText)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if sessions.isEmpty {
                    emptyStateBlock(
                        title: filterByDate
                            ? L10n.t("history.sessions.empty.filtered", "History")
                            : L10n.t("history.sessions.empty", "History"),
                        detail: nil
                    )
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(sessions.enumerated()), id: \.element.session.id) { index, entry in
                            sessionRow(entry)
                            if index < sessions.count - 1 {
                                Rectangle()
                                    .fill(DS.dividerColor(for: contrast))
                                    .frame(height: 1)
                                    .padding(.vertical, DS.Spacing.sm)
                            }
                        }
                    }

                    if hasMore {
                        HStack {
                            Spacer()
                            Button {
                                visibleSessionLimit += Self.sessionPageSize
                            } label: {
                                Text(L10n.t("history.sessions.showMore", "History"))
                                    .font(DS.Font.bodyMedium)
                                    .foregroundStyle(DS.accentText)
                            }
                            .buttonStyle(SecondaryButtonStyle())
                            Spacer()
                        }
                        .padding(.top, DS.Spacing.xs)
                    }
                }
            }
        }
    }

    private func sessionRow(_ state: EngineState) -> some View {
        let completed = coordinator.engine.totalCompleted(in: state)
        let target = coordinator.engine.totalTarget(in: state)
        let startedLabel = formatSessionDateTime(state.session.startedAt)
        let durationLabel = Fmt.duration(state.session.totalDurationSeconds)
        let stateInfo = sessionStateInfo(state.session.state)

        return HStack(alignment: .center, spacing: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(startedLabel)
                    .font(DS.Font.bodyMedium)
                    .foregroundStyle(DS.primaryText)
                    .monospacedDigit()

                HStack(spacing: DS.Spacing.sm) {
                    HStack(spacing: 5) {
                        StatusDot(stateInfo.color, size: 7)
                        Text(stateInfo.label)
                            .font(DS.Font.meta)
                            .foregroundStyle(DS.secondaryText)
                    }

                    Text("·")
                        .font(DS.Font.meta)
                        .foregroundStyle(DS.secondaryText)

                    Text(L10n.t("history.sessions.duration", "History", durationLabel))
                        .font(DS.Font.meta.monospacedDigit())
                        .foregroundStyle(DS.secondaryText)
                }
            }

            Spacer(minLength: DS.Spacing.sm)

            Text(L10n.t("history.sessions.progress", "History", completed, target))
                .font(DS.Font.counter(14, weight: .semibold))
                .foregroundStyle(DS.primaryText)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            L10n.t(
                "history.sessions.a11y",
                "History",
                startedLabel,
                stateInfo.label,
                completed,
                target,
                durationLabel
            )
        )
    }

    private func emptyStateBlock(title: String, detail: String?) -> some View {
        VStack(spacing: DS.Spacing.xs) {
            Text(title)
                .font(DS.Font.bodyMedium)
                .foregroundStyle(DS.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if let detail {
                Text(detail)
                    .font(DS.Font.meta)
                    .foregroundStyle(DS.secondaryText.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DS.Spacing.lg)
    }

    // MARK: - Data Loading, Formatting & Helpers

    private func loadHistoryData() -> HistoryLoadResult {
        do {
            let allEvents = try env.repository.allEvents()
            let sessions = try env.repository.sessionHistory(limit: Self.maxLoadedSessions)
            return .loaded(events: allEvents, sessions: sessions)
        } catch let repoError as RepositoryError {
            return .failed(localizedRepositoryError(repoError))
        } catch {
            return .failed(L10n.t("history.error.readFailed", "History"))
        }
    }

    private func localizedRepositoryError(_ error: RepositoryError) -> String {
        switch error {
        case .unsupportedSchemaVersion:
            return L10n.t("history.error.unsupportedSchema", "History")
        case .readFailed, .simulatedFailure:
            return L10n.t("history.error.readFailed", "History")
        }
    }

    private func filterSessions(_ sessions: [EngineState]) -> [EngineState] {
        guard filterByDate else { return sessions }
        return sessions.filter { calendar.isDate($0.session.startedAt, inSameDayAs: filterDate) }
    }

    private func makeChartPoints(from raw: [(day: Date, total: Int)]) -> [DailyBarPoint] {
        let todayStart = calendar.startOfDay(for: effectiveNow)
        let locale = westernDigitsLocale

        let weekdayFmt = DateFormatter()
        weekdayFmt.calendar = calendar
        weekdayFmt.locale = locale
        weekdayFmt.dateFormat = "EEE"

        let fullFmt = DateFormatter()
        fullFmt.calendar = calendar
        fullFmt.locale = locale
        fullFmt.dateStyle = .medium
        fullFmt.timeStyle = .none

        return raw.map { entry in
            let isToday = calendar.isDate(entry.day, inSameDayAs: todayStart)
            let short = isToday
                ? L10n.t("history.chart.today", "History")
                : weekdayFmt.string(from: entry.day)
            let full = isToday
                ? "\(L10n.t("history.chart.today", "History")) — \(fullFmt.string(from: entry.day))"
                : fullFmt.string(from: entry.day)
            return DailyBarPoint(
                day: entry.day,
                total: entry.total,
                isToday: isToday,
                shortLabel: short,
                fullDateLabel: full
            )
        }
    }

    private var westernDigitsLocale: Locale {
        // Use Latin/Western digits while preserving Arabic month and weekday names.
        Locale(identifier: settings.language == .ar ? "ar@numbers=latn" : "en_US")
    }

    private func shortDayMonth(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.calendar = calendar
        fmt.locale = westernDigitsLocale
        fmt.setLocalizedDateFormatFromTemplate("d MMM")
        return fmt.string(from: date)
    }

    private func shortDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.calendar = calendar
        fmt.locale = westernDigitsLocale
        fmt.dateStyle = .medium
        fmt.timeStyle = .none
        return fmt.string(from: date)
    }

    private func formatSessionDateTime(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.calendar = calendar
        fmt.locale = westernDigitsLocale
        fmt.dateStyle = .medium
        fmt.timeStyle = .short
        return fmt.string(from: date)
    }

    private static func localizedRecitationCount(_ count: Int) -> String {
        let absCount = abs(count)
        if absCount == 1 {
            return L10n.t("history.chart.a11y.value.one", "History")
        }
        if absCount == 2 {
            return L10n.t("history.chart.a11y.value.two", "History")
        }
        let mod100 = absCount % 100
        if mod100 >= 3 && mod100 <= 10 {
            return L10n.t("history.chart.a11y.value.few", "History", count)
        }
        if mod100 >= 11 && mod100 <= 99 {
            return L10n.t("history.chart.a11y.value.many", "History", count)
        }
        return L10n.t("history.chart.a11y.value.other", "History", count)
    }

    private func sessionStateInfo(_ state: SessionState) -> (label: String, color: Color) {
        switch state {
        case .active:
            return (L10n.t("history.state.active", "History"), DS.accent)
        case .paused:
            return (L10n.t("history.state.paused", "History"), DS.warning)
        case .completed:
            return (L10n.t("history.state.completed", "History"), DS.accent)
        case .ended:
            return (L10n.t("history.state.ended", "History"), DS.secondaryText)
        case .timeExpired:
            return (L10n.t("history.state.timeExpired", "History"), DS.warning)
        }
    }

    private static let countFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        return f
    }()

    private static func formatCount(_ value: Int) -> String {
        countFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
