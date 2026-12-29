import Charts
import SwiftUI

extension HealthSeverity {
    var tint: Color {
        switch self {
        case .excellent: .green
        case .normal: .blue
        case .elevated: .orange
        case .high: .red
        case .critical: .red
        case .unavailable: .secondary
        }
    }
}

struct HealthDial: View {
    let snapshot: MacHealthSnapshot
    var diameter: CGFloat = 96

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: diameter * 0.075)
            if let score = snapshot.overallScore {
                Circle().trim(from: 0, to: CGFloat(score) / 100)
                    .stroke(snapshot.overallSeverity.tint, style: StrokeStyle(lineWidth: diameter * 0.075, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 0) {
                Text(snapshot.scoreText)
                    .font(.system(size: diameter * 0.32, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                if diameter >= 90, snapshot.overallScore != nil {
                    Text(verbatim: "/ 100").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: diameter, height: diameter)
        .padding(diameter * 0.04)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(snapshot.overallScore.map { L10n.format("health.accessibility.score", $0) } ?? snapshot.overallTitle)
    }
}

struct MacHealthOverviewCard: View {
    let snapshot: MacHealthSnapshot
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 20) {
                    HealthDial(snapshot: snapshot)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L10n.text("health.title")).font(.subheadline).foregroundStyle(.secondary)
                        Text(snapshot.overallTitle).font(.title2.weight(.semibold))
                        Text(snapshot.summary).font(.callout).foregroundStyle(.secondary)
                        if let root = snapshot.primaryRootCause {
                            Text(L10n.format("health.primaryCause.inline", root.name)).font(.callout.weight(.medium))
                        }
                    }
                    Spacer(minLength: 0)
                }
                Divider()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 10)], alignment: .leading, spacing: 8) {
                    ForEach(snapshot.categories) { category in
                        HStack(spacing: 6) {
                            Image(systemName: category.category.symbol).foregroundStyle(category.severity.tint)
                            Text(category.category.title)
                            Spacer(minLength: 4)
                            Text(category.severity.title).foregroundStyle(.secondary)
                        }
                        .font(.caption)
                    }
                }
                HStack {
                    Text(snapshot.baselineState.title).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Label(L10n.text("health.openDetails"), systemImage: "chevron.right").font(.caption.weight(.medium))
                }
            }
            .padding(20)
            .background(.background, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(snapshot.overallScore.map { L10n.format("health.accessibility.summary", $0, snapshot.overallTitle) } ?? snapshot.overallTitle)
        .accessibilityHint(L10n.text("health.openDetails"))
        .accessibilityIdentifier("mac-health-card")
    }
}

struct MacHealthDetailView: View {
    let snapshot: MacHealthSnapshot
    let history: [HealthHistoryPoint]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                HealthHero(snapshot: snapshot)
                if snapshot.activeIssues.isEmpty && snapshot.losses.isEmpty {
                    ContentUnavailableView(L10n.text(snapshot.overallScore == nil ? "Unavailable" : "health.noIssues"), systemImage: snapshot.overallScore == nil ? "questionmark.circle" : "checkmark.circle", description: Text(snapshot.summary))
                        .frame(minHeight: 150)
                } else if !snapshot.activeIssues.isEmpty {
                    HealthIssuesSection(issues: snapshot.activeIssues)
                }
                HealthCategoriesSection(categories: snapshot.categories)
                HealthExplanationSection(snapshot: snapshot)
                HealthScoreChart(points: history)
                Text(L10n.text("health.currentConditionDisclaimer"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(28)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("mac-health-detail")
    }
}

private struct HealthHero: View {
    let snapshot: MacHealthSnapshot

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            VStack(alignment: .leading, spacing: 7) {
                Text(L10n.text("health.title")).font(.largeTitle.weight(.semibold))
                Text(snapshot.overallTitle).font(.title3.weight(.medium)).foregroundStyle(snapshot.overallSeverity.tint)
                Text(snapshot.summary).foregroundStyle(.secondary)
                Text(snapshot.baselineState.title).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            HealthDial(snapshot: snapshot, diameter: 112)
        }
    }
}

private struct HealthIssuesSection: View {
    let issues: [HealthIssue]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("health.currentIssues")).font(.title2.weight(.semibold))
            ForEach(issues) { issue in HealthIssueCard(issue: issue) }
        }
    }
}

