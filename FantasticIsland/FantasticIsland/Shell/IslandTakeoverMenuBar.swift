import AppKit
import ApplicationServices
import IOKit.ps
import Network
import SwiftUI

nonisolated struct IslandMenuBarEntry: Identifiable, Equatable, Sendable {
    enum Role: Equatable, Sendable {
        case apple
        case application
        case menu
    }

    var id: Int
    var title: String
    var role: Role
}

nonisolated struct IslandMenuBarBatteryReading: Equatable, Sendable {
    var percent: Int
    var isCharging: Bool
}

nonisolated enum IslandMenuBarPowerStatus {
    static func readBattery() -> IslandMenuBarBatteryReading? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return nil
        }
        guard let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }

        for source in sources {
            guard let description = powerSourceDescription(snapshot: snapshot, source: source) else {
                continue
            }
            let type = description[kIOPSTypeKey] as? String
            guard type == kIOPSInternalBatteryType else {
                continue
            }
            let current = intValue(description[kIOPSCurrentCapacityKey]) ?? 0
            let maximum = intValue(description[kIOPSMaxCapacityKey]) ?? 0
            let percent: Int
            if maximum > 0 {
                percent = Int((Double(current) / Double(maximum) * 100).rounded())
            } else {
                percent = min(max(current, 0), 100)
            }
            let charging = boolValue(description[kIOPSIsChargingKey])
            return IslandMenuBarBatteryReading(
                percent: min(max(percent, 0), 100),
                isCharging: charging
            )
        }
        return nil
    }

    static func batterySymbol(percent: Int, isCharging: Bool) -> String {
        let base: String
        switch percent {
        case ..<13:
            base = "battery.0"
        case 13..<38:
            base = "battery.25"
        case 38..<63:
            base = "battery.50"
        case 63..<88:
            base = "battery.75"
        default:
            base = "battery.100"
        }
        return isCharging ? base + ".bolt" : base
    }

    private static func powerSourceDescription(snapshot: CFTypeRef, source: CFTypeRef) -> [String: Any]? {
        guard let raw = IOPSGetPowerSourceDescription(snapshot, source) else {
            return nil
        }
        return raw.takeUnretainedValue() as? [String: Any]
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? Int {
            return number
        }
        if let number = value as? NSNumber {
            return number.intValue
        }
        return nil
    }

    private static func boolValue(_ value: Any?) -> Bool {
        if let flag = value as? Bool {
            return flag
        }
        if let number = value as? NSNumber {
            return number.boolValue
        }
        return false
    }
}

nonisolated final class IslandMenuBarAXStore: @unchecked Sendable {
    private let lock = NSLock()
    private var elements: [AXUIElement] = []

    func snapshot(pid: pid_t) -> [IslandMenuBarEntry] {
        let application = AXUIElementCreateApplication(pid)
        var menuBarValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXMenuBarAttribute as CFString, &menuBarValue) == .success,
              let menuBarValue else {
            replace(elements: [])
            return []
        }
        let menuBar = menuBarValue as! AXUIElement
        var childrenValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &childrenValue) == .success else {
            replace(elements: [])
            return []
        }

        let children = axElements(from: childrenValue)
        var entries: [IslandMenuBarEntry] = []
        entries.reserveCapacity(children.count)
        for (index, element) in children.enumerated() {
            let title = attributeString(element, name: kAXTitleAttribute as CFString) ?? ""
            let role: IslandMenuBarEntry.Role
            if index == 0 {
                role = .apple
            } else if index == 1 {
                role = .application
            } else if title.isEmpty {
                continue
            } else {
                role = .menu
            }
            entries.append(IslandMenuBarEntry(id: index, title: title, role: role))
        }
        replace(elements: children)
        return entries
    }

    func press(id: Int) {
        lock.lock()
        let element = elements.indices.contains(id) ? elements[id] : nil
        lock.unlock()
        guard let element else {
            return
        }
        AXUIElementPerformAction(element, kAXPressAction as CFString)
    }

    private func replace(elements: [AXUIElement]) {
        lock.lock()
        self.elements = elements
        lock.unlock()
    }

    private func attributeString(_ element: AXUIElement, name: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private func axElements(from value: CFTypeRef?) -> [AXUIElement] {
        guard let value else {
            return []
        }
        if let elements = value as? [AXUIElement] {
            return elements
        }
        let array = value as! CFArray
        let count = CFArrayGetCount(array)
        var elements: [AXUIElement] = []
        elements.reserveCapacity(count)
        for index in 0..<count {
            let raw = CFArrayGetValueAtIndex(array, index)
            let element = Unmanaged<AXUIElement>.fromOpaque(raw!).takeUnretainedValue()
            elements.append(element)
        }
        return elements
    }
}

