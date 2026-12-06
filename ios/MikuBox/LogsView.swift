import SwiftUI

struct LogsView: View {
    @Environment(\.miku) private var p
    @State private var text = ""
    @State private var timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(text.isEmpty ? "No logs yet. Connect to see sing-box output." : text)
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(p.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12).textSelection(.enabled)
                Color.clear.frame(height: 1).id("end")
            }
            .onChange(of: text) { _, _ in proxy.scrollTo("end") }
        }
        .background(p.surface)
        .navigationTitle("Logs").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { UIPasteboard.general.string = text } label: { Label("Copy", systemImage: "doc.on.doc") }
                    ShareLink(item: text) { Label("Share", systemImage: "square.and.arrow.up") }
                    Button(role: .destructive) { try? "".write(to: url, atomically: true, encoding: .utf8); text = "" } label: { Label("Clear", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .onAppear(perform: refresh).onReceive(timer) { _ in refresh() }
    }

    private var url: URL { AppGroup.containerURL.appendingPathComponent("box.log") }
    private func refresh() {
        guard let d = try? Data(contentsOf: url) else { return }
        let tail = d.suffix(200_000)
        text = String(decoding: tail, as: UTF8.self)
    }
}
