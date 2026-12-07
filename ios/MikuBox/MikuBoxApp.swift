import SwiftUI
import BackgroundTasks

@main
struct MikuBoxApp: App {
    @StateObject private var store = Store.shared
    @StateObject private var vpn = VPNController.shared
    @StateObject private var updater = SubscriptionUpdater.shared
    @StateObject private var settings = AppSettings.shared
    @Environment(\.scenePhase) private var phase

    static let refreshTaskID = "top.uwu.mikubox.subscription-refresh"

    init() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskID, using: nil) { task in
            Self.handleRefresh(task as! BGAppRefreshTask)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store).environmentObject(vpn)
                .environmentObject(updater).environmentObject(settings)
                .preferredColorScheme(scheme)
                .mikuThemed()
                .onOpenURL { url in ImportRouter.shared.handle(url) }
                .task { await updater.runDueUpdates(connected: vpn.isConnected) }
        }
        .onChange(of: phase) { _, new in
            switch new {
            case .active: Task { await updater.runDueUpdates(connected: vpn.isConnected) }
            case .background: Self.scheduleRefresh()
            default: break
            }
        }
    }

    private var scheme: ColorScheme? {
        switch settings.nightMode { case "light": return .light; case "dark": return .dark; default: return nil }
    }

    static func scheduleRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    static func handleRefresh(_ task: BGAppRefreshTask) {
        scheduleRefresh()
        let work = Task { @MainActor in
            let n = await SubscriptionUpdater.shared.runDueUpdates(connected: VPNController.shared.isConnected)
            task.setTaskCompleted(success: n >= 0)
        }
        task.expirationHandler = { work.cancel() }
    }
}

/// Handles `mikubox://`, `clash://install-config?url=`, `sing-box://import-remote-profile?url=`,
/// and plain proxy links opened from other apps (same inputs as the Android intent filters).
@MainActor
final class ImportRouter: ObservableObject {
    static let shared = ImportRouter()
    @Published var pendingSubscription: (name: String, url: String)?
    @Published var message: String?

    func handle(_ url: URL) {
        let s = url.absoluteString
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let q = { (k: String) in comps?.queryItems?.first(where: { $0.name == k })?.value }
        switch url.scheme {
        case "clash", "clashmeta", "stash", "mikubox", "sing-box", "nekobox", "sn":
            if let u = q("url") ?? q("link") { pendingSubscription = (q("name") ?? "", u); return }
            fallthrough
        default:
            let g = Store.shared.groups.first { !$0.isSubscription } ?? Store.shared.groups[0]
            if let n = LinkParser.parse(s, groupID: g.id) { Store.shared.addNodes([n], to: g); message = n.displayName }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var settings: AppSettings
    @ObservedObject private var router = ImportRouter.shared
    @State private var tab = 0
    @State private var splash = AppSettings.shared.showSplash

    var body: some View {
        tabs
            .overlay { if splash { SplashView().transition(.opacity).zIndex(1) } }
            .task {
                try? await Task.sleep(nanoseconds: 1_100_000_000)
                withAnimation(.easeOut(duration: 0.45)) { splash = false }
            }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            ConfigurationView().tabItem { Label("Configuration", systemImage: "paperplane.fill") }.tag(0)
            GroupsView().tabItem { Label("Group", systemImage: "square.stack.3d.up.fill") }.tag(1)
            RouteView().tabItem { Label("Route", systemImage: "arrow.triangle.branch") }.tag(2)
            ToolsView().tabItem { Label("Tools", systemImage: "wrench.and.screwdriver.fill") }.tag(3)
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape.fill") }.tag(4)
        }
        .sheet(isPresented: Binding(get: { router.pendingSubscription != nil }, set: { if !$0 { router.pendingSubscription = nil } })) {
            if let p = router.pendingSubscription {
                GroupEditView(group: nil, presetName: p.name, presetLink: p.url)
            }
        }
        .alert("Imported", isPresented: Binding(get: { router.message != nil }, set: { if !$0 { router.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(router.message ?? "") }
    }
}


/// Launch splash: banner art + app name (uwu_banner_splash in the Android app).
struct SplashView: View {
    @Environment(\.miku) private var p
    var body: some View {
        ZStack {
            LinearGradient(colors: [p.primary.mix(.white, 0.1), p.primary.mix(.black, 0.35)], startPoint: .top, endPoint: .bottom)
            if UIImage(named: "banner_splash") != nil {
                Image("banner_splash").resizable().scaledToFill().opacity(0.45)
            }
            VStack(spacing: 8) {
                Spacer()
                Text("MikuBox").font(.system(size: 40, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Text("♪").font(.system(size: 28)).foregroundStyle(.white.opacity(0.8))
            }.padding(.bottom, 90)
        }
        .ignoresSafeArea()
    }
}
