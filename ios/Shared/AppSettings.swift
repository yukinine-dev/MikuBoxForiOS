import Foundation
import Combine

/// Port of DataStore (configurationStore). Backed by the shared App Group defaults so the
/// tunnel extension sees the same values.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    let defaults: UserDefaults

    init() { defaults = UserDefaults(suiteName: AppGroup.id) ?? .standard }

    private func get<T>(_ key: String, _ def: T) -> T { (defaults.object(forKey: key) as? T) ?? def }
    private func set(_ key: String, _ v: Any?) { objectWillChange.send(); defaults.set(v, forKey: key) }

    // MARK: Network / core (same defaults as Android DataStore)
    var remoteDns: String { get { get("remote_dns", "https://1.1.1.1/dns-query") } set { set("remote_dns", newValue) } }
    var directDns: String { get { get("direct_dns", "119.29.29.29") } set { set("direct_dns", newValue) } }
    var enableDnsRouting: Bool { get { get("enable_dns_routing", true) } set { set("enable_dns_routing", newValue) } }
    var enableFakeDns: Bool { get { get("enable_fakedns", false) } set { set("enable_fakedns", newValue) } }
    var mtu: Int { get { get("mtu", 9000) } set { set("mtu", newValue) } }
    var mixedPort: Int { get { get("mixed_port", 2080) } set { set("mixed_port", newValue) } }
    /// 0 panic, 1 warn, 2 info, 3 debug, 4 trace
    var logLevel: Int { get { get("log_level", 0) } set { set("log_level", newValue) } }
    /// 0 disable, 1 enable, 2 prefer, 3 only  (Android IPv6Mode)
    var ipv6Mode: Int { get { get("ipv6_mode", 2) } set { set("ipv6_mode", newValue) } }
    var trafficSniffing: Bool { get { get("traffic_sniffing", true) } set { set("traffic_sniffing", newValue) } }
    var resolveDestination: Bool { get { get("resolve_destination", false) } set { set("resolve_destination", newValue) } }
    var bypassLanInCore: Bool { get { get("bypass_lan_in_core", false) } set { set("bypass_lan_in_core", newValue) } }
    /// gvisor | mixed | system
    var tunImplementation: String { get { get("tun_implementation", "gvisor") } set { set("tun_implementation", newValue) } }
    var globalAllowInsecure: Bool { get { get("global_allow_insecure", false) } set { set("global_allow_insecure", newValue) } }
    var allowAccess: Bool { get { get("allow_access", false) } set { set("allow_access", newValue) } }
    var enableClashAPI: Bool { get { get("enable_clash_api", true) } set { set("enable_clash_api", newValue) } }
    var connectionTestURL: String { get { get("connection_test_url", "http://cp.cloudflare.com/") } set { set("connection_test_url", newValue) } }
    var rulesProvider: Int { get { get("rules_provider", 0) } set { set("rules_provider", newValue) } }
    var globalCustomConfig: String { get { get("global_custom_config", "") } set { set("global_custom_config", newValue) } }
    var autoConnect: Bool { get { get("auto_connect", false) } set { set("auto_connect", newValue) } }
    var showDirectSpeed: Bool { get { get("show_direct_speed", true) } set { set("show_direct_speed", newValue) } }
    var confirmProfileDelete: Bool { get { get("confirm_profile_delete", true) } set { set("confirm_profile_delete", newValue) } }

    // MARK: Appearance (Miku UI)
    /// "system" | "light" | "dark"
    var nightMode: String { get { get("night_mode", "system") } set { set("night_mode", newValue) } }
    var trueBlack: Bool { get { get("true_black", false) } set { set("true_black", newValue) } }
    /// accent colour (0 = default Miku teal), stored as 0xRRGGBB
    var accentHex: Int { get { get("accent_hex", 0) } set { set("accent_hex", newValue) } }
    var boldText: Bool { get { get("bold_text", false) } set { set("bold_text", newValue) } }
    /// 0.8 ... 1.3
    var fontScale: Double { get { get("font_scale", 1.0) } set { set("font_scale", newValue) } }
    var showSplash: Bool { get { get("show_splash", true) } set { set("show_splash", newValue) } }
    var themeColor: String { get { get("theme_color", "teal") } set { set("theme_color", newValue) } }
    var showSnowflakes: Bool { get { get("show_snowflakes", false) } set { set("show_snowflakes", newValue) } }
    var showQuickActions: Bool { get { get("show_quick_actions", true) } set { set("show_quick_actions", newValue) } }
    var doubleColumnProfiles: Bool { get { get("double_column_profile_list", false) } set { set("double_column_profile_list", newValue) } }
    var alwaysShowAddress: Bool { get { get("always_show_address", false) } set { set("always_show_address", newValue) } }
    var showBottomBar: Bool { get { get("show_bottom_bar", true) } set { set("show_bottom_bar", newValue) } }
    var randomBanner: Bool { get { get("banner_random", false) } set { set("banner_random", newValue) } }
    var bannerIndex: Int { get { get("banner_index", 0) } set { set("banner_index", newValue) } }
    var userName: String { get { get("user_name", "") } set { set("user_name", newValue) } }
    var hapticFeedback: Bool { get { get("haptic_feedback", true) } set { set("haptic_feedback", newValue) } }
}