@MainActor
final class IslandTakeoverMenuBarController {
    private let axStore = IslandMenuBarAXStore()
    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "island.takeover-menubar.network")
    private var leftPanel: NSPanel?
    private var rightPanel: NSPanel?
    private var leftHosting: IslandMenuBarHostingView<IslandTakeoverMenuBarLeftView>?
    private var rightHosting: IslandMenuBarHostingView<IslandTakeoverMenuBarRightView>?
    private var activationObserver: NSObjectProtocol?
    private var clockTimer: Timer?
    private var locale = Locale.autoupdatingCurrent
    private var dayFormatter = DateFormatter()
    private var timeFormatter = DateFormatter()
    private var isPresented = false
    private var menuRefreshInFlight = false
    private var menuRefreshPending = false
    private var networkKind = IslandMenuBarNetworkKind.disconnected
    private var battery: IslandMenuBarBatteryReading?
    private var clockText = ""
    private var renderedLeft: IslandTakeoverMenuBarContent?
    private var renderedRight: IslandTakeoverMenuBarStatus?

    init() {
        configureFormatters()
        updateClock()
        battery = IslandMenuBarPowerStatus.readBattery()
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let kind = IslandMenuBarNetworkKind.resolve(
                isSatisfied: path.status == .satisfied,
                usesWiFi: path.usesInterfaceType(.wifi),
                usesWired: path.usesInterfaceType(.wiredEthernet)
            )
            Task { @MainActor in
                self?.applyNetworkKind(kind)
            }
        }
        pathMonitor.start(queue: monitorQueue)
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshMenus()
            }
        }
        scheduleClock()
    }

    deinit {
        pathMonitor.cancel()
        clockTimer?.invalidate()
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
    }

    func hide() {
        isPresented = false
        pendingPlacements.removeAll()
        leftPanel?.orderOut(nil)
        rightPanel?.orderOut(nil)
    }

    func update(
        visible: Bool,
        screenFrame: CGRect,
        closedCapsuleFrame: CGRect,
        obstructionWidth: CGFloat,
        locale: Locale
    ) {
        let becameVisible = visible && !isPresented
        isPresented = visible
        if self.locale.identifier != locale.identifier {
            self.locale = locale
            configureFormatters()
            updateClock()
        }
        guard visible else {
            hide()
            return
        }

        let split = IslandMenuBarLayout.split(
            screenFrame: screenFrame,
            closedCapsuleFrame: closedCapsuleFrame,
            obstructionWidth: obstructionWidth
        )
        let left = ensureLeftPanel()
        let right = ensureRightPanel()
        place(left, frame: split.left)
        place(right, frame: split.right)
        renderIfNeeded()
        if becameVisible {
            refreshMenus()
        }
    }

    private func applyNetworkKind(_ kind: IslandMenuBarNetworkKind) {
        guard networkKind != kind else {
            return
        }
        networkKind = kind
        guard isPresented else {
            return
        }
        renderIfNeeded()
    }

    private func refreshMenus() {
        guard isPresented else {
            return
        }
        if menuRefreshInFlight {
            menuRefreshPending = true
            return
        }
        menuRefreshInFlight = true
        let trusted = AXIsProcessTrusted()
        let application = NSWorkspace.shared.frontmostApplication
        let appName = application?.localizedName ?? ""
        let pid = application?.processIdentifier
        let store = axStore
        DispatchQueue.global(qos: .userInitiated).async { [weak self, store] in
            let entries: [IslandMenuBarEntry]
            if trusted, let pid {
                entries = store.snapshot(pid: pid)
            } else {
                entries = []
            }
            let snapshot = entries
            DispatchQueue.main.async { [weak self] in
                guard let self else {
                    return
                }
                self.applyMenuSnapshot(entries: snapshot, trusted: trusted, appName: appName)
                self.menuRefreshInFlight = false
                if self.menuRefreshPending {
                    self.menuRefreshPending = false
                    self.refreshMenus()
                }
            }
        }
    }

    private func applyMenuSnapshot(entries: [IslandMenuBarEntry], trusted: Bool, appName: String) {
        renderedLeft = IslandTakeoverMenuBarContent(
            appName: appName,
            trusted: trusted,
            entries: entries
        )
        renderIfNeeded(force: true)
    }

    private func pressMenuItem(_ id: Int) {
        let store = axStore
        DispatchQueue.global(qos: .userInitiated).async {
            store.press(id: id)
        }
    }

    private func renderIfNeeded(force: Bool = false) {
        guard isPresented, let leftHosting, let rightHosting else {
            return
        }
        let leftModel = renderedLeft ?? IslandTakeoverMenuBarContent(appName: "", trusted: false, entries: [])
        let rightModel = IslandTakeoverMenuBarStatus(
            network: networkKind,
            battery: battery,
            clockText: clockText
        )
        if force || leftHosting.rootView.model != leftModel {
            leftHosting.rootView = IslandTakeoverMenuBarLeftView(model: leftModel) { [weak self] id in
                self?.pressMenuItem(id)
            }
        }
        if rightHosting.rootView.model != rightModel {
            rightHosting.rootView = IslandTakeoverMenuBarRightView(model: rightModel)
        }
    }

    private func ensureLeftPanel() -> NSPanel {
        if let leftPanel {
            return leftPanel
        }
        let panel = makePanel()
        let model = renderedLeft ?? IslandTakeoverMenuBarContent(appName: "", trusted: false, entries: [])
        let hosting = IslandMenuBarHostingView(rootView: IslandTakeoverMenuBarLeftView(model: model) { [weak self] id in
            self?.pressMenuItem(id)
        })
        panel.contentView = hosting
        leftPanel = panel
        leftHosting = hosting
        return panel
    }

    private func ensureRightPanel() -> NSPanel {
        if let rightPanel {
            return rightPanel
        }
        let panel = makePanel()
        let hosting = IslandMenuBarHostingView(
            rootView: IslandTakeoverMenuBarRightView(
                model: IslandTakeoverMenuBarStatus(network: networkKind, battery: battery, clockText: clockText)
            )
        )
        panel.contentView = hosting
        rightPanel = panel
        rightHosting = hosting
        return panel
    }

    private var pendingPlacements: [ObjectIdentifier: (panel: NSPanel, frame: NSRect)] = [:]
    private var placementScheduled = false

    /// Records the target frame and applies it on the next main-queue turn.
    /// Callers can run inside a SwiftUI graph update (launch, settings bindings);
    /// moving or ordering front a panel that hosts an NSHostingView lays it out
    /// synchronously, which would re-enter AttributeGraph and abort.
    private func place(_ panel: NSPanel, frame: NSRect) {
        pendingPlacements[ObjectIdentifier(panel)] = (panel, frame)
        guard !placementScheduled else { return }
        placementScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.applyPendingPlacements()
        }
    }

    private func applyPendingPlacements() {
        placementScheduled = false
        let placements = pendingPlacements
        pendingPlacements.removeAll()
        guard isPresented else { return }
        for (_, item) in placements {
            applyPlacement(item.panel, frame: item.frame)
        }
    }

    private func applyPlacement(_ panel: NSPanel, frame: NSRect) {
        guard frame.width > 1, frame.height > 1 else {
            panel.orderOut(nil)
            return
        }
        if panel.frame != frame {
            panel.setFrame(frame, display: false)
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    private func makePanel() -> NSPanel {
        let panel = IslandMenuBarPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
        panel.sharingType = .none
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = false
        return panel
    }

    private func configureFormatters() {
        dayFormatter.locale = locale
        dayFormatter.setLocalizedDateFormatFromTemplate("EEE MMM d")
        timeFormatter.locale = locale
        timeFormatter.dateFormat = "HH:mm"
    }

    private func updateClock() {
        let now = Date()
        clockText = dayFormatter.string(from: now) + " " + timeFormatter.string(from: now)
        battery = IslandMenuBarPowerStatus.readBattery()
    }

    private func scheduleClock() {
        clockTimer?.invalidate()
        updateClock()
        if isPresented {
            renderIfNeeded()
        }
        let remainder = 60 - Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
        let delay = max(0.2, remainder)
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleClock()
            }
        }
        clockTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
}

