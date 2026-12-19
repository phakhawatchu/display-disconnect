import AppKit
import CoreGraphics
import IOKit
import Darwin

// No private framework is linked. Missing runtime symbols disable automation.
final class Displays {
    typealias Toggle = @convention(c) (CGDisplayConfigRef, UInt32, Bool) -> Int32
    typealias List = @convention(c) (UInt32, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<UInt32>) -> Int32
    let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    var toggle: Toggle? { symbol("CGSConfigureDisplayEnabled", as: Toggle.self) }
    func symbol<T>(_ name: String, as: T.Type) -> T? {
        guard let handle, let p = dlsym(handle, name) else { return nil }
        return unsafeBitCast(p, to: T.self)
    }
    func ids(all: Bool = false) -> [UInt32] {
        var values = [UInt32](repeating: 0, count: 128), count: UInt32 = 0
        let result: Int32
        if all, let list = symbol("CGSGetDisplayList", as: List.self) {
            result = list(128, &values, &count)
        } else { result = CGGetOnlineDisplayList(128, &values, &count).rawValue }
        return result == 0 ? Array(values.prefix(Int(count))) : []
    }
    var builtin: [UInt32] { ids(all: true).filter { CGDisplayIsBuiltin($0) != 0 } }
    var lidOpen: Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        guard let value = IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool else { return false }
        return !value
    }
    // Require a live registry EDID, not just a virtual Quartz screen. Conservative:
    // an unsupported driver / missing EDID keeps the internal panel enabled.
    func physicalPairs() -> Set<String> {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var pairs = Set<String>()
        while true {
            let entry = IOIteratorNext(iterator)
            if entry == 0 { break }
            let legacy = IORegistryEntryCreateCFProperty(entry, "IODisplayEDID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data
            let transport = IOObjectConformsTo(entry, "IOPortTransportStateDisplayPort") != 0
            let edid = transport ? IORegistryEntryCreateCFProperty(entry, "EDID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data : nil
            if let data = legacy ?? edid, data.count >= 128 {
                let b = [UInt8](data)
                if Array(b[0..<8]) == [0,255,255,255,255,255,255,0] {
                    pairs.insert("\(UInt32(b[8]) << 8 | UInt32(b[9])):\(UInt32(b[10]) | UInt32(b[11]) << 8)")
                }
            }
            IOObjectRelease(entry)
        }
        return pairs
    }
    var external: [UInt32] {
        let pairs = physicalPairs()
        return ids().filter { id in
            CGDisplayIsBuiltin(id) == 0 && CGDisplayIsActive(id) != 0 && CGDisplayIsAsleep(id) == 0 &&
            CGDisplayIsInMirrorSet(id) == 0 && CGDisplayPixelsWide(id) >= 640 && CGDisplayPixelsHigh(id) >= 480 &&
            pairs.contains("\(CGDisplayVendorNumber(id)):\(CGDisplayModelNumber(id))")
        }
    }
    func set(_ id: UInt32, enabled: Bool) throws {
        guard let toggle else { throw Failure.message("Unsupported: CGSConfigureDisplayEnabled is unavailable") }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { throw Failure.message("Cannot begin display transaction") }
        guard toggle(config, id, enabled) == 0 else {
            CGCancelDisplayConfiguration(config)
            throw Failure.message("Display enable transaction rejected")
        }
        guard CGCompleteDisplayConfiguration(config, .forSession) == .success else { throw Failure.message("Display commit rejected") }
    }
    func restore() -> Bool {
        for _ in 0..<3 {
            let panel = builtin // Re-resolve IDs on every retry.
            for id in panel where CGDisplayIsActive(id) == 0 { try? set(id, enabled: true) }
            if !panel.isEmpty && panel.allSatisfy({ CGDisplayIsActive($0) != 0 && CGDisplayIsOnline($0) != 0 }) { return true }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return false
    }
    func disconnect() throws {
        guard symbol("CGSGetDisplayList", as: List.self) != nil else { throw Failure.message("Unsupported: disabled-display enumeration unavailable") }
        guard lidOpen, !external.isEmpty, builtin.count == 1 else { throw Failure.message("Safety guard: need open lid, one internal panel and an awake physical unmirrored external display with registry EDID") }
        let id = builtin[0]
        try set(id, enabled: false)
        Thread.sleep(forTimeInterval: 0.5)
        guard !ids().contains(id), CGDisplayIsActive(id) == 0, !external.isEmpty else {
            _ = restore()
            throw Failure.message("Topology did not confirm disconnection; restore attempted")
        }
    }
    func status() -> String {
        "API=\(toggle != nil) lidOpen=\(lidOpen) online=\(ids()) builtin=\(builtin) usablePhysicalExternal=\(external)"
    }
}
enum Failure: Error { case message(String) }

// Shared by the live controller and the deterministic topology simulation.
struct AutomaticPolicy {
    enum Action: Equatable { case wait, restore, disconnect }
    var stableExternal: [UInt32] = []
    var stableSince: TimeInterval = 0
    mutating func reset(at time: TimeInterval) { stableExternal = []; stableSince = time }
    mutating func decide(automatic: Bool, sleeping: Bool, external: [UInt32], lidOpen: Bool,
                         internalActive: Bool, now: TimeInterval) -> Action {
        guard automatic, !sleeping else { return .wait }
        let external = external.sorted()
        if external != stableExternal { stableExternal = external; stableSince = now }
        if external.isEmpty || !lidOpen { return .restore }
        return now - stableSince >= 3 && internalActive ? .disconnect : .wait
    }
}

func testAutomaticPolicy() {
    var policy = AutomaticPolicy()
    var panelActive = true
    var actions: [AutomaticPolicy.Action] = []
    func step(_ time: Double, _ external: [UInt32], _ expected: AutomaticPolicy.Action,
              automatic: Bool = true, sleeping: Bool = false, lidOpen: Bool = true) {
        let action = policy.decide(automatic: automatic, sleeping: sleeping, external: external,
                                  lidOpen: lidOpen, internalActive: panelActive, now: time)
        guard action == expected else { print("FAIL at simulated t=\(time): \(action), expected \(expected)"); exit(1) }
        if action == .restore { panelActive = true }
        if action == .disconnect { panelActive = false }
        actions.append(action)
    }
    step(0, [5], .wait, automatic: false)
    step(1, [5], .wait)
    step(3.9, [5], .wait)
    step(4, [5], .disconnect)
    step(5, [5], .wait) // Do not repeatedly disconnect an already inactive panel.
    step(6, [], .restore) // Last external removed: restore immediately.
    step(7, [5], .wait)
    step(9.9, [5], .wait)
    step(10, [5], .disconnect) // Reattachment must stabilize again.
    step(11, [5, 6], .wait)
    step(12, [6], .wait) // One external remains: no restore.
    step(13, [], .restore)
    step(14, [5], .wait)
    step(15, [], .restore) // Transient attachment cannot disconnect.
    step(16, [5], .wait, sleeping: true)
    policy.reset(at: 17)
    step(17, [5], .wait)
    step(20, [5], .disconnect)
    step(21, [5], .restore, lidOpen: false)
    step(22, [5], .wait, automatic: false)
    print("PASS: \(actions.count) simulated automatic-policy steps; removal restores and stable reattachment disconnects; no display APIs invoked")
}

final class App: NSObject, NSApplicationDelegate {
    let displays = Displays()
    var item: NSStatusItem!
    var automatic = false
    var sleeping = false
    var message = "Manual mode — internal panel available"
    var timer: Timer?
    var policy = AutomaticPolicy()
    var signalSources: [DispatchSourceSignal] = []
    var guardian: Process?
    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "◧"
        _ = displays.restore() // Repair an interrupted previous session; never auto-disable at launch.
        let recovery = Process()
        recovery.executableURL = Bundle.main.executableURL
        recovery.arguments = ["--guardian", String(getpid())]
        do { try recovery.run(); guardian = recovery }
        catch { message = "Recovery helper unavailable; automatic mode disabled" }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(restore), name: Notification.Name("local.display-disconnect.restore"), object: nil)
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(sleepNow), name: NSWorkspace.willSleepNotification, object: nil)
        nc.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        nc.addObserver(self, selector: #selector(sleepNow), name: NSWorkspace.screensDidSleepNotification, object: nil)
        nc.addObserver(self, selector: #selector(wake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(url(_:reply:)), forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }; source.resume(); signalSources.append(source)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.reconcile() }
        menu()
    }
    @objc func url(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) { restore() }
    @objc func restore() {
        automatic = false
        message = displays.restore() ? "Internal panel restored — auto paused" : "Restore unconfirmed: open lid; retry or log out"
        menu()
    }
    @objc func sleepNow() { sleeping = true; _ = displays.restore() }
    @objc func wake() { sleeping = false; policy.reset(at: ProcessInfo.processInfo.systemUptime); reconcile() }
    @objc func toggleAuto() {
        if automatic { restore(); return }
        guard displays.toggle != nil, guardian?.isRunning == true else { message = "Display API or recovery helper unavailable"; menu(); return }
        automatic = true; policy.reset(at: ProcessInfo.processInfo.systemUptime); reconcile()
    }
    func reconcile() {
        guard automatic, !sleeping else { return }
        let action = policy.decide(automatic: automatic, sleeping: sleeping, external: displays.external,
                                   lidOpen: displays.lidOpen,
                                   internalActive: displays.builtin.contains(where: { CGDisplayIsActive($0) != 0 }),
                                   now: ProcessInfo.processInfo.systemUptime)
        switch action {
        case .restore:
            message = displays.restore() ? "Auto waiting for physical external display" : "Auto waiting — restore unconfirmed"
        case .disconnect:
            do { try displays.disconnect(); message = "Internal panel disconnected (topology verified)" }
            catch { automatic = false; _ = displays.restore(); message = "Auto paused: \(error)" }
        case .wait: break
        }
        menu()
    }
    func menu() {
        let menu = NSMenu()
        menu.addItem(withTitle: message, action: nil, keyEquivalent: "")
        let auto = menu.addItem(withTitle: "Automatic (this launch only)", action: #selector(toggleAuto), keyEquivalent: "")
        auto.target = self; auto.state = automatic ? .on : .off
        menu.addItem(withTitle: "Restore internal panel and pause", action: #selector(restore), keyEquivalent: "r").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit and restore", action: #selector(quit), keyEquivalent: "q").target = self
        item.menu = menu
        item.button?.toolTip = message
    }
    @objc func quit() { NSApp.terminate(nil) }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        automatic = false
        if displays.restore() { return .terminateNow }
        let alert = NSAlert(); alert.messageText = "Internal panel restoration is unconfirmed"
        alert.informativeText = "Open the lid and retry. Logging out or restarting resets session display configuration."
        alert.addButton(withTitle: "Keep recovery app running"); alert.addButton(withTitle: "Quit anyway")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
}

let args = CommandLine.arguments
if args.contains("--test-policy") { testAutomaticPolicy(); exit(0) }
let displays = Displays()
if args.contains("--status") { print(displays.status()); exit(0) }
if args.contains("--restore") {
    DistributedNotificationCenter.default().postNotificationName(Notification.Name("local.display-disconnect.restore"), object: nil, userInfo: nil, deliverImmediately: true)
    Thread.sleep(forTimeInterval: 1)
    let ok = displays.restore(); print(ok ? "Restoration verified" : "Restoration unconfirmed; open lid and retry, or log out/restart"); exit(ok ? 0 : 2)
}
if args.contains("--smoke-test") {
    // Independent recovery process is armed BEFORE any mutation.
    let guardProcess = Process(); guardProcess.executableURL = URL(fileURLWithPath: args[0]); guardProcess.arguments = ["--watchdog"]
    do {
        try guardProcess.run()
        defer { _ = displays.restore() }
        print("Before: \(displays.status())")
        try displays.disconnect()
        print("Disconnected: \(displays.status())")
        Thread.sleep(forTimeInterval: 2)
        guard displays.restore() else { throw Failure.message("Restore unconfirmed") }
        print("Restored: \(displays.status())")
    } catch { print("Smoke test refused/failed: \(error)"); exit(2) }
    exit(0)
}
if args.contains("--watchdog") { Thread.sleep(forTimeInterval: 10); exit(displays.restore() ? 0 : 2) }
if let index = args.firstIndex(of: "--guardian"), args.count > index + 1, let pid = Int32(args[index + 1]) {
    while kill(pid, 0) == 0 { Thread.sleep(forTimeInterval: 2) }
    exit(displays.restore() ? 0 : 2)
}
let app = NSApplication.shared
if NSRunningApplication.runningApplications(withBundleIdentifier: "local.display-disconnect").contains(where: { $0.processIdentifier != getpid() }) { exit(0) }
app.setActivationPolicy(.accessory)
let delegate = App(); app.delegate = delegate; app.run()
