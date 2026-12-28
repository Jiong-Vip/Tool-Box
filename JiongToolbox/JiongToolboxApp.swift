import SwiftUI
import UIKit

@main
struct JiongToolboxApp: App {
    init() {
        // Opaque tab bar so list content does not show through at the bottom.
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        TabView {
            AppManagerView()
                .tabItem { Label("应用", systemImage: "square.grid.2x2") }
            ProcessListView()
                .tabItem { Label("进程", systemImage: "cpu") }
            DeviceInfoView()
                .tabItem { Label("设备", systemImage: "iphone") }
            ToolsView()
                .tabItem { Label("工具", systemImage: "wrench.and.screwdriver") }
        }
        .tint(.teal)
        .toastOverlay()
    }
}
