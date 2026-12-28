import SwiftUI
import UIKit

struct ToolsView: View {
    @AppStorage("appearanceMode") private var appearanceMode = "dark"

    var body: some View {
        NavigationStack {
            List {
                Section("外观") {
                    Picker("显示模式", selection: $appearanceMode) {
                        Text("深色").tag("dark")
                        Text("浅色").tag("light")
                        Text("跟随系统").tag("system")
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    NavigationLink {
                        BatteryView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("电池详情")
                                Text("健康度、循环次数、电压电流与原始数据")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "battery.75")
                        }
                    }
                    NavigationLink {
                        NetworkToolsView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("网络工具箱")
                                Text("批量延迟测试、DNS 查询、HTTP 延迟")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "network")
                        }
                    }
                    NavigationLink {
                        StorageAnalysisView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("存储分析")
                                Text("应用占用排行，本体与数据分开统计")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "internaldrive")
                        }
                    }
                    NavigationLink {
                        QuickActionsView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("快捷操作")
                                Text("Respring、注销、重启用户空间、清角标等")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "bolt")
                        }
                    }
                }
            }
            .navigationTitle("工具")
        }
    }
}

// MARK: - Quick actions

enum QuickAction {
    static func killProcess(named name: String, signal: Int32 = 15) -> Bool {
        for dict in JTProcessList() {
            guard (dict["name"] as? String) == name,
                  let pid = (dict["pid"] as? NSNumber)?.int32Value
            else { continue }
            var error: NSString?
            return JTKillProcess(pid, signal, &error)
        }
        return false
    }

}

struct QuickActionsView: View {
    @State private var confirm: Action?
    @State private var message: String?
    @State private var busy = false

    enum Action: String, Identifiable {
        case respring = "Respring"
        case logout = "注销"
        case userspace = "重启用户空间"
        var id: String { rawValue }

        var detail: String {
            switch self {
            case .respring:
                return "重启 SpringBoard 桌面，屏幕会黑一下回到锁屏，未保存的内容可能丢失。"
            case .logout:
                return "重启 backboardd（触摸与显示服务），效果类似注销后重新登录，屏幕会黑一下。"
            case .userspace:
                return "通过 launchctl 重启全部用户空间服务，比 Respring 更彻底。无 root 时可能因权限不足失败，失败会如实提示。"
            }
        }
    }

    var body: some View {
        List {
            Section("桌面与系统") {
                actionRow(.respring, icon: "arrow.triangle.2.circlepath",
                          subtitle: "重启 SpringBoard 桌面")
                actionRow(.logout, icon: "rectangle.portrait.and.arrow.right",
                          subtitle: "重启 backboardd，回到锁屏")
                actionRow(.userspace, icon: "power",
                          subtitle: "launchctl reboot userspace")
            }

            if busy {
                Section {
                    HStack {
                        ProgressView()
                        Text("执行中…").foregroundColor(.secondary)
                    }
                }
            }
        }
        .navigationTitle("快捷操作")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            confirm.map { "确认\($0.rawValue)？" } ?? "",
            isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
            titleVisibility: .visible
        ) {
            Button("执行", role: .destructive) {
                if let action = confirm { run(action) }
                confirm = nil
            }
            Button("取消", role: .cancel) { confirm = nil }
        } message: {
            Text(confirm?.detail ?? "")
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

    private func actionRow(_ action: Action, icon: String, subtitle: String) -> some View {
        Button {
            confirm = action
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(action.rawValue).foregroundColor(.primary)
                    Text(subtitle).font(.caption).foregroundColor(.secondary)
                }
            } icon: {
                Image(systemName: icon)
            }
        }
        .disabled(busy)
    }

    private func run(_ action: Action) {
        switch action {
        case .respring:
            if QuickAction.killProcess(named: "SpringBoard") {
                ToastCenter.shared.show("正在 Respring…")
            } else {
                message = "Respring 失败：找不到 SpringBoard 或权限不足"
            }
        case .logout:
            if QuickAction.killProcess(named: "backboardd") {
                ToastCenter.shared.show("正在注销…")
            } else {
                message = "注销失败：找不到 backboardd 或权限不足"
            }
        case .userspace:
            busy = true
            DispatchQueue.global(qos: .userInitiated).async {
                let code = JTSpawnAndWait("/bin/launchctl", ["reboot", "userspace"])
                DispatchQueue.main.async {
                    busy = false
                    if code == 0 {
                        ToastCenter.shared.show("正在重启用户空间…")
                    } else {
                        message = "重启用户空间失败（launchctl 退出码 \(code)），无 root 时通常权限不足。可以改用 Respring 或注销。"
                    }
                }
            }
        }
    }


}
