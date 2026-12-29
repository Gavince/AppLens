import SwiftUI
import AppKit

extension ContentView {
    var filteredOrphans: [OrphanItem] {
        var list = inv.orphans
        if let kf = ui.orphanKindFilter {
            list = list.filter { $0.kind == kf }
        }
        guard !ui.query.isEmpty else { return list }
        let q = ui.query.lowercased()
        return list.filter {
            $0.name.lowercased().contains(q)
                || $0.parent.lowercased().contains(q)
                || $0.url.path.lowercased().contains(q)
        }
    }

    var selectedOrphan: OrphanItem? {
        guard let id = ui.selectedOrphanID else { return nil }
        return inv.orphans.first { $0.id == id }
    }

    var orphanSelectionCount: Int { inv.orphans.filter { $0.checked }.count }
    var orphanSelectionSize: Int64 { inv.orphans.filter { $0.checked }.reduce(0) { $0 + $1.size } }

    var orphansArea: some View {
        VStack(spacing: 0) {
            CleanupDiscoveryBanner(language: language) { sendToSmartClean(inv.orphans.filter(\.checked).map(\.url.path)) }
            orphanHeader
            Divider().overlay(T.border1)
            orphanFilterBar
            Divider().overlay(T.border1)
            if filteredOrphans.isEmpty {
                ContentUnavailableView {
                    if inv.scanningOrphans {
                        ProgressView().controlSize(.regular)
                        Text(inv.orphanStatus.isEmpty ? "正在扫描残留目录…" : inv.orphanStatus)
                            .font(T.Font.body.weight(.medium))
                    } else {
                        Label(inv.orphans.isEmpty ? "资料库很干净" : "当前筛选下没有匹配项",
                              systemImage: inv.orphans.isEmpty ? "checkmark.seal" : "magnifyingglass")
                    }
                } description: {
                    Text(inv.scanningOrphans
                         ? "正在比对 ~/Library 中不再属于已安装应用的目录"
                         : (inv.orphans.isEmpty
                            ? "未发现超过设定阈值的孤儿残留目录"
                            : "试试切换顶部分类或清空搜索词"))
                }
            } else {
                List(filteredOrphans) { item in
                    orphanRow(item)
                        .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
            if orphanSelectionCount > 0 { orphanBar }
        }
        .frame(minWidth: 520)
        .background(T.bgBase)
    }

    private var orphanHeader: some View {
        HStack(spacing: 9) {
            Text("卸载残留").font(T.Font.bodyMedium.weight(.semibold)).foregroundStyle(T.text1)
            Text("\(filteredOrphans.count) 项 · 共 \(humanSize(filteredOrphans.reduce(0) { $0 + $1.size }))")
                .font(T.Font.caption).foregroundStyle(T.text3)
            Spacer(minLength: 6)
            Button("只选应用残留") {
                for i in inv.orphans.indices where inv.orphans[i].kind == .app {
                    inv.orphans[i].checked = true
                }
            }
            .buttonStyle(GhostButtonStyle())
            Button { inv.scanOrphans() } label: {
                Image(systemName: "arrow.clockwise").font(T.Font.caption.weight(.medium))
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(inv.scanningOrphans)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(T.layer1)
    }

    private var orphanFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                orphanKindChip("全部 (\(inv.orphans.count))", active: ui.orphanKindFilter == nil, tint: T.accent) {
                    ui.orphanKindFilter = nil
                }
                ForEach(LeftoverKind.allCases) { kind in
                    let count = inv.orphans.filter { $0.kind == kind }.count
                    let tint = Color(nsColor: nsColor(kind.tint))
                    orphanKindChip("\(kind.rawValue) \(count)", active: ui.orphanKindFilter == kind, tint: tint) {
                        ui.orphanKindFilter = (ui.orphanKindFilter == kind) ? nil : kind
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 7)
        }
        .background(T.layer1)
    }

    private func orphanKindChip(_ title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? tint : T.text2)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(active ? tint.opacity(0.14) : T.layer2, in: Capsule())
                .overlay(Capsule().strokeBorder(active ? tint.opacity(0.35) : T.border1, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func orphanRow(_ item: OrphanItem) -> some View {
        let tint = Color(nsColor: nsColor(item.kind.tint))
        let isInspecting = ui.selectedOrphanID == item.id
        return HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { item.checked },
                set: { v in
                    if let i = inv.orphans.firstIndex(where: { $0.id == item.id }) {
                        inv.orphans[i].checked = v
                    }
                }))
            .toggleStyle(.checkbox).labelsHidden().controlSize(.mini)

            Image(systemName: "folder.fill")
                .font(.system(size: 16))
                .foregroundStyle(tint.opacity(0.8))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(T.Font.bodyMedium).foregroundStyle(T.text1)
                    .lineLimit(1).truncationMode(.middle)
                Text("~/Library/\(item.parent)").font(T.Font.micro).foregroundStyle(T.text3).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(item.kind.rawValue)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(tint)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(tint.opacity(0.12), in: Capsule())
            Text(humanSize(item.size))
                .font(T.Font.caption.weight(.semibold)).monospacedDigit().foregroundStyle(T.text1)
                .frame(width: 66, alignment: .trailing)
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(isInspecting ? T.accent.opacity(0.08) : (item.checked ? T.accent.opacity(0.04) : Color.clear),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            ui.selectedOrphanID = item.id
            ui.orphanPreview = Inventory.previewChildren(of: item.url)
        }
        .contextMenu {
            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Divider()
            Button("加入忽略白名单") {
                inv.ignoreOrphan(item)
                if ui.selectedOrphanID == item.id { ui.selectedOrphanID = nil }
                showToast("已忽略「\(item.name)」，可在设置中恢复")
            }
        }
        .help(item.url.path)
    }

    private var orphanBar: some View {
        HStack(spacing: 10) {
            Text("已勾选 \(orphanSelectionCount) 项 · \(humanSize(orphanSelectionSize))")
                .font(T.Font.bodyMedium.weight(.semibold)).foregroundStyle(T.text1)
            Spacer()
            Button("取消勾选") { for i in inv.orphans.indices { inv.orphans[i].checked = false } }
                .buttonStyle(GhostButtonStyle())
            Button(CleanupRoute.batchTitle) { sendToSmartClean(inv.orphans.filter(\.checked).map(\.url.path)) }
                .buttonStyle(GhostButtonStyle(destructive: true))
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(T.layer1)
        .overlay(alignment: .top) { Divider().overlay(T.border1) }
    }
}
