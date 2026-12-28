import SwiftUI
import UIKit
import Charts

struct BatteryView: View {
    @State private var props: [String: Any] = [:]
    @State private var timer: Timer?
    @State private var history: [BatterySample] = []

    private func number(_ key: String) -> Double? {
        (props[key] as? NSNumber)?.doubleValue
    }

    private func bool(_ key: String) -> Bool {
        (props[key] as? NSNumber)?.boolValue ?? false
    }

    private var designCapacity: Double? { number("DesignCapacity") }
    private var maxCapacity: Double? { number("AppleRawMaxCapacity") ?? number("NominalChargeCapacity") }
    private var currentCapacity: Double? { number("AppleRawCurrentCapacity") }
    private var healthPercent: Double? {
        guard let design = designCapacity, let maxCap = maxCapacity, design > 0 else { return nil }
        return maxCap / design * 100
    }
    private var chargePercent: Double? {
        if let current = currentCapacity, let maxCap = maxCapacity, maxCap > 0 {
            return current / maxCap * 100
        }
        return number("CurrentCapacity")
    }
    private var voltage: Double? { number("Voltage").map { $0 / 1000 } }
    private var amperage: Double? { number("Amperage") ?? number("InstantAmperage") }
    private var power: Double? {
        guard let v = voltage, let a = amperage else { return nil }
        return v * a / 1000
    }
    private var adapterWatts: Double? {
        (props["AdapterDetails"] as? [String: Any])?["Watts"] as? NSNumber != nil
            ? ((props["AdapterDetails"] as? [String: Any])?["Watts"] as? NSNumber)?.doubleValue
            : nil
    }

