import SwiftUI
import UIKit

@main
struct JiongToolboxApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @State private var selection = 0
    @AppStorage("appearanceMode") private var appearanceMode = "dark"

    private var colorScheme: ColorScheme? {
        switch appearanceMode {
        case "light": return .light
        case "system": return nil
        default: return .dark
        }
    }

    private let tabs: [(title: String, icon: String)] = [
        ("应用", "square.grid.2x2"),
        ("进程", "cpu"),
        ("网络", "network"),
        ("设备", "iphone"),
        ("工具", "wrench.and.screwdriver"),
    ]

    var body: some View {
        TabView(selection: $selection) {
            AppManagerView().tag(0)
            ProcessListView().tag(1)
            NetworkToolsView().tag(2)
            DeviceInfoView().tag(3)
            ToolsView().tag(4)
        }
        .tint(.teal)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            capsuleTabBar
        }
        .toastOverlay()
        .preferredColorScheme(colorScheme)
    }

    private var capsuleTabBar: some View {
        HStack(spacing: 4) {
            ForEach(Array(tabs.enumerated()), id: \.offset) { index, tab in
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        selection = index
                    }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 18, weight: selection == index ? .semibold : .regular))
                        Text(tab.title)
                            .font(.caption2.weight(selection == index ? .semibold : .regular))
                    }
                    .foregroundColor(selection == index ? .teal : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if selection == index {
                            Capsule()
                                .fill(Color.teal.opacity(0.16))
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay {
            Capsule()
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.12), radius: 16, y: 6)
        .padding(.horizontal, 20)
        .padding(.bottom, 6)
    }
}
