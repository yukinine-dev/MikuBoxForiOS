import Foundation
import Libbox
import Network
import NetworkExtension

/// Port of NativeInterface.kt (Android PlatformInterface) to iOS / NEPacketTunnelProvider.
final class ExtensionPlatformInterface: NSObject, LibboxPlatformInterfaceProtocol, LibboxCommandServerHandlerProtocol {
    private unowned let tunnel: NEPacketTunnelProvider
    private var networkSettings: NEPacketTunnelNetworkSettings?
    private var nwMonitor: NWPathMonitor?

    init(_ tunnel: NEPacketTunnelProvider) { self.tunnel = tunnel }

    func reset() { networkSettings = nil; nwMonitor?.cancel(); nwMonitor = nil }

    // MARK: TUN
    func openTun(_ options: (any LibboxTunOptionsProtocol)?, ret0_: UnsafeMutablePointer<Int32>?) throws {
        try runBlocking { [self] in try await openTun0(options, ret0_) }
    }

    private func openTun0(_ options: (any LibboxTunOptionsProtocol)?, _ ret0_: UnsafeMutablePointer<Int32>?) async throws {
        guard let options, let ret0_ else { throw NSError(domain: "MikuBox", code: 3) }
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        if options.getAutoRoute() {
            settings.mtu = NSNumber(value: options.getMTU())
            var dnsServers: [String] = []
            let dnsIt = try options.getDNSServerAddress()
            while dnsIt.hasNext() { let v: String? = dnsIt.next(); if let v, !v.isEmpty { dnsServers.append(v) } }
            if dnsServers.isEmpty { dnsServers = ["172.19.0.2"] }
            let dnsSettings = NEDNSSettings(servers: dnsServers)
            dnsSettings.matchDomains = [""]
            dnsSettings.matchDomainsNoSearch = true
            settings.dnsSettings = dnsSettings

            var v4a: [String] = [], v4m: [String] = []
            if let it = options.getInet4Address() {
                while it.hasNext() { if let p = it.next() { v4a.append(p.address()); v4m.append(p.mask()) } }
            }
            let v4 = NEIPv4Settings(addresses: v4a, subnetMasks: v4m)
            var v4r: [NEIPv4Route] = []
            if let it = options.getInet4RouteAddress(), it.hasNext() {
                while it.hasNext() { if let p = it.next() { v4r.append(NEIPv4Route(destinationAddress: p.address(), subnetMask: p.mask())) } }
            } else if !v4a.isEmpty { v4r.append(NEIPv4Route.default()) }
            v4.includedRoutes = v4r
            var v4x: [NEIPv4Route] = []
            if let it = options.getInet4RouteExcludeAddress() {
                while it.hasNext() { if let p = it.next() { v4x.append(NEIPv4Route(destinationAddress: p.address(), subnetMask: p.mask())) } }
            }
            v4.excludedRoutes = v4x
            settings.ipv4Settings = v4

            var v6a: [String] = [], v6p: [NSNumber] = []
            if let it = options.getInet6Address() {
                while it.hasNext() { if let p = it.next() { v6a.append(p.address()); v6p.append(NSNumber(value: p.prefix())) } }
            }
            if !v6a.isEmpty {
                let v6 = NEIPv6Settings(addresses: v6a, networkPrefixLengths: v6p)
                var v6r: [NEIPv6Route] = []
                if let it = options.getInet6RouteAddress(), it.hasNext() {
                    while it.hasNext() { if let p = it.next() { v6r.append(NEIPv6Route(destinationAddress: p.address(), networkPrefixLength: NSNumber(value: p.prefix()))) } }
                } else { v6r.append(NEIPv6Route.default()) }
                v6.includedRoutes = v6r
                settings.ipv6Settings = v6
            }
        }
        if options.isHTTPProxyEnabled() {
            let proxy = NEProxySettings()
            let server = NEProxyServer(address: options.getHTTPProxyServer(), port: Int(options.getHTTPProxyServerPort()))
            proxy.httpServer = server; proxy.httpsServer = server
            proxy.httpEnabled = true; proxy.httpsEnabled = true
            settings.proxySettings = proxy
        }
        networkSettings = settings
        try await tunnel.setTunnelNetworkSettings(settings)
        if let fd = tunnel.packetFlow.value(forKeyPath: "socket.fileDescriptor") as? Int32 {
            ret0_.pointee = fd; return
        }
        let fd = LibboxGetTunnelFileDescriptor()
        guard fd != -1 else { throw NSError(domain: "MikuBox", code: 4, userInfo: [NSLocalizedDescriptionKey: "missing tun fd"]) }
        ret0_.pointee = fd
    }

