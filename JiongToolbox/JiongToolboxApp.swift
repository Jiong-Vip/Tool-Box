import SwiftUI

@main
struct JiongToolboxApp: App {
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
            BatteryView()
                .tabItem { Label("电池", systemImage: "battery.75") }
            DeviceInfoView()
                .tabItem { Label("设备", systemImage: "iphone") }
        }
        .tint(.teal)
    }
}
