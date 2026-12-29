import SwiftUI
import AppKit

extension ContentView {
    var storageDiagnosis: some View {
        let comparisons = SpaceSource.allCases.compactMap { source -> (from: SpaceScan, to: SpaceScan)? in
            let scans = inv.spaceHistory.filter { $0.source == source }
            guard let newest = scans.last,
                  let scope = inv.spaceCoverage[source], newest.coverage.roots == scope.roots,
                  !scope.scanned.isEmpty || !scope.missing.isEmpty else { return nil }
            let earlier = scans.dropLast().filter { $0.coverage.roots == newest.coverage.roots }
            let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: newest.date) ?? newest.date
            let previous = ui.compareStorageWeek
                ? earlier.last { $0.date <= weekAgo }
                : earlier.last
            guard let previous else { return nil }
            return (previous, newest)
        }
        let changes = comparisons.flatMap { $0.to.changes(since: $0.from) }
            .sorted { abs($0.bytes) > abs($1.bytes) }
        let scanning = inv.scanning || inv.scanningDevCaches || inv.scanningProjects || inv.scanningModels

        return SurfaceCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                diskHistory
                Divider()
                HStack {
                    Label("目录变化", systemImage: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Picker("比较范围", selection: $ui.compareStorageWeek) {
                        Text("上次扫描").tag(false)
                        Text("一周基准").tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 166)
                    if inv.scanningSpace {
                        SpaceScanButtons(inv: inv)
                    } else {
                        Button("扫描目录", systemImage: "arrow.clockwise") { inv.scanSpaceSources() }
                            .buttonStyle(GhostButtonStyle())
                            .disabled(scanning)
                    }
                }
                if changes.isEmpty {
                    Text(inv.spacePaused ? "目录扫描已暂停" : scanning ? "正在盘点项目、开发缓存和模型目录…" : comparisons.isEmpty
                         ? "需要同一扫描范围的两次记录才能显示变化。"
                         : "可比较的目录中，暂无达到 10 MiB 的单项变化。")
                        .font(T.Font.caption)
                        .foregroundStyle(T.text2)
                } else {
                    ForEach(Array(changes.prefix(6))) { change in
                        storageChangeRow(change)
                    }
                }
                if !inv.growingApps.isEmpty {
                    Divider()
                    spaceGrowthSection
                }
                DisclosureGroup("扫描覆盖范围") {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(SpaceSource.allCases) { source in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(source.title).font(T.Font.caption.weight(.semibold))
                                if let coverage = inv.spaceCoverage[source] {
                                    scanCoverageRows(coverage)
                                } else {
                                    Text("等待首次扫描").font(T.Font.caption).foregroundStyle(T.text2)
                                }
                            }
                        }
                    }
                    .padding(.top, 7)
                }
                .font(T.Font.caption.weight(.medium))
            }
        }
    }

    private func storageChangeRow(_ change: SpaceChange) -> some View {
        let times = "\(change.from.formatted(date: .abbreviated, time: .shortened)) → \(change.to.formatted(date: .abbreviated, time: .shortened))"
        let size = (change.bytes > 0 ? "+" : "−") + humanSize(abs(change.bytes))
        return storageRow(change.item, detail: "\(change.source.title) · \(times)", size: size,
                          tint: change.bytes > 0 ? T.amber : T.green)
    }

    private func storageRow(_ item: SpaceScanItem, detail: String, size: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(T.Font.bodyMedium.weight(.semibold))
                Text((item.path as NSString).abbreviatingWithTildeInPath)
                    .font(T.Font.micro)
                    .foregroundStyle(T.text2)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(item.path)
                Text(detail)
                    .font(T.Font.micro)
                    .foregroundStyle(T.text2)
            }
            Spacer()
            Text(size)
                .font(T.Font.bodyMedium.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
            let url = URL(fileURLWithPath: item.path)
            if FileManager.default.fileExists(atPath: url.path) {
                Button("在访达中显示", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                .labelStyle(.iconOnly)
                .buttonStyle(GhostButtonStyle())
                .help("在访达中显示")
            }
        }
    }

    func scanCoverageRows(_ coverage: ScanCoverage) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(coverage.roots, id: \.self) { root in
                let failed = coverage.unreadable.contains { $0 == root || $0.hasPrefix(root + "/") }
                let status = coverage.scanned.contains(root)
                    ? (failed ? "部分读取" : "已扫描")
                    : (coverage.missing.contains(root) ? "目录不存在" : "未能读取")
                coverageRow(status, path: root, warning: failed || status == "未能读取")
            }
            ForEach(coverage.unreadable.subtracting(coverage.roots).sorted(), id: \.self) { path in
                coverageRow("未能读取", path: path, warning: true)
            }
        }
    }

    private func coverageRow(_ status: String, path: String, warning: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(status).foregroundStyle(warning ? T.amber : T.text2)
            Text(path)
                .foregroundStyle(T.text2)
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(path)
        }
        .font(T.Font.micro)
    }
}

struct SpaceScanButtons: View {
    @ObservedObject var inv: Inventory

    var body: some View {
        HStack(spacing: 6) {
            Button(inv.spacePaused ? "继续" : "暂停") { inv.toggleSpacePause() }
            Button("取消") { inv.cancelSpaceScans() }
        }
        .controlSize(.small)
        .help("控制项目依赖、开发缓存和本地模型扫描")
    }
}