private struct IslandTakeoverMenuBarContent: Equatable {
    var appName: String
    var trusted: Bool
    var entries: [IslandMenuBarEntry]
}

private struct IslandTakeoverMenuBarStatus: Equatable {
    var network: IslandMenuBarNetworkKind
    var battery: IslandMenuBarBatteryReading?
    var clockText: String
}

private struct IslandTakeoverMenuBarLeftView: View {
    var model: IslandTakeoverMenuBarContent
    var onPress: (Int) -> Void

    var body: some View {
        HStack(spacing: 2) {
            if model.trusted {
                if let apple = model.entries.first(where: { $0.role == .apple }) {
                    hoverButton(id: apple.id) {
                        Image(systemName: "apple.logo")
                            .font(.system(size: 13, weight: .medium))
                    }
                }
                if let application = model.entries.first(where: { $0.role == .application }) {
                    hoverButton(id: application.id) {
                        Text(model.appName.isEmpty ? application.title : model.appName)
                            .font(.system(size: 13, weight: .bold))
                            .lineLimit(1)
                    }
                } else if !model.appName.isEmpty {
                    Text(model.appName)
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                }
                ForEach(model.entries.filter { $0.role == .menu }) { entry in
                    hoverButton(id: entry.id) {
                        Text(entry.title)
                            .font(.system(size: 13, weight: .regular))
                            .lineLimit(1)
                    }
                }
            } else {
                if !model.appName.isEmpty {
                    Text(model.appName)
                        .font(.system(size: 13, weight: .bold))
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                }
                Text("Menus need Accessibility")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.leading, 2)
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.leading, 10)
    }

    private func hoverButton<Label: View>(id: Int, @ViewBuilder label: @escaping () -> Label) -> some View {
        IslandMenuBarHoverButton(action: { onPress(id) }, label: label)
    }
}

private struct IslandTakeoverMenuBarRightView: View {
    var model: IslandTakeoverMenuBarStatus

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: model.network.symbolName)
                .font(.system(size: 13, weight: .medium))
            if let battery = model.battery {
                HStack(spacing: 3) {
                    Image(systemName: IslandMenuBarPowerStatus.batterySymbol(percent: battery.percent, isCharging: battery.isCharging))
                    Text("\(battery.percent)%")
                        .monospacedDigit()
                }
                .font(.system(size: 13, weight: .medium))
            }
            Text(model.clockText)
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .padding(.trailing, 12)
    }
}

private struct IslandMenuBarHoverButton<Label: View>: View {
    var action: () -> Void
    @ViewBuilder var label: () -> Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label()
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background {
                    Capsule()
                        .fill(Color.primary.opacity(hovering ? 0.14 : 0))
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private final class IslandMenuBarHostingView<Content: View>: NSHostingView<Content> {
    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if hit == nil || hit === self {
            return nil
        }
        return hit
    }
}

private final class IslandMenuBarPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