private struct HealthIssueCard: View {
    let issue: HealthIssue

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label(issue.title, systemImage: issue.category.symbol).font(.headline)
                Spacer()
                Text(issue.isObservation ? L10n.text("health.observation") : issue.severity.title).font(.caption.weight(.semibold)).foregroundStyle(issue.severity.tint)
            }
            Text(issue.summary).foregroundStyle(.secondary)
            if let root = issue.rootCause {
                VStack(alignment: .leading, spacing: 4) {
                    Text(root.role).font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Text(root.name).fontWeight(.semibold)
                        Spacer()
                        Text(root.confidence.title).font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(root.evidence) { item in HealthEvidenceRow(evidence: item) }
                }
            }
            if !issue.evidence.isEmpty {
                Divider()
                ForEach(issue.evidence) { item in HealthEvidenceRow(evidence: item) }
            }
            if let recommendation = issue.recommendation {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(recommendation.title).font(.caption.weight(.semibold))
                        Text(recommendation.detail).font(.callout)
                    }
                } icon: {
                    Image(systemName: "lightbulb")
                }
                .foregroundStyle(.primary)
            }
        }
        .padding(18)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(issue.severity.tint.opacity(0.24)))
        .accessibilityElement(children: .contain)
    }
}

private struct HealthEvidenceRow: View {
    let evidence: HealthEvidence

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(evidence.label).foregroundStyle(.secondary)
                if let detail = evidence.detail { Text(detail).font(.caption2).foregroundStyle(.tertiary) }
            }
            Spacer()
            Text(evidence.value).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .font(.caption)
    }
}

private struct HealthCategoriesSection: View {
    let categories: [HealthCategorySnapshot]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("health.categories")).font(.title2.weight(.semibold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                ForEach(categories) { category in HealthCategoryCard(snapshot: category) }
            }
        }
    }
}

private struct HealthCategoryCard: View {
    let snapshot: HealthCategorySnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(snapshot.category.title, systemImage: snapshot.category.symbol).font(.headline)
                Spacer()
                Text("\(snapshot.score.map(String.init) ?? "—")").font(.title2.weight(.semibold)).monospacedDigit()
            }
            Text(snapshot.status).font(.callout).foregroundStyle(snapshot.severity.tint)
            Label(snapshot.trend.title, systemImage: trendSymbol).font(.caption).foregroundStyle(.secondary)
            ForEach(snapshot.evidence.prefix(3)) { evidence in HealthEvidenceRow(evidence: evidence) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 155, alignment: .topLeading)
        .background(.background, in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(.primary.opacity(0.06)))
        .accessibilityElement(children: .contain)
    }

    private var trendSymbol: String {
        switch snapshot.trend {
        case .rising: "arrow.up.right"
        case .falling: "arrow.down.right"
        case .stable: "arrow.right"
        case .unavailable: "minus"
        }
    }
}

private struct HealthExplanationSection: View {
    let snapshot: MacHealthSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("health.whyScore")).font(.title2.weight(.semibold))
            if snapshot.overallScore == nil {
                Text(L10n.text("health.model.partial")).foregroundStyle(.secondary)
            } else if snapshot.losses.isEmpty {
                Text(L10n.text("health.noDeductions")).foregroundStyle(.secondary)
            }
            ForEach(snapshot.losses) { loss in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(loss.title).fontWeight(.medium)
                        Spacer()
                        if snapshot.overallScore != nil {
                            Text("−\(loss.points)").monospacedDigit()
                        }
                    }
                    Text(loss.detail)
                    HStack {
                        Text(L10n.text("health.model.raw"))
                        Text(loss.raw, format: .number.precision(.fractionLength(2)))
                    }
                    .font(.caption)
                    if loss.duplicate {
                        Text(L10n.text("health.model.merged") + " · " + L10n.text("health.model." + loss.group))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if !snapshot.losses.isEmpty && snapshot.overallScore != nil {
                Text(L10n.text("health.model.formula")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct HealthScoreChart: View {
    let points: [HealthHistoryPoint]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("health.history")).font(.title2.weight(.semibold))
            if points.isEmpty {
                ContentUnavailableView(L10n.text("No readings yet"), systemImage: "chart.xyaxis.line")
                    .frame(height: 160)
            } else {
                Chart(points) { point in
                    LineMark(
                        x: .value(L10n.text("Time"), point.date),
                        y: .value(L10n.text("health.score"), point.overallScore),
                        series: .value("segment", point.segment)
                    )
                    .foregroundStyle(Color.accentColor)
                    .interpolationMethod(.monotone)
                }
                .chartYScale(domain: 0...100)
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) { AxisValueLabel(format: .dateTime.hour().minute()); AxisGridLine() } }
                .chartYAxis { AxisMarks(position: .leading, values: [0, 25, 50, 75, 100]) }
                .frame(height: 180)
                .accessibilityLabel(L10n.format("health.accessibility.history", points.count))
            }
        }
        .padding(18)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
    }
}
