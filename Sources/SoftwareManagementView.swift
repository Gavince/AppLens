import SwiftUI
import AppKit

enum SoftwareListFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case apps = "应用"
    case downloads = "安装文件"

    var id: Self { self }

    var includesApps: Bool { self == .all || self == .apps }
    var includesDownloads: Bool { self == .all || self == .downloads }
    var includesLaunch: Bool { self == .all }
}

struct SoftwareRemovalReview: Identifiable {
    let id = UUID()
    let plans: [SoftwareRemovalPlan]
}

extension ContentView {
    var softwareManagementToolbar: some View {
        HStack(spacing: 8) {
            Text("应用、安装文件及启动项可在「全部」中一起搜索")
                .font(.caption).foregroundStyle(T.text2).lineLimit(1)
            Spacer()
            Button("扫描范围", systemImage: "folder") { ui.showSoftwareCoverage = true }
                .buttonStyle(GhostButtonStyle())
                .popover(isPresented: $ui.showSoftwareCoverage, arrowEdge: .top) {
                    softwareCoveragePopover
                }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(T.layer1)
    }

    private var softwareCoveragePopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("软件扫描范围").font(.system(size: 13, weight: .semibold))
            Text("检查应用程序、下载目录及所选文件夹，最多向下查找四层。运行中的应用也会纳入清单。")
                .font(.system(size: 11.5)).foregroundStyle(T.text2)
            if let coverage = inv.softwareCoverage {
                ScrollView {
                    scanCoverageRows(coverage)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 180)
            }
            HStack {
                Button("添加文件夹…") {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    panel.prompt = "加入扫描"
                    if panel.runModal() == .OK, let url = panel.url { inv.setSoftwareRoot(url, included: true) }
                }
                .buttonStyle(GhostButtonStyle())
                if !inv.softwareExtraRoots.isEmpty {
                    Menu("移除自选范围") {
                        ForEach(inv.softwareExtraRoots, id: \.self) { path in
                            Button(path) { inv.setSoftwareRoot(URL(fileURLWithPath: path), included: false) }
                        }
                    }
                    .fixedSize()
                }
            }
        }
        .padding(14)
        .frame(width: 420)
    }

    var matchedSoftwareDownloads: [SoftwareDownload] {
        let query = ui.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return inv.softwareDownloads }
        let matches = filteredApps
        return inv.softwareDownloads.filter { item in
            [item.name, item.url.path, item.origin ?? ""].contains { $0.localizedCaseInsensitiveContains(query) }
                || matches.contains { item.looksRelated(to: $0) }
        }
    }

    var matchedSoftwareLaunchItems: [LaunchItem] {
        let query = ui.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return inv.launchItems }
        let matches = filteredApps
        return inv.launchItems.filter { item in
            [item.label, item.program, item.plist.path].contains { $0.localizedCaseInsensitiveContains(query) }
                || matches.contains { Inventory.launchMatches(item, app: $0) }
        }
    }

    @ViewBuilder
    func softwareCopyDetails(_ app: AppInfo) -> some View {
        let copies = inv.softwareCopies(of: app)
        let files = inv.softwareDownloads.filter { $0.looksRelated(to: app) }
        if !copies.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                Text("其他应用副本（\(copies.count)）").font(.system(size: 12, weight: .semibold))
                ForEach(copies) { copy in
                    VStack(alignment: .leading, spacing: 4) {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([copy.path])
                        } label: {
                            Label(copy.path.path, systemImage: "folder")
                                .font(.system(size: 10.5))
                                .lineLimit(1).truncationMode(.middle)
                        }
                        .buttonStyle(GhostButtonStyle())
                        Text(inv.softwareRunningPaths.contains(copy.id) ? "v\(copy.version) · 正在运行" : "v\(copy.version)")
                            .font(.system(size: 10.5)).foregroundStyle(T.text2)
                    }
                }
                Text("这些副本可能共用配置和数据。移除单个副本时会保留共用内容。")
                    .font(.system(size: 10.5)).foregroundStyle(T.text2)
            }
        }
        if !files.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("名称相近的安装文件（\(files.count)）").font(.system(size: 12, weight: .semibold))
                ForEach(Array(files.prefix(5))) { file in
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([file.url])
                    } label: {
                        Label(file.name, systemImage: "shippingbox")
                            .font(.system(size: 10.5)).lineLimit(1).truncationMode(.middle)
                    }
                    .buttonStyle(GhostButtonStyle())
                    .help(file.url.path)
                }
            }
        }
    }

    func softwareDownloadRow(_ item: SoftwareDownload) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "shippingbox").foregroundStyle(T.amber)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(item.url.path)
                    .font(.system(size: 10.5)).foregroundStyle(T.text2)
                    .lineLimit(1).truncationMode(.middle).help(item.url.path)
                if let origin = item.origin {
                    Text(origin).font(.system(size: 10.5)).foregroundStyle(T.text2)
                }
            }
            Spacer()
            Text(humanSize(item.bytes)).font(.system(size: 11)).monospacedDigit()
            Button("访达") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                .buttonStyle(GhostButtonStyle())
            Button("清理文件") { previewSoftwareDownload(item) }
                .buttonStyle(GhostButtonStyle())
        }
        .selectionDisabled()
    }

    func softwareLaunchRow(_ item: LaunchItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "bolt").foregroundStyle(T.purple)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.label).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                if let app = inv.linkedApp(for: item) {
                    Text(app.name + " · " + item.scope.rawValue)
                        .font(.system(size: 10.5)).foregroundStyle(T.text2)
                } else {
                    Text("归属待确认 · " + item.scope.rawValue)
                        .font(.system(size: 10.5)).foregroundStyle(T.text2)
                }
                Text(item.plist.path).font(.system(size: 10.5)).foregroundStyle(T.text2)
                    .lineLimit(1).truncationMode(.middle).help(item.plist.path)
            }
            Spacer()
            if item.running {
                Text("正在运行").font(.system(size: 10.5)).foregroundStyle(T.green)
            }
            Button("查看启动项") {
                ui.query = ""
                ui.launchFilter = .all
                ui.selectedLaunchID = item.id
                ui.viewMode = .launch
            }
            .buttonStyle(GhostButtonStyle())
        }
        .selectionDisabled()
    }

    private func previewSoftwareDownload(_ item: SoftwareDownload) {
        let row = CleanupPreviewItem(url: item.url, name: item.name, bytes: item.bytes,
                                     reason: "发现 \(item.format) 安装文件。",
                                     impact: "移走的是安装文件。已安装的应用会继续保留。")
        ui.cleanupPreview = CleanupPreview(title: "清理安装文件", items: [row]) {
            let result = Trash.moveToTrash([(item.url, item.bytes)]) { url in
                SoftwarePathIdentity(url, directory: item.isDirectory) == item.identity
            }
            showCleanupResult(result, title: "清理安装文件")
            inv.scan()
        }
    }

    func requestAppRemoval(_ apps: [AppInfo]) {
        guard !apps.isEmpty, !ui.checkingSoftwareRemoval else { return }
        ui.checkingSoftwareRemoval = true
        DispatchQueue.global(qos: .userInitiated).async {
            let plans = apps.map { SoftwareRemovalPlan(app: $0, route: SoftwareRegistry.removalRoute(for: $0)) }
            DispatchQueue.main.async {
                ui.checkingSoftwareRemoval = false
                if plans.allSatisfy({ $0.route.canTrash }) {
                    confirmSoftwareRemoval(plans)
                } else {
                    ui.softwareRemovalReview = SoftwareRemovalReview(plans: plans)
                }
            }
        }
    }

    private func confirmSoftwareRemoval(_ plans: [SoftwareRemovalPlan]) {
        let apps = plans.filter { $0.route.canTrash }.map(\.app)
        guard let first = apps.first else { return }
        ui.approvedSoftwareRemoval = apps
        if apps.count == 1 {
            ui.pending = first
            ui.confirmDelete = true
        } else {
            ui.confirmBatch = true
        }
    }

    func softwareRemovalSheet(_ review: SoftwareRemovalReview) -> some View {
        let eligible = review.plans.filter { $0.route.canTrash }.count
        return VStack(alignment: .leading, spacing: 13) {
            Text("卸载方式").font(.system(size: 17, weight: .semibold))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(review.plans) { plan in
                        softwareRemovalRow(plan)
                        Divider()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 105, idealHeight: min(350, CGFloat(review.plans.count * 125)), maxHeight: 350)
            HStack {
                Spacer()
                Button("完成") { ui.softwareRemovalReview = nil }
                    .keyboardShortcut(.cancelAction)
                if eligible > 0 {
                    Button("查看 \(eligible) 项废纸篓移除确认") {
                        ui.queuedSoftwareRemoval = review.plans
                        ui.softwareRemovalReview = nil
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 565)
    }

    func confirmQueuedSoftwareRemoval() {
        guard let plans = ui.queuedSoftwareRemoval else { return }
        ui.queuedSoftwareRemoval = nil
        confirmSoftwareRemoval(plans)
    }

    @ViewBuilder
    private func softwareRemovalRow(_ plan: SoftwareRemovalPlan) -> some View {
        Text(plan.app.name).font(.system(size: 13, weight: .semibold))
        Text(plan.app.path.path).font(.system(size: 11)).foregroundStyle(T.text2).textSelection(.enabled)
        Text(plan.route.title).font(.system(size: 11.5, weight: .semibold))
        Button("在访达定位应用") { NSWorkspace.shared.activateFileViewerSelecting([plan.app.path]) }
            .buttonStyle(GhostButtonStyle())
        switch plan.route {
        case .homebrew(let command):
            Text(command).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
            Button("复制卸载命令") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                showToast("已复制 Homebrew 卸载命令")
            }
            .buttonStyle(GhostButtonStyle())
        case .vendor(let tools):
            ForEach(tools, id: \.path) { tool in
                Button("在访达查看 \(tool.lastPathComponent)") {
                    NSWorkspace.shared.activateFileViewerSelecting([tool])
                }
                .buttonStyle(GhostButtonStyle())
            }
        case .package(let ids):
            Text("此路径有 macOS 安装收据。请根据厂商说明卸载，处理后再刷新软件清单。")
                .font(.system(size: 11)).foregroundStyle(T.text2)
            Text(ids.joined(separator: " · ")).font(.system(size: 10.5)).textSelection(.enabled)
        case .review(let explanation):
            Text(explanation).font(.system(size: 11)).foregroundStyle(T.text2)
        case .trash:
            Text("可在确认后移除这一份应用。").font(.system(size: 11)).foregroundStyle(T.text2)
        }
    }
}
