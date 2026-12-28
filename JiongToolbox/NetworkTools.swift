import SwiftUI
import Network
import Darwin

enum NetworkProbe {
    /// TCP connect latency in milliseconds, nil on failure/timeout.
    static func tcpLatency(host: String, port: UInt16, timeout: TimeInterval = 3) async -> Double? {
        await withCheckedContinuation { continuation in
            let connection = NWConnection(
                host: NWEndpoint.Host(host),
                port: NWEndpoint.Port(rawValue: port) ?? 443,
                using: .tcp
            )
            let start = Date()
            var finished = false
            let finish: (Double?) -> Void = { value in
                if finished { return }
                finished = true
                connection.cancel()
                continuation.resume(returning: value)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    finish(Date().timeIntervalSince(start) * 1000)
                case .failed, .cancelled:
                    finish(nil)
                default:
                    break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                finish(nil)
            }
        }
    }

    static func dnsLookup(host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else {
            return []
        }
        defer { freeaddrinfo(result) }
        var addresses: [String] = []
        var pointer: UnsafeMutablePointer<addrinfo>? = first
        while let current = pointer {
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(current.pointee.ai_addr, current.pointee.ai_addrlen,
                           &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: buffer)
                if !addresses.contains(ip) { addresses.append(ip) }
            }
            pointer = current.pointee.ai_next
        }
        return addresses
    }

    static func httpLatency(urlString: String) async -> (ms: Double, status: Int)? {
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let start = Date()
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            let ms = Date().timeIntervalSince(start) * 1000
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            return (ms, status)
        } catch {
            return nil
        }
    }
}

struct LatencyTarget: Identifiable, Codable, Hashable {
    var id = UUID()
    var host: String
    var port: Int = 443
}

struct NetworkToolsView: View {
    @State private var targets: [LatencyTarget] = []
    @State private var results: [UUID: Double?] = [:]
    @State private var testing = false
    @State private var newHost = ""
    @State private var dnsHost = ""
    @State private var dnsResults: [String] = []
    @State private var dnsDone = false
    @State private var httpURL = "https://www.google.com"
    @State private var httpResult: String?
    @State private var httpTesting = false

    private let storageKey = "latencyTargets"

    var body: some View {
        List {
            Section("批量延迟测试（TCP 连接）") {
                ForEach(targets) { target in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(target.host).lineLimit(1)
                            Text("端口 \(target.port)")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        if testing && results[target.id] == nil {
                            ProgressView()
                        } else if let entry = results[target.id] {
                            if let ms = entry {
                                Text(String(format: "%.0f ms", ms))
                                    .font(.system(.body, design: .monospaced))
                                    .foregroundColor(ms < 100 ? .green : (ms < 300 ? .orange : .red))
                            } else {
                                Text("超时").foregroundColor(.red)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    targets.remove(atOffsets: offsets)
                    saveTargets()
                }

                HStack {
                    TextField("添加域名或 IP，如 example.com", text: $newHost)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("添加") {
                        let host = newHost.trimmingCharacters(in: .whitespaces)
                        guard !host.isEmpty else { return }
                        targets.append(LatencyTarget(host: host))
                        newHost = ""
                        saveTargets()
                    }
                    .disabled(newHost.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                Button {
                    runBatch()
                } label: {
                    Label(testing ? "测试中…" : "开始测试", systemImage: "speedometer")
                }
                .disabled(testing || targets.isEmpty)
            }

            Section("DNS 查询") {
                HStack {
                    TextField("域名，如 example.com", text: $dnsHost)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("查询") { runDNS() }
                        .disabled(dnsHost.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if dnsDone {
                    if dnsResults.isEmpty {
                        Text("解析失败").foregroundColor(.red)
                    } else {
                        ForEach(dnsResults, id: \.self) { ip in
                            InfoRow(label: ip.contains(":") ? "IPv6" : "IPv4", value: ip, mono: true)
                        }
                    }
                }
            }

            Section("HTTP 延迟") {
                TextField("URL", text: $httpURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button {
                    runHTTP()
                } label: {
                    Label(httpTesting ? "测试中…" : "测试 HTTP 响应", systemImage: "globe")
                }
                .disabled(httpTesting)
                if let httpResult {
                    Text(httpResult).font(.system(.body, design: .monospaced))
                }
            }
        }
        .glassBackground()
        .navigationTitle("网络工具箱")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { loadTargets() }
    }

    private func loadTargets() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([LatencyTarget].self, from: data) {
            targets = decoded
        } else {
            targets = [
                LatencyTarget(host: "www.google.com"),
                LatencyTarget(host: "www.cloudflare.com"),
                LatencyTarget(host: "www.apple.com"),
                LatencyTarget(host: "github.com"),
            ]
            saveTargets()
        }
    }

    private func saveTargets() {
        if let data = try? JSONEncoder().encode(targets) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    private func runBatch() {
        testing = true
        results = [:]
        let snapshot = targets
        Task {
            await withTaskGroup(of: (UUID, Double?).self) { group in
                for target in snapshot {
                    group.addTask {
                        let ms = await NetworkProbe.tcpLatency(
                            host: target.host, port: UInt16(clamping: target.port))
                        return (target.id, ms)
                    }
                }
                for await (id, ms) in group {
                    await MainActor.run { results[id] = ms }
                }
            }
            await MainActor.run {
                testing = false
                ToastCenter.shared.show("延迟测试完成")
            }
        }
    }

    private func runDNS() {
        let host = dnsHost.trimmingCharacters(in: .whitespaces)
        dnsDone = false
        DispatchQueue.global(qos: .userInitiated).async {
            let ips = NetworkProbe.dnsLookup(host: host)
            DispatchQueue.main.async {
                dnsResults = ips
                dnsDone = true
            }
        }
    }

    private func runHTTP() {
        httpTesting = true
        httpResult = nil
        let url = httpURL.trimmingCharacters(in: .whitespaces)
        Task {
            let result = await NetworkProbe.httpLatency(urlString: url)
            await MainActor.run {
                httpTesting = false
                if let result {
                    httpResult = String(format: "%.0f ms · HTTP %d", result.ms, result.status)
                } else {
                    httpResult = "请求失败或超时"
                }
            }
        }
    }
}