    // MARK: Interface monitoring
    func usePlatformAutoDetectControl() -> Bool { true }
    func autoDetectControl(_ fd: Int32) throws {}

    func startDefaultInterfaceMonitor(_ listener: (any LibboxInterfaceUpdateListenerProtocol)?) throws {
        guard let listener else { return }
        let monitor = NWPathMonitor()
        nwMonitor = monitor
        monitor.pathUpdateHandler = { path in
            if path.status == .unsatisfied {
                listener.updateDefaultInterface("", interfaceIndex: -1, isExpensive: false, isConstrained: false)
            } else if let iface = path.availableInterfaces.first {
                listener.updateDefaultInterface(iface.name, interfaceIndex: Int32(iface.index),
                                                isExpensive: path.isExpensive, isConstrained: path.isConstrained)
            }
        }
        monitor.start(queue: DispatchQueue.global())
    }
    func closeDefaultInterfaceMonitor(_ listener: (any LibboxInterfaceUpdateListenerProtocol)?) throws {
        nwMonitor?.cancel(); nwMonitor = nil
    }
    func getInterfaces() throws -> any LibboxNetworkInterfaceIteratorProtocol { throw unsupported() }

    // MARK: Not applicable on iOS
    private func unsupported() -> NSError { NSError(domain: "MikuBox", code: 6, userInfo: [NSLocalizedDescriptionKey: "unsupported on iOS"]) }
    func useProcFS() -> Bool { false }
    func findConnectionOwner(_ ipProtocol: Int32, sourceAddress: String?, sourcePort: Int32,
                             destinationAddress: String?, destinationPort: Int32) throws -> LibboxConnectionOwner { throw unsupported() }
    func underNetworkExtension() -> Bool { true }
    func includeAllNetworks() -> Bool { false }
    func clearDNSCache() {
        guard let s = networkSettings else { return }
        tunnel.reasserting = true
        tunnel.setTunnelNetworkSettings(nil) { _ in }
        tunnel.setTunnelNetworkSettings(s) { _ in }
        tunnel.reasserting = false
    }
    func readWIFIState() -> LibboxWIFIState? { nil }
    func localDNSTransport() -> (any LibboxLocalDNSTransportProtocol)? { nil }
    func sendNotification(_ notification: LibboxNotification?) throws {}
    func checkPlatformShell() throws { throw unsupported() }
    func usePlatformShell() -> Bool { false }
    func usePlatformBridge() -> Bool { false }
    func createBridge(_ options: LibboxBridgeOptions?) throws -> any LibboxBridgeSessionProtocol { throw unsupported() }
    func closeNeighborMonitor(_ listener: (any LibboxNeighborUpdateListenerProtocol)?) throws {}
    func startNeighborMonitor(_ listener: (any LibboxNeighborUpdateListenerProtocol)?) throws {}
    func lookupSFTPServer() throws -> String { throw unsupported() }
    func readSystemSSHHostKey() throws -> String { throw unsupported() }
    func lookupUser(_ username: String?) throws -> LibboxPlatformUser { throw unsupported() }
    func openShellSession(_ user: LibboxPlatformUser?, command: String?, environ: (any LibboxStringIteratorProtocol)?,
                          term: String?, rows: Int32, cols: Int32) throws -> any LibboxShellSessionProtocol { throw unsupported() }
    func registerMyInterface(_ name: String?) {}
    func tailscaleHostname() -> String { "mikubox-ios" }

    // MARK: CommandServerHandler
    func serviceStop() throws { tunnel.cancelTunnelWithError(nil) }
    func serviceReload() throws {}   // reload is driven by handleAppMessage("reload")
    func getSystemProxyStatus() throws -> LibboxSystemProxyStatus { LibboxSystemProxyStatus() }
    func setSystemProxyEnabled(_ enabled: Bool) throws {}
    func connectSSHAgent(_ ret0_: UnsafeMutablePointer<Int32>?) throws { throw unsupported() }
    func triggerNativeCrash() throws {}
    func writeDebugMessage(_ message: String?) {
        guard let message else { return }
        if let h = try? FileHandle(forWritingTo: PacketTunnelProvider.logURL) {
            h.seekToEndOfFile(); h.write(Data((message + "\n").utf8)); try? h.close()
        }
    }
}

/// Bridges async work into libbox's synchronous callbacks.
func runBlocking<T>(_ body: @escaping () async throws -> T) throws -> T {
    let sem = DispatchSemaphore(value: 0)
    var result: Result<T, Error>!
    Task.detached { result = await Result { try await body() }; sem.signal() }
    sem.wait()
    return try result.get()
}
extension Result where Failure == Error {
    init(catching body: () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}
