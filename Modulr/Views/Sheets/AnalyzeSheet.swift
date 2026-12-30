import SwiftUI

struct AnalyzeSheet: View {
    @ObservedObject var analyzer: Analyzer
    @Environment(\.dismiss) private var dismiss
    var onDone: () -> Void

    private struct Counts {
        var analyzed = 0, skipped = 0, errors = 0, renamed = 0
        var measured = 0, applied = 0, planned = 0, trimmed = 0
    }

    private var counts: Counts {
        var c = Counts()
        for line in analyzer.log {
            switch AnalyzeOutput.tag(of: line) {
            case .result: c.analyzed += 1
            case .skip: c.skipped += 1
            case .error: c.errors += 1
            case .renamed: c.renamed += 1
            case .measure: c.measured += 1
            case .plan: c.planned += 1
            case .applied: c.applied += 1
            case .trimmed: c.trimmed += 1
            default: break
            }
        }
        return c
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            progressSection
            statsRow
            consoleView
            footer
        }
        .sheetFrame(width: 600, height: 540) {
            if analyzer.running { analyzer.cancel() }
            onDone(); dismiss()
        }
        .tint(Theme.accent)
    }

    private var headerIcon: String {
        switch analyzer.mode {
        case .normalize: return "speaker.wave.2.fill"
        case .reset: return "arrow.counterclockwise"
        case .syncFilename: return "doc.text"
        default: return "waveform.badge.magnifyingglass"
        }
    }

    private var header: some View {
        sheetHeader(icon: analyzer.running ? headerIcon : "checkmark.circle.fill",
                    tint: analyzer.running ? Theme.accent : .green,
                    title: analyzer.running ? analyzer.mode.title : "Done",
                    subtitle: analyzer.running ? analyzer.mode.subtitle : "Operation complete",
                    subtitleLines: nil, pulsing: analyzer.running)
    }

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(analyzer.current.isEmpty ? "" : analyzer.current)
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text("\(Int(analyzer.progress * 100))%")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: analyzer.progress)
                .progressViewStyle(.linear)
                .animation(.easeOut(duration: 0.25), value: analyzer.progress)
        }
    }

    @ViewBuilder
    private var statsRow: some View {
        let c = counts
        HStack(spacing: 8) {
            switch analyzer.mode {
            case .normalize:
                chip("Measured", count: c.measured, color: .gray)
                chip("Planned", count: c.planned, color: Theme.accent)
                chip("Applied", count: c.applied, color: .green)
                chip("Errors", count: c.errors, color: .red)
            case .reset, .syncFilename:
                chip("Renamed", count: c.renamed, color: Theme.accent)
                chip("Skipped", count: c.skipped, color: .gray)
                chip("Errors", count: c.errors, color: .red)
            case .trimSilence:
                chip("Trimmed", count: c.trimmed, color: .green)
                chip("Skipped", count: c.skipped, color: .gray)
                chip("Errors", count: c.errors, color: .red)
            default:
                chip("Analyzed", count: c.analyzed, color: Theme.accent)
                chip("Skipped", count: c.skipped, color: .gray)
                chip("Renamed", count: c.renamed, color: .blue)
                chip("Errors", count: c.errors, color: .red)
            }
            Spacer()
        }
    }

    private func chip(_ label: String, count: Int, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).font(.caption)
            Text("\(count)").font(.caption.bold()).foregroundStyle(color)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Theme.panelFill)
        .cornerRadius(4)
    }

    private var consoleView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(analyzer.log.enumerated()), id: \.offset) { idx, line in
                        logLine(line).id(idx)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.black.opacity(0.5))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .frame(maxHeight: .infinity)
            .onChange(of: analyzer.log.count) { _, n in
                guard n > 0 else { return }
                withAnimation(.easeOut(duration: 0.1)) {
                    proxy.scrollTo(n - 1, anchor: .bottom)
                }
            }
        }
    }

    @ViewBuilder
    private func logLine(_ line: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(AnalyzeOutput.label(of: line))
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(color(of: line))
                .frame(width: 64, alignment: .leading)
            Text(AnalyzeOutput.text(of: line))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .textSelection(.enabled)
        }
    }

    private func color(of line: String) -> Color {
        switch AnalyzeOutput.tag(of: line) {
        case .result, .plan: return Theme.accent
        case .renamed: return .blue
        case .skip, .measure: return .gray
        case .error: return .red
        case .progress: return .yellow
        case .total, .applied, .trimmed: return .green
        case .artworkSet, .titleSet, .tagSet: return .cyan
        case .target: return .orange
        case .boosted, nil: return line.hasPrefix("DONE") ? .green : .secondary
        }
    }

    private var footer: some View {
        HStack {
            if analyzer.running {
                ProgressView().controlSize(.small)
                Text("Running…").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}
