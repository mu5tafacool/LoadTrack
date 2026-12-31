import SwiftUI

enum PanelSize: String {
    case medium, large

    var size: NSSize { NSSize(width: 344, height: self == .medium ? 164 : 368) }
}

struct PanelView: View {
    let monitor: Monitor
    let size: PanelSize

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 18) {
                Gauge(title: "CPU", value: monitor.cpu, detail: coreDetail, tint: .blue)
                Gauge(title: "GPU", value: monitor.gpu?.usage,
                      detail: monitor.gpu.map { "\(gigabytes($0.memory)) GB" } ?? "", tint: .orange)
                Gauge(title: "RAM", value: monitor.memory,
                      detail: "\(gigabytes(monitor.usedMemory)) / \(monitor.totalMemory >> 30) GB", tint: .green)
            }
            .frame(maxHeight: size == .medium ? .infinity : nil)
            if size == .large {
                History(cpu: monitor.history, gpu: monitor.gpuHistory).frame(height: 56)
                AppTable(apps: AppUsageReader.top(monitor.topApps, count: 6, totalMemory: monitor.totalMemory), rowCount: 6)
                NetworkLine(usage: monitor.network)
            }
        }
        .padding(18)
        .frame(width: size.size.width, height: size.size.height, alignment: .top)
        // A plain color. Live blur would make macOS redraw more.
        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 24, style: .continuous))
    }

    /// Performance and efficiency cores.
    private var coreDetail: String {
        guard let cores = monitor.cores else { return "\(ProcessInfo.processInfo.activeProcessorCount) cores" }
        return "P \(percent(cores.performance))  E \(percent(cores.efficiency))"
    }
}

/// Opens below the menu bar text, which already shows the totals, so this has only the apps and the network.
struct TopAppsView: View {
    static let size = NSSize(width: 344, height: 254)
    let monitor: Monitor

    var body: some View {
        VStack(spacing: 10) {
            AppTable(apps: monitor.topApps, rowCount: 10)
            NetworkLine(usage: monitor.network)
        }
        .padding(18)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 24, style: .continuous))
    }
}

func percent(_ value: Double) -> String {
    value.formatted(.percent.precision(.fractionLength(0)))
}

private func gigabytes(_ bytes: UInt64) -> String {
    (Double(bytes) / 1_073_741_824).formatted(.number.precision(.fractionLength(1)))
}

private struct Gauge: View {
    let title: String
    /// `nil` when macOS does not report it.
    let value: Double?
    let detail: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).foregroundStyle(tint)
            Text(value.map(percent) ?? "–")
                .font(.system(size: 30, weight: .medium)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            GeometryReader { area in
                Capsule().fill(.quaternary)
                let value = min(max(value ?? 0, 0), 1)
                Capsule().fill(value > 0.9 ? .red : tint).frame(width: area.size.width * value)
            }
            .frame(height: 6)
            Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// CPU and GPU over the last 5 minutes.
private struct History: View {
    let cpu: [Double]
    let gpu: [Double]

    var body: some View {
        Canvas { context, size in
            for (values, color) in [(gpu, Color.orange), (cpu, .blue)] where values.count > 1 {
                let step = size.width / Double(Monitor.historyLength - 1)
                let startX = size.width - step * Double(values.count - 1)
                var line = Path()
                line.addLines(values.enumerated().map {
                    CGPoint(x: startX + step * Double($0.offset), y: (size.height - 4) * (1 - $0.element) + 2)
                })
                context.stroke(line, with: .color(color), lineWidth: 1.5)
            }
        }
        .background(.quinary, in: .rect(cornerRadius: 6))
        .accessibilityLabel("CPU and GPU, last 5 minutes")
    }
}

/// Received and sent bytes since midnight or the last reset.
private struct NetworkLine: View {
    let usage: NetworkUsage

    var body: some View {
        HStack(spacing: 12) {
            Text("Network today").foregroundStyle(.secondary).fontWeight(.semibold)
            Spacer()
            Text("↓ \(size(usage.received))").accessibilityLabel("\(size(usage.received)) received")
            Text("↑ \(size(usage.sent))").accessibilityLabel("\(size(usage.sent)) sent")
        }
        .font(.system(size: 11))
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func size(_ bytes: UInt64) -> String {
        Int64(clamping: bytes).formatted(.byteCount(style: .file, spellsOutZero: false))
    }
}

/// One row per app, with the biggest value of each column in the color of its gauge.
/// Gray bars stand in for the rows until the first values are there.
private struct AppTable: View {
    let apps: [AppUsage]
    let rowCount: Int

    private var placeholders: [AppUsage] {
        (0..<rowCount).map { AppUsage(name: "Loading app \($0)", cpu: 0, memory: 0) }
    }

    var body: some View {
        let topCPU = apps.compactMap(\.cpu).max()
        let topGPU = apps.map(\.gpu).max()
        let topMemory = apps.compactMap(\.memory).max()
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 4) {
            GridRow {
                Text("App").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                Text("CPU").foregroundStyle(.blue)
                Text("GPU").foregroundStyle(.orange)
                Text("RAM").foregroundStyle(.green)
            }
            .fontWeight(.semibold)
            ForEach(apps.isEmpty ? placeholders : apps) { app in
                GridRow {
                    Text(app.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    cell(app.cpu.map(share), isTop: app.cpu == topCPU, tint: .blue)
                    cell(share(app.gpu), isTop: app.gpu == topGPU, tint: .orange)
                    cell(app.memory.map { "\(gigabytes($0)) GB" }, isTop: app.memory == topMemory, tint: .green)
                }
            }
            .redacted(reason: apps.isEmpty ? .placeholder : [])
        }
        .font(.system(size: 11))
        .monospacedDigit()
    }

    private func share(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(1)))
    }

    private func cell(_ text: String?, isTop: Bool, tint: Color) -> some View {
        Text(text ?? "–")
            .foregroundStyle(isTop && text != nil ? tint : .secondary)
            .fontWeight(isTop ? .semibold : .regular)
            .fixedSize()
            .frame(minWidth: 44, alignment: .trailing)
    }
}
