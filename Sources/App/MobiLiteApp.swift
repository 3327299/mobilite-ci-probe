import SwiftUI

@main
struct MobiLiteApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

struct RootView: View {
    @StateObject private var model = AppModel()

    var body: some View {
        TabView {
            VersionsView(model: model, registry: model.registry, auth: model.auth)
                .tabItem { Label("版本", systemImage: "square.stack.3d.up") }

            SettingsView(model: model, auth: model.auth)
                .tabItem { Label("设置", systemImage: "gearshape") }

            DiagnosticsView(model: model)
                .tabItem { Label("诊断", systemImage: "stethoscope") }

            LogView(log: Log.shared, model: model)
                .tabItem { Label("日志", systemImage: "text.alignleft") }
        }
    }
}
