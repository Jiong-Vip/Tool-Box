import SwiftUI

struct AppStorageItem: Identifiable {
    let app: InstalledApp
    let bundleSize: Int64
    let dataSize: Int64
    var total: Int64 { bundleSize + dataSize }
    var id: String { app.bundleID }
}

struct StorageAnalysisView: View {
    @State private var items: [AppStorageItem] = []
    @State private var scanning = false
    @State private var progress: Double = 0
    @State private var filter: Filter = .user

    enum Filter: String, CaseIterable {
        case user = "用户"
        case troll = "巨魔"
        case all = "全部"
    }

    private var filtered: [AppStorageItem] {
        switch filter {
        case .user:
            return items.filter { $0.app.category == .user || $0.app.category == .sideloaded }
        case .troll:
            return items.filter { $0.app.category == .trollStore }
        case .all:
            return items
        }
    }

    private var totalSize: Int64 { filtered.reduce(0) { $0 + $1.total } }
    private var maxSize: Int64 { filtered.map(\.total).max() ?? 1 }

    var body: some View {
        List {
            Section {
                Picker("范围", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("合计（\(filtered.count) 个应用）")
                    Spacer()
                    Text(formatBytes(totalSize))
                        .font(.system(.body, design: .monospaced))
                }

                Button {
                    scan()
                } label: {
                    Label(scanning ? "扫描中…" : "重新扫描", systemImage: "arrow.clockwise")
                }
                .disabled(scanning)

                if scanning {
                    ProgressView(value: progress)
                }
            }

            Section("占用排行") {
                if filtered.isEmpty && !scanning {
                    Text("暂无数据").foregroundColor(.secondary)
                }
                ForEach(filtered) { item in
                    NavigationLink {
                        AppDetailView(app: item.app)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 10) {
                                if let icon = AppService.icon(bundleID: item.app.bundleID) {
                                    Image(uiImage: icon)
                                        .resizable()
                                        .frame(width: 32, height: 32)
                                        .clipShape(RoundedRectangle(cornerRadius: 7))
                                }
                                Text(item.app.name).lineLimit(1)
                                Spacer()
                                Text(formatBytes(item.total))
                                    .font(.system(.footnote, design: .monospaced))
                            }
                            UsageBar(
                                label: "占用",
                                fraction: maxSize > 0 ? Double(item.total) / Double(maxSize) : 0,
                                text: "本体 \(formatBytes(item.bundleSize)) · 数据 \(formatBytes(item.dataSize))",
                                color: .teal
                            )
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .glassBackground()
        .navigationTitle("存储分析")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if items.isEmpty { scan() }
        }
    }

    private func scan() {
        scanning = true
        progress = 0
        DispatchQueue.global(qos: .userInitiated).async {
            let apps = AppService.installedApps().filter { $0.category != .system }
            var result: [AppStorageItem] = []
            for (index, app) in apps.enumerated() {
                let bundle = app.bundleURL.map(directorySize) ?? 0
                let data = app.dataContainerURL.map(directorySize) ?? 0
                result.append(AppStorageItem(app: app, bundleSize: bundle, dataSize: data))
                if index % 5 == 0 {
                    let p = Double(index + 1) / Double(max(apps.count, 1))
                    DispatchQueue.main.async { progress = p }
                }
            }
            result.sort { $0.total > $1.total }
            DispatchQueue.main.async {
                items = result
                scanning = false
                progress = 1
                ToastCenter.shared.show("扫描完成 · 共 \(result.count) 个应用")
            }
        }
    }
}
