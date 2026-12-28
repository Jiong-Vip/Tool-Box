import SwiftUI

struct ProcessInfoItem: Identifiable {
    let pid: Int32
    let ppid: Int32
    let uid: UInt32
    let status: Int32
    let name: String
    let path: String
    let residentSize: Int64
    let cpuTime: UInt64 // nanoseconds user+system
    let startTime: Date
    var cpuPercent: Double = 0

    var id: Int32 { pid }

    var statusText: String {
        switch status {
        case 1: return "空闲"
        case 2: return "运行"
        case 3: return "睡眠"
        case 4: return "停止"
        case 5: return "僵尸"
        default: return "状态 \(status)"
        }
    }

    var userText: String {
        switch uid {
        case 0: return "root"
        case 501: return "mobile"
        default: return "uid \(uid)"
        }
    }
}

final class ProcessViewModel: ObservableObject {
    @Published var processes: [ProcessInfoItem] = []
    @Published var autoRefresh = true

    private var previousCPU: [Int32: UInt64] = [:]
    private var previousDate: Date?
    private var timer: Timer?

    func start() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            guard let self, self.autoRefresh else { return }
            self.refresh()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        DispatchQueue.global(qos: .userInitiated).async {
            let raw = JTProcessList()
            let now = Date()
            DispatchQueue.main.async {
                let elapsed = self.previousDate.map { now.timeIntervalSince($0) } ?? 0
                var items: [ProcessInfoItem] = raw.compactMap { dict in
                    guard let pid = (dict["pid"] as? NSNumber)?.int32Value else { return nil }
                    let cpuTime = (dict["cpuTime"] as? NSNumber)?.uint64Value ?? 0
                    var percent = 0.0
                    if elapsed > 0, let prev = self.previousCPU[pid], cpuTime >= prev {
                        percent = Double(cpuTime - prev) / 1_000_000_000.0 / elapsed * 100.0
                    }
                    return ProcessInfoItem(
                        pid: pid,
                        ppid: (dict["ppid"] as? NSNumber)?.int32Value ?? 0,
                        uid: (dict["uid"] as? NSNumber)?.uint32Value ?? 0,
                        status: (dict["status"] as? NSNumber)?.int32Value ?? 0,
                        name: dict["name"] as? String ?? "",
                        path: dict["path"] as? String ?? "",
                        residentSize: (dict["residentSize"] as? NSNumber)?.int64Value ?? 0,
                        cpuTime: cpuTime,
                        startTime: Date(timeIntervalSince1970: (dict["startTime"] as? NSNumber)?.doubleValue ?? 0),
                        cpuPercent: min(percent, 999)
                    )
                }
                items.sort { $0.cpuPercent > $1.cpuPercent }
                self.previousCPU = Dictionary(uniqueKeysWithValues: items.map { ($0.pid, $0.cpuTime) })
                self.previousDate = now
                self.processes = items
            }
        }
    }
}

struct ProcessListView: View {
    @StateObject private var model = ProcessViewModel()
    @State private var search = ""
    @State private var sort: Sort = .cpu
    @State private var selected: ProcessInfoItem?

    enum Sort: String, CaseIterable {
        case cpu = "CPU"
        case memory = "内存"
        case name = "名称"
        case pid = "PID"
    }

    private var filtered: [ProcessInfoItem] {
        var list = model.processes
        if !search.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(search)
                    || String($0.pid) == search
                    || $0.path.localizedCaseInsensitiveContains(search)
            }
        }
        switch sort {
        case .cpu: list.sort { $0.cpuPercent > $1.cpuPercent }
        case .memory: list.sort { $0.residentSize > $1.residentSize }
        case .name: list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .pid: list.sort { $0.pid < $1.pid }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            List(filtered) { proc in
                Button {
                    selected = proc
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(proc.name.isEmpty ? "(无名)" : proc.name)
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            Text("PID \(proc.pid) · \(proc.userText) · \(proc.statusText)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(String(format: "%.1f%%", proc.cpuPercent))
                                .font(.system(.footnote, design: .monospaced))
                                .foregroundColor(proc.cpuPercent > 50 ? .red : .primary)
                            Text(proc.residentSize > 0 ? formatBytes(proc.residentSize) : "—")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("进程（\(model.processes.count)）")
            .searchable(text: $search, prompt: "名称、PID 或路径")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Picker("排序", selection: $sort) {
                        ForEach(Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Toggle(isOn: $model.autoRefresh) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    .toggleStyle(.button)
                }
            }
            .onAppear { model.start() }
            .onDisappear { model.stop() }
            .sheet(item: $selected) { proc in
                ProcessDetailView(proc: proc) {
                    model.refresh()
                }
            }
        }
    }
}

struct ProcessDetailView: View {
    let proc: ProcessInfoItem
    let onKilled: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var message: String?
    @State private var confirmSignal: Int32?

    private var isProtected: Bool {
        proc.pid <= 1 || proc.pid == ProcessInfo.processInfo.processIdentifier
    }

    var body: some View {
        NavigationStack {
            List {
                Section("信息") {
                    InfoRow(label: "名称", value: proc.name)
                    InfoRow(label: "PID", value: String(proc.pid), mono: true)
                    InfoRow(label: "父进程 PPID", value: String(proc.ppid), mono: true)
                    InfoRow(label: "用户", value: proc.userText)
                    InfoRow(label: "状态", value: proc.statusText)
                    InfoRow(label: "CPU 占用", value: String(format: "%.1f%%", proc.cpuPercent))
                    InfoRow(label: "内存", value: proc.residentSize > 0 ? formatBytes(proc.residentSize) : "不可读")
                    InfoRow(label: "启动时间", value: proc.startTime.formatted(date: .abbreviated, time: .standard))
                    if !proc.path.isEmpty {
                        InfoRow(label: "可执行路径", value: proc.path, mono: true)
                    }
                }

                Section {
                    Button {
                        confirmSignal = 15 // SIGTERM
                    } label: {
                        Label("结束进程（SIGTERM）", systemImage: "stop.circle")
                    }
                    .disabled(isProtected)

                    Button(role: .destructive) {
                        confirmSignal = 9 // SIGKILL
                    } label: {
                        Label("强制结束（SIGKILL）", systemImage: "xmark.octagon")
                    }
                    .disabled(isProtected)

                    if isProtected {
                        Text("该进程受保护，不可结束。")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    } else if proc.uid == 0 {
                        Text("root 进程可能因权限不足无法结束，失败时会显示原因。")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle(proc.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .alert("确认结束进程？", isPresented: Binding(
                get: { confirmSignal != nil },
                set: { if !$0 { confirmSignal = nil } }
            )) {
                Button("取消", role: .cancel) { confirmSignal = nil }
                Button("结束", role: .destructive) {
                    if let signal = confirmSignal { kill(signal) }
                    confirmSignal = nil
                }
            } message: {
                Text("\(proc.name)（PID \(proc.pid)）将被结束。系统关键进程被结束后可能触发注销或重启。")
            }
            .alert("提示", isPresented: Binding(
                get: { message != nil },
                set: { if !$0 { message = nil } }
            )) {
                Button("好", role: .cancel) { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
    }

    private func kill(_ signal: Int32) {
        var error: NSString?
        if JTKillProcess(proc.pid, signal, &error) {
            onKilled()
            dismiss()
        } else {
            message = "结束失败：\(error as String? ?? "未知错误")"
        }
    }
}