    var body: some View {
        List {
                Section {
                    VStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .stroke(Color.secondary.opacity(0.2), lineWidth: 16)
                            Circle()
                                .trim(from: 0, to: CGFloat(min(max((chargePercent ?? 0) / 100, 0), 1)))
                                .stroke(bool("IsCharging") ? Color.green : Color.teal,
                                        style: StrokeStyle(lineWidth: 16, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            VStack(spacing: 2) {
                                Text(chargePercent.map { String(format: "%.0f%%", $0) } ?? "—")
                                    .font(.system(size: 40, weight: .bold, design: .rounded))
                                Text(stateText)
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .frame(width: 170, height: 170)
                        .animation(.easeInOut, value: chargePercent)

                        if let health = healthPercent {
                            HStack(spacing: 6) {
                                Text("健康度")
                                    .foregroundColor(.secondary)
                                Text(String(format: "%.1f%%", health))
                                    .fontWeight(.semibold)
                                    .foregroundColor(health >= 80 ? .green : .orange)
                                if let cycles = number("CycleCount") {
                                    Text("· 循环 \(Int(cycles)) 次")
                                        .foregroundColor(.secondary)
                                }
                            }
                            .font(.subheadline)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }

                Section("容量") {
                    if let v = designCapacity {
                        InfoRow(label: "设计容量", value: "\(Int(v)) mAh")
                    }
                    if let v = maxCapacity {
                        InfoRow(label: "满充容量", value: "\(Int(v)) mAh")
                    }
                    if let v = currentCapacity {
                        InfoRow(label: "当前电量", value: "\(Int(v)) mAh")
                    }
                    if let v = number("CycleCount") {
                        InfoRow(label: "循环次数", value: "\(Int(v))")
                    }
                }

                Section("电气") {
                    if let v = voltage {
                        InfoRow(label: "电压", value: String(format: "%.3f V", v))
                    }
                    if let v = amperage {
                        InfoRow(label: "电流", value: "\(Int(v)) mA")
                    }
                    if let v = power {
                        InfoRow(label: "功率", value: String(format: "%.2f W", v))
                    }
                    if let v = number("Temperature") {
                        InfoRow(label: "温度", value: String(format: "%.1f °C", v / 100))
                    }
                    if let watts = adapterWatts {
                        InfoRow(label: "充电器功率", value: "\(Int(watts)) W")
                    }
                    InfoRow(label: "外接电源", value: bool("ExternalConnected") ? "已连接" : "未连接")
                    InfoRow(label: "充满", value: bool("FullyCharged") ? "是" : "否")
                    if let minutes = number("TimeRemaining"), minutes > 0, minutes < 10000 {
                        InfoRow(label: bool("IsCharging") ? "预计充满" : "预计剩余",
                                value: "\(Int(minutes) / 60) 小时 \(Int(minutes) % 60) 分")
                    }
                }

                if let serial = props["BatterySerialNumber"] as? String, !serial.isEmpty {
                    Section("标识") {
                        InfoRow(label: "电池序列号", value: serial, mono: true)
                    }
                }

                Section("历史记录") {
                    if history.count < 2 {
                        Text("采样中…每次打开电池页会记录一次（间隔至少 30 分钟），积累后显示电量与健康度曲线。已记录 \(history.count) 条。")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    } else {
                        Chart(history) { sample in
                            LineMark(
                                x: .value("时间", sample.date),
                                y: .value("电量", sample.level)
                            )
                            .foregroundStyle(Color.teal)
                            .interpolationMethod(.catmullRom)
                            LineMark(
                                x: .value("时间", sample.date),
                                y: .value("健康度", sample.health)
                            )
                            .foregroundStyle(Color.orange)
                            .interpolationMethod(.catmullRom)
                        }
                        .chartYScale(domain: 0...105)
                        .frame(height: 180)
                        HStack(spacing: 16) {
                            Label("电量", systemImage: "circle.fill")
                                .foregroundColor(.teal).font(.caption)
                            Label("健康度", systemImage: "circle.fill")
                                .foregroundColor(.orange).font(.caption)
                            Spacer()
                            Text("\(history.count) 条记录")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    if let last = history.last {
                        InfoRow(label: "最近采样",
                                value: last.date.formatted(date: .abbreviated, time: .shortened))
                        InfoRow(label: "采样时循环次数", value: "\(last.cycles)")
                    }
                    if !history.isEmpty {
                        Button(role: .destructive) {
                            history = []
                            UserDefaults.standard.removeObject(forKey: BatterySample.storageKey)
                            ToastCenter.shared.show("电池历史已清除")
                        } label: {
                            Label("清除历史记录", systemImage: "trash")
                        }
                    }
                }

                Section("全部原始数据（点按复制）") {
                    ForEach(props.keys.sorted(), id: \.self) { key in
                        InfoRow(label: key, value: describe(props[key]), mono: true)
                    }
                }
            }
            .glassBackground()
            .navigationTitle("电池详情")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        refresh()
                        ToastCenter.shared.show("电池数据已刷新")
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .onAppear {
                UIDevice.current.isBatteryMonitoringEnabled = true
                refresh()
                timer?.invalidate()
                timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
                    refresh()
                }
            }
        .onDisappear {
            timer?.invalidate()
            timer = nil
        }
    }

    private var stateText: String {
        if bool("FullyCharged") { return "已充满" }
        if bool("IsCharging") { return "充电中" }
        if bool("ExternalConnected") { return "已连接电源" }
        return "放电中"
    }

    private func refresh() {
        props = JTBatteryProperties()
        recordSampleIfNeeded()
    }

    private func recordSampleIfNeeded() {
        if history.isEmpty {
            history = BatterySample.load()
        }
        guard let level = chargePercent, let health = healthPercent else { return }
        let cycles = Int(number("CycleCount") ?? 0)
        if let last = history.last,
           Date().timeIntervalSince(last.date) < 1800,
           last.cycles == cycles {
            return
        }
        history.append(BatterySample(date: Date(), level: level, health: health, cycles: cycles))
        if history.count > 1000 {
            history.removeFirst(history.count - 1000)
        }
        BatterySample.save(history)
    }

    private func describe(_ value: Any?) -> String {
        switch value {
        case let number as NSNumber:
            return number.stringValue
        case let string as String:
            return string
        case let dict as [String: Any]:
            return dict.keys.sorted()
                .map { "\($0)=\(describe(dict[$0]))" }
                .joined(separator: ", ")
        case let array as [Any]:
            return array.map { describe($0) }.joined(separator: ", ")
        case let data as Data:
            return data.map { String(format: "%02x", $0) }.joined()
        default:
            return String(describing: value ?? "nil")
        }
    }
}


struct BatterySample: Identifiable, Codable {
    var id = UUID()
    let date: Date
    let level: Double
    let health: Double
    let cycles: Int

    static let storageKey = "batteryHistory"

    static func load() -> [BatterySample] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([BatterySample].self, from: data)
        else { return [] }
        return decoded
    }

    static func save(_ samples: [BatterySample]) {
        if let data = try? JSONEncoder().encode(samples) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
