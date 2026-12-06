import SwiftUI

struct AboutView: View {
    @Environment(\.miku) private var p
    var body: some View {
        List {
            Section {
                VStack(spacing: 6) {
                    Text("MikuBox").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(p.primary)
                    Text("An iOS universal proxy toolchain powered by sing-box").font(.footnote).multilineTextAlignment(.center)
                    Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.6.2")")
                        .font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            Section("Links") {
                Link(destination: URL(string: "https://github.com/HatsuneMikuUwU/MikuBoxForAndroid")!) { Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right") }
                Link(destination: URL(string: "https://t.me/uwuowoumuchannel")!) { Label("Telegram", systemImage: "paperplane") }
            }
            Section("Credits") {
                Text("sing-box · SagerNet/sing-box")
                Text("NekoBoxForAndroid · MatsuriDayo")
                Text("SagerNet · shadowsocks-android")
            }
            Section { Text("Licensed under GPL-3.0").font(.footnote).foregroundStyle(.secondary) }
        }
        .scrollContentBackground(.hidden).background(p.surface)
        .navigationTitle("About").navigationBarTitleDisplayMode(.inline)
    }
}
