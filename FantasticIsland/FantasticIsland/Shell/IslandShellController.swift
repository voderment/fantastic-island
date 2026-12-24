import AppKit
import SwiftUI

private let islandDefaultNotchSize = CGSize(width: 224, height: 38)

// Copyright 2026 Fantastic Island contributors
// Portions adapted from open-vibe-island contributors
//
// This file is part of Fantastic Island.
//
// Fantastic Island is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, version 3.
//
// Fantastic Island is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with Fantastic Island. If not, see <https://www.gnu.org/licenses/>.
//
// This file adapts work from open-vibe-island:
// https://github.com/Octane0411/open-vibe-island
// Original file: Sources/OpenIslandApp/OverlayPanelController.swift
// Modified for Fantastic Island on 2026-04-14.
@MainActor
final class IslandShellController {
    private struct RootViewMetrics: Equatable {
        let compactWidth: CGFloat
        let closedHeight: CGFloat
        let expandedContentWidth: CGFloat
        let peekContentWidth: CGFloat
        let expandedContentTopClearance: CGFloat
        let closedContentNotchExclusionWidth: CGFloat
    }

    static let defaultNotchSize = islandDefaultNotchSize
    private static let minimumExpandedContentWidth: CGFloat = 720
    private static let maximumExpandedContentWidth: CGFloat = 780
    private static let expandedContentWidthFactor: CGFloat = 0.46
    private static let openedContentBottomPadding: CGFloat = CodexIslandChromeMetrics.openedSurfaceBottomInset

    fileprivate weak var model: IslandAppModel?
    private let takeoverMenuBar = IslandTakeoverMenuBarController()
    private var panel: IslandShellPanel?
    private var closedActivationPanel: IslandClosedActivationPanel?
    private var dragUpwardTranslation: CGFloat = 0
    private var screenObserver: NSObjectProtocol?
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    private var pendingCloseResize: DispatchWorkItem?
    private var rootViewMetrics: RootViewMetrics?
    private(set) var notchRect: NSRect = .zero

    init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                self?.reposition(refreshRootView: true)
            }
        }
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    func show(using model: IslandAppModel) {
        self.model = model
        cancelPendingCloseResize(resetCollapseState: true)
        if let screen = targetScreen {
            model.noteHardwareNotch(screen.safeAreaInsets.top > 0)
        }
        let panel = self.panel ?? makePanel(using: model)
        self.panel = panel
        refreshRootViewIfNeeded(using: model, on: resolvedPanelScreen(for: panel))
        guard let screen = resolvedPanelScreen(for: panel) else {
            takeoverMenuBar.hide()
            return
        }
        if model.noteHardwareNotch(screen.safeAreaInsets.top > 0) {
            refreshRootViewIfNeeded(using: model, on: screen, force: true)
        }
        let targetFrame = holdingPanelFrame(for: model, on: screen)
        if panel.frame != targetFrame {
            panel.setFrame(targetFrame, display: false)
        }
        computeNotchRect(screen: screen)
        panel.ignoresMouseEvents = !isPanelInteractive(for: model)
        panel.acceptsMouseMovedEvents = isPanelInteractive(for: model)
        orderPanelFront(panel, activate: model.islandExpanded)
        syncClosedActivationPanel(using: model, on: screen)
        syncTakeoverMenuBar(on: screen)
        startEventMonitoring()
    }

    func prepareForExpansion(using model: IslandAppModel) {
        self.model = model
        cancelPendingCloseResize(resetCollapseState: true)

        let panel = self.panel ?? makePanel(using: model)
        self.panel = panel
        refreshRootViewIfNeeded(using: model, on: resolvedPanelScreen(for: panel))

        guard let screen = resolvedPanelScreen(for: panel) else {
            return
        }

        let openedFrame = holdingPanelFrame(for: model, on: screen)
        if panel.frame != openedFrame {
            IslandTransitionDiagnostics.panel("prepare expansion frame=\(NSStringFromRect(openedFrame))")
            panel.setFrame(openedFrame, display: false)
        }

        computeNotchRect(screen: screen)
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        hideClosedActivationPanel()
        orderPanelFront(panel, activate: true)
        syncTakeoverMenuBar(on: screen)
        startEventMonitoring()
    }

    func prepareForPeek(using model: IslandAppModel) {
        self.model = model
        cancelPendingCloseResize(resetCollapseState: true)

        let panel = self.panel ?? makePanel(using: model)
        self.panel = panel
        refreshRootViewIfNeeded(using: model, on: resolvedPanelScreen(for: panel))

        guard let screen = resolvedPanelScreen(for: panel) else {
            return
        }

        let targetFrame = holdingPanelFrame(for: model, on: screen)
        if panel.frame != targetFrame {
            IslandTransitionDiagnostics.panel("prepare peek frame=\(NSStringFromRect(targetFrame))")
            panel.setFrame(targetFrame, display: false)
        }

        computeNotchRect(screen: screen)
        let isInteractive = model.peekCapturesMouseEvents
        panel.ignoresMouseEvents = !isInteractive
        panel.acceptsMouseMovedEvents = isInteractive
        orderPanelFront(panel, activate: false)
        hideClosedActivationPanel()
        syncTakeoverMenuBar(on: screen)
        startEventMonitoring()
    }

    func hide() {
        cancelPendingCloseResize(resetCollapseState: true)
        panel?.orderOut(nil)
        hideClosedActivationPanel()
        takeoverMenuBar.hide()
        stopEventMonitoring()
    }

    func reposition(refreshRootView: Bool = false, animated: Bool = false) {
        guard let model,
              let panel,
              let screen = resolvedPanelScreen(for: panel) else {
            takeoverMenuBar.hide()
            return
        }

        let notchChanged = model.noteHardwareNotch(screen.safeAreaInsets.top > 0)
        refreshRootViewIfNeeded(using: model, on: screen, force: refreshRootView || notchChanged)
        IslandTransitionDiagnostics.panel(
            "reposition refreshRootView=\(refreshRootView) transitioning=\(model.islandLayoutTransitionInFlight)"
        )
        updatePanelFrame(panel, using: model, on: screen, animated: animated)
        computeNotchRect(screen: screen)
        syncClosedActivationPanel(using: model, on: screen, animated: animated)
        syncTakeoverMenuBar(on: screen)
    }

    func refreshTakeoverMenuBar() {
        guard let panel else {
            takeoverMenuBar.hide()
            return
        }
        syncTakeoverMenuBar(on: resolvedPanelScreen(for: panel))
    }

    func contentRect(for model: IslandAppModel, in bounds: NSRect) -> NSRect {
        let insets = panelShadowInsets
        return NSRect(
            x: bounds.minX + insets.horizontal,
            y: bounds.minY + insets.bottom,
            width: max(0, bounds.width - (insets.horizontal * 2)),
            height: max(0, bounds.height - insets.bottom)
        )
    }

    func hitTestRect(for model: IslandAppModel, in bounds: NSRect) -> NSRect {
        let contentRect = contentRect(for: model, in: bounds)
        guard let screen = resolvedPanelScreen(for: panel) else {
            return contentRect
        }

        if model.islandExpanded {
            return contentRect
        }

        if model.peekCapturesMouseEvents {
            return centeredShellRect(
                in: contentRect,
                width: peekShellWidth(for: screen),
                height: max(closedNotchHeight(for: screen), peekContentHeight(for: model, on: screen))
            )
        }

        return .zero
    }

    func isPointInExpandedArea(_ screenPoint: NSPoint) -> Bool {
        guard let model, model.islandExpanded, let panel else {
            return false
        }

        return Self.rectContainsIncludingEdges(contentRect(for: model, in: panel.frame), point: screenPoint)
    }

    func isPointInCollapsedActivationArea(_ screenPoint: NSPoint) -> Bool {
        guard let model,
              let closedRect = closedActivationRect(for: model) else {
            return false
        }

        return Self.rectContainsIncludingEdges(closedRect, point: screenPoint)
    }

    func expandedContentWidth(for screen: NSScreen?) -> CGFloat {
        guard let screen else { return 820 }
        return min(
            max(screen.visibleFrame.width * Self.expandedContentWidthFactor, Self.minimumExpandedContentWidth),
            min(Self.maximumExpandedContentWidth, screen.visibleFrame.width - 32)
        )
    }

    func expandedContentWidth(for model: IslandAppModel, on screen: NSScreen?) -> CGFloat {
        let resolvedWidth = CodexIslandChromeMetrics.resolvedExpandedContentWidth(
            baseContentWidth: expandedContentWidth(for: screen),
            showsWindDrivePanel: false
        )

        guard let screen else {
            return resolvedWidth
        }

        return min(resolvedWidth, max(0, screen.visibleFrame.width - 32))
    }

    func peekContentWidth(for screen: NSScreen?) -> CGFloat {
        guard let screen else { return CodexIslandPeekMetrics.maximumContentWidth }
        return min(
            max(screen.visibleFrame.width * CodexIslandPeekMetrics.contentWidthFactor, CodexIslandPeekMetrics.minimumContentWidth),
            min(CodexIslandPeekMetrics.maximumContentWidth, screen.visibleFrame.width - 32)
        )
    }

    func closedPanelWidth(for model: IslandAppModel, on screen: NSScreen?) -> CGFloat {
        let notchWidth = screen?.codexIslandNotchSize.width ?? Self.defaultNotchSize.width
        let hardwareNotchExclusionWidth = screen?.codexIslandClosedContentNotchExclusionWidth ?? 0
        return model.closedSurfaceWidth(
            baseCompactWidth: notchWidth,
            hardwareNotchExclusionWidth: hardwareNotchExclusionWidth
        )
    }

    private var panelShadowInsets: (horizontal: CGFloat, bottom: CGFloat) {
        (
            horizontal: CodexIslandChromeMetrics.openedShadowHorizontalInset,
            bottom: CodexIslandChromeMetrics.openedShadowBottomInset
        )
    }

    private var targetScreen: NSScreen? {
        let screens = NSScreen.screens
        if let notchScreen = screens.first(where: { $0.safeAreaInsets.top > 0 }) {
            return notchScreen
        }

        return NSScreen.main ?? screens.first
    }

    private func makePanel(using model: IslandAppModel) -> IslandShellPanel {
        let screen = targetScreen ?? NSScreen.main ?? NSScreen.screens[0]
        let metrics = resolvedRootViewMetrics(for: screen)
        let panel = IslandShellPanel(
            contentRect: holdingPanelFrame(for: model, on: screen),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = .statusBar
        panel.sharingType = .readOnly
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = false
        panel.collectionBehavior = [.fullScreenAuxiliary, .stationary, .canJoinAllSpaces, .ignoresCycle]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.ignoresMouseEvents = false

        let hostingView = IslandShellHostingView(rootView: makeShellView(using: model, metrics: metrics))
        hostingView.notchController = self
        panel.contentView = hostingView
        rootViewMetrics = metrics

        computeNotchRect(screen: screen)
        return panel
    }

    private func refreshRootViewIfNeeded(
        using model: IslandAppModel,
        on screen: NSScreen?,
        force: Bool = false
    ) {
        guard let hostingView = panel?.contentView as? NSHostingView<IslandShellView> else {
            return
        }

        let metrics = resolvedRootViewMetrics(for: screen)
        guard force || metrics != rootViewMetrics else {
            return
        }

        rootViewMetrics = metrics
        hostingView.rootView = makeShellView(using: model, metrics: metrics)
    }

    private func makeShellView(using model: IslandAppModel, metrics: RootViewMetrics) -> IslandShellView {
        return IslandShellView(
            model: model,
            compactWidth: metrics.compactWidth,
            closedHeight: metrics.closedHeight,
            expandedContentWidth: metrics.expandedContentWidth,
            peekContentWidth: metrics.peekContentWidth,
            expandedContentTopClearance: metrics.expandedContentTopClearance,
            closedContentNotchExclusionWidth: metrics.closedContentNotchExclusionWidth
        )
    }

    private func resolvedRootViewMetrics(for screen: NSScreen?) -> RootViewMetrics {
        RootViewMetrics(
            compactWidth: screen?.codexIslandCompactWidth ?? Self.defaultNotchSize.width,
            closedHeight: closedNotchHeight(for: screen),
            expandedContentWidth: expandedContentWidth(for: screen),
            peekContentWidth: peekContentWidth(for: screen),
            expandedContentTopClearance: screen?.codexIslandExpandedContentTopClearance ?? 0,
            closedContentNotchExclusionWidth: screen?.codexIslandClosedContentNotchExclusionWidth ?? 0
        )
    }

    private func holdingPanelFrame(for model: IslandAppModel, on screen: NSScreen) -> NSRect {
        let size = holdingPanelSize(for: model, on: screen)
        let topGap = shellTopGap(for: model)
        return NSRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height - topGap,
            width: size.width,
            height: size.height
        )
    }

    private func shellTopGap(for model: IslandAppModel) -> CGFloat {
        let resting = IslandShellStyleLogic.restingTopInset(for: model.effectiveShellStyle)
        return max(0, resting - dragUpwardTranslation)
    }

    private func holdingPanelSize(for model: IslandAppModel, on screen: NSScreen) -> CGSize {
        let insets = panelShadowInsets
        let expandedPanelWidth = expandedShellWidth(for: model, on: screen)
        let panelWidth = model.peekCapturesMouseEvents
            ? max(expandedPanelWidth, peekShellWidth(for: screen))
            : expandedPanelWidth
        let targetOpenedContentHeight =
            model.peekCapturesMouseEvents
            ? peekContentHeight(for: model, on: screen)
            : openedContentHeight(for: model, on: screen)
        let contentHeight = max(closedNotchHeight(for: screen), targetOpenedContentHeight)
        let height = contentHeight + Self.openedContentBottomPadding + insets.bottom

        return CGSize(
            width: panelWidth + (insets.horizontal * 2),
            height: height
        )
    }

    private func openedContentHeight(for model: IslandAppModel, on screen: NSScreen?) -> CGFloat {
        let expandedContentTopClearance = screen?.codexIslandExpandedContentTopClearance ?? 0
        return model.selectedModuleContentHeight + expandedContentTopClearance
    }

    private func peekContentHeight(for model: IslandAppModel, on screen: NSScreen?) -> CGFloat {
        let expandedContentTopClearance = screen?.codexIslandExpandedContentTopClearance ?? 0
        return model.peekContentHeight + expandedContentTopClearance
    }

    private func expandedShellWidth(for model: IslandAppModel, on screen: NSScreen?) -> CGFloat {
        expandedContentWidth(for: model, on: screen)
            + (CodexIslandChromeMetrics.openedSurfaceContentHorizontalInset * 2)
    }

    private func peekShellWidth(for screen: NSScreen?) -> CGFloat {
        peekContentWidth(for: screen)
            + (CodexIslandChromeMetrics.openedSurfaceContentHorizontalInset * 2)
    }

    private func centeredShellRect(in bounds: NSRect, width: CGFloat, height: CGFloat) -> NSRect {
        NSRect(
            x: bounds.midX - (width / 2),
            y: bounds.maxY - height,
            width: width,
            height: height
        )
    }

    private func closedActivationRect(for model: IslandAppModel) -> NSRect? {
        guard let screen = resolvedPanelScreen(for: panel) else {
            return nil
        }

        let width = closedPanelWidth(for: model, on: screen)
        let height = closedNotchHeight(for: screen)
        let topGap = shellTopGap(for: model)
        return NSRect(
            x: screen.frame.midX - width / 2,
            y: screen.frame.maxY - height - topGap,
            width: width,
            height: height
        )
    }

    private func resolvedPanelScreen(for panel: IslandShellPanel?) -> NSScreen? {
        if let panelScreen = panel?.screen {
            return panelScreen
        }

        return targetScreen ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func updatePanelFrame(
        _ panel: IslandShellPanel,
        using model: IslandAppModel,
        on screen: NSScreen,
        animated: Bool = false
    ) {
        let openedFrame = holdingPanelFrame(for: model, on: screen)

        if !model.islandLayoutTransitionInFlight, panel.frame != openedFrame {
            setWindowFrame(panel, to: openedFrame, animated: animated)
        }

        if model.islandUsesOpenedVisualState {
            cancelPendingCloseResize(resetCollapseState: true)
            panel.ignoresMouseEvents = !isPanelInteractive(for: model)
            panel.acceptsMouseMovedEvents = isPanelInteractive(for: model)
            return
        }

        cancelPendingCloseResize(resetCollapseState: false)
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = false
    }

    private func syncClosedActivationPanel(using model: IslandAppModel, on screen: NSScreen, animated: Bool = false) {
        guard !model.islandUsesOpenedVisualState,
              let activationRect = closedActivationRect(for: model) else {
            hideClosedActivationPanel()
            return
        }

        let activationPanel = self.closedActivationPanel ?? makeClosedActivationPanel(frame: activationRect)
        self.closedActivationPanel = activationPanel

        if activationPanel.frame != activationRect {
            setWindowFrame(activationPanel, to: activationRect, animated: animated)
        }

        if !activationPanel.isVisible {
            activationPanel.orderFrontRegardless()
        }
    }

    private func setWindowFrame(_ window: NSWindow, to frame: NSRect, animated: Bool) {
        guard window.frame != frame else {
            return
        }
        guard animated else {
            window.setFrame(frame, display: false)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.42
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 0.84, 0.28, 1)
            window.animator().setFrame(frame, display: true)
        }
    }

    private func applyInteractiveFrames() {
        guard let model, let panel, let screen = resolvedPanelScreen(for: panel) else {
            return
        }
        let frame = holdingPanelFrame(for: model, on: screen)
        if panel.frame != frame {
            panel.setFrame(frame, display: false)
        }
        syncClosedActivationPanel(using: model, on: screen, animated: false)
    }

    private func syncTakeoverMenuBar(on screen: NSScreen?) {
        guard let model, let screen, model.showsCustomMenuBar else {
            takeoverMenuBar.hide()
            return
        }
        takeoverMenuBar.update(
            visible: true,
            screenFrame: screen.frame,
            closedCapsuleFrame: restingClosedCapsuleFrame(for: model, on: screen),
            obstructionWidth: menuBarObstructionWidth(for: model, on: screen),
            locale: model.resolvedLocale
        )
    }

    private func restingClosedCapsuleFrame(for model: IslandAppModel, on screen: NSScreen) -> NSRect {
        let width = closedPanelWidth(for: model, on: screen)
        let height = closedNotchHeight(for: screen)
        let inset = IslandShellStyleLogic.restingTopInset(for: .floatingCapsule)
        return NSRect(
            x: screen.frame.midX - width / 2,
            y: screen.frame.maxY - height - inset,
            width: width,
            height: height
        )
    }

    private func menuBarObstructionWidth(for model: IslandAppModel, on screen: NSScreen) -> CGFloat {
        let padding = IslandShellStyleLogic.menuBarClosedGapPadding
        let closedWidth = closedPanelWidth(for: model, on: screen) + (padding * 2)
        let openedWidth: CGFloat
        if model.peekCapturesMouseEvents {
            openedWidth = peekShellWidth(for: screen) + (CodexIslandChromeMetrics.openedShadowHorizontalInset * 2)
        } else if model.islandExpanded || model.islandUsesOpenedVisualState {
            openedWidth = expandedShellWidth(for: model, on: screen) + (CodexIslandChromeMetrics.openedShadowHorizontalInset * 2)
        } else {
            openedWidth = closedWidth
        }
        return max(closedWidth, openedWidth)
    }

    private func hideClosedActivationPanel() {
        model?.setIslandClosedHovering(false)
        closedActivationPanel?.orderOut(nil)
    }

    private func computeNotchRect(screen: NSScreen?) {
        guard let screen else {
            notchRect = .zero
            return
        }

        notchRect = screen.codexIslandHardwareNotchRect
            ?? NSRect(
                x: screen.frame.midX - screen.codexIslandNotchSize.width / 2,
                y: screen.frame.maxY - screen.codexIslandNotchSize.height,
                width: screen.codexIslandNotchSize.width,
                height: screen.codexIslandNotchSize.height
            )
    }

    private func closedNotchHeight(for screen: NSScreen?) -> CGFloat {
        screen?.codexIslandClosedHeight ?? Self.defaultNotchSize.height
    }

    private func isPanelInteractive(for model: IslandAppModel) -> Bool {
        model.islandExpanded || model.peekCapturesMouseEvents
    }

    private func orderPanelFront(_ panel: IslandShellPanel, activate: Bool) {
        guard activate else {
            panel.orderFrontRegardless()
            return
        }

        NSApplication.shared.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    private func scheduleCloseResize(for panel: IslandShellPanel) {
        cancelPendingCloseResize(resetCollapseState: false)
    }

    private func cancelPendingCloseResize(resetCollapseState: Bool) {
        pendingCloseResize?.cancel()
        pendingCloseResize = nil

        guard resetCollapseState else {
            return
        }
    }

    private func startEventMonitoring() {
        guard globalClickMonitor == nil, localClickMonitor == nil else {
            return
        }

        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            DispatchQueue.main.async { [weak self] in
                self?.handleClickEvent(event)
            }
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            DispatchQueue.main.async { [weak self] in
                self?.handleClickEvent(event)
            }
            return event
        }
    }

    private func stopEventMonitoring() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
        if let localClickMonitor {
            NSEvent.removeMonitor(localClickMonitor)
            self.localClickMonitor = nil
        }
    }

    private func handleClickEvent(_ event: NSEvent) {
        guard let model else {
            return
        }

        let point = screenPoint(for: event)

        if model.islandExpanded {
            guard !isPointInExpandedArea(point) else {
                return
            }

            model.collapseIsland()
            return
        }

        guard event.type == .leftMouseDown, isPointInCollapsedActivationArea(point) else {
            return
        }

        // Hardware-notch screens still expand on mouse-down. Other screens let the
        // closed activation view separate a click from a vertical drag.
        guard IslandShellStyleLogic.expandsOnMouseDown(screenHasHardwareNotch: model.screenHasHardwareNotch) else {
            return
        }
        model.expandIsland(reason: .manualTap)
    }

    fileprivate var closedActivationExpandsImmediately: Bool {
        guard let model else {
            return true
        }
        return IslandShellStyleLogic.expandsOnMouseDown(screenHasHardwareNotch: model.screenHasHardwareNotch)
    }

    fileprivate func handleClosedActivationMouseDown() {
        guard let model, !model.islandExpanded else {
            return
        }
        guard closedActivationExpandsImmediately else {
            return
        }
        model.expandIsland(reason: .manualTap)
    }

    fileprivate func handleClosedActivationDragChanged(translationY: CGFloat, totalDistance: CGFloat) {
        guard let sample = dragSample(translationY: translationY, totalDistance: totalDistance, phase: .changed),
              case let .tracking(upward, snapReady) = IslandShellDragLogic.resolve(sample) else {
            return
        }
        dragUpwardTranslation = upward
        model?.setShellDragFeedback(
            isDragging: totalDistance >= IslandShellStyleLogic.clickDistance,
            snapReady: snapReady
        )
        applyInteractiveFrames()
    }

    fileprivate func handleClosedActivationDragEnded(translationY: CGFloat, totalDistance: CGFloat) {
        guard let model,
              let sample = dragSample(translationY: translationY, totalDistance: totalDistance, phase: .ended) else {
            return
        }
        let outcome = IslandShellDragLogic.resolve(sample)
        dragUpwardTranslation = 0
        model.setShellDragFeedback(isDragging: false, snapReady: false)
        switch outcome {
        case .expand:
            applyInteractiveFrames()
            model.expandIsland(reason: .manualTap)
        case .snapToDocked:
            model.setPreferredShellStyle(.dockedNotch)
        case .detachToFloating:
            model.setPreferredShellStyle(.floatingCapsule)
        case .springBack:
            reposition(animated: true)
        case .tracking:
            break
        }
    }

    private func dragSample(
        translationY: CGFloat,
        totalDistance: CGFloat,
        phase: IslandShellDragPhase
    ) -> IslandShellDragLogic.Sample? {
        guard let model else {
            return nil
        }
        let style = model.effectiveShellStyle
        return IslandShellDragLogic.Sample(
            style: style,
            screenHasHardwareNotch: model.screenHasHardwareNotch,
            translationY: translationY,
            totalDistance: totalDistance,
            restingTopInset: IslandShellStyleLogic.restingTopInset(for: style),
            phase: phase
        )
    }

    fileprivate func handleClosedActivationHover(_ hovering: Bool) {
        model?.setIslandClosedHovering(hovering)
    }

    private func screenPoint(for event: NSEvent) -> NSPoint {
        if let window = event.window {
            return window.convertPoint(toScreen: event.locationInWindow)
        }

        return NSEvent.mouseLocation
    }

    static func rectContainsIncludingEdges(_ rect: NSRect, point: NSPoint) -> Bool {
        // NSRect.contains excludes maxX/maxY; closed-notch top-edge clicks
        // should still count as valid interactions.
        point.x >= rect.minX
            && point.x <= rect.maxX
            && point.y >= rect.minY
            && point.y <= rect.maxY
    }

    private func makeClosedActivationPanel(frame: NSRect) -> IslandClosedActivationPanel {
        let panel = IslandClosedActivationPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = .statusBar
        panel.sharingType = .readOnly
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.fullScreenAuxiliary, .stationary, .canJoinAllSpaces, .ignoresCycle]
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.ignoresMouseEvents = false

        let activationView = IslandClosedActivationView(frame: NSRect(origin: .zero, size: frame.size))
        activationView.autoresizingMask = [.width, .height]
        activationView.notchController = self
        panel.contentView = activationView

        return panel
    }
}

private final class IslandShellPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class IslandClosedActivationPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class IslandShellHostingView<Content: View>: NSHostingView<Content> {
    weak var notchController: IslandShellController?

    override var isOpaque: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        NSApplication.shared.activate(ignoringOtherApps: true)
        window?.makeKey()
        super.mouseDown(with: event)
    }

    required init(rootView: Content) {
        super.init(rootView: rootView)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let controller = notchController,
              let model = controller.model else {
            return nil
        }

        let rect = controller.hitTestRect(for: model, in: bounds)
        guard IslandShellController.rectContainsIncludingEdges(rect, point: point) else {
            return nil
        }

        return super.hitTest(point) ?? self
    }
}

private final class IslandClosedActivationView: NSView {
    weak var notchController: IslandShellController?
    private var hoverTrackingArea: NSTrackingArea?

    override var isOpaque: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        guard let controller = notchController else {
            return
        }
        if controller.closedActivationExpandsImmediately {
            controller.handleClosedActivationMouseDown()
            return
        }

        let start = NSEvent.mouseLocation
        guard let window else {
            return
        }
        while true {
            guard let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) else {
                break
            }
            let latest = NSEvent.mouseLocation
            let translationY = latest.y - start.y
            let totalDistance = hypot(latest.x - start.x, latest.y - start.y)
            if next.type == .leftMouseUp {
                controller.handleClosedActivationDragEnded(translationY: translationY, totalDistance: totalDistance)
                break
            }
            controller.handleClosedActivationDragChanged(translationY: translationY, totalDistance: totalDistance)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        notchController?.handleClosedActivationHover(true)
    }

    override func mouseExited(with event: NSEvent) {
        notchController?.handleClosedActivationHover(false)
    }

    override func updateTrackingAreas() {
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
            self.hoverTrackingArea = nil
        }

        super.updateTrackingAreas()

        let trackingArea = NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        hoverTrackingArea = trackingArea
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            notchController?.handleClosedActivationHover(false)
        }
    }
}

extension NSScreen {
    var codexIslandHardwareNotchRect: NSRect? {
        guard safeAreaInsets.top > 0 else {
            return nil
        }

        let notchSize = codexIslandNotchSize
        return NSRect(
            x: frame.midX - notchSize.width / 2,
            y: frame.maxY - notchSize.height,
            width: notchSize.width,
            height: notchSize.height
        )
    }

    var codexIslandExpandedContentTopClearance: CGFloat {
        safeAreaInsets.top > 0 ? safeAreaInsets.top : 0
    }

    var codexIslandClosedContentNotchExclusionWidth: CGFloat {
        safeAreaInsets.top > 0 ? codexIslandNotchSize.width : 0
    }

    var codexIslandNotchSize: CGSize {
        guard safeAreaInsets.top > 0 else {
            return islandDefaultNotchSize
        }

        let notchHeight = safeAreaInsets.top
        let leftPadding = auxiliaryTopLeftArea?.width ?? 0
        let rightPadding = auxiliaryTopRightArea?.width ?? 0
        let notchWidth = frame.width - leftPadding - rightPadding + 4
        return CGSize(width: notchWidth, height: notchHeight)
    }

    var codexIslandCompactWidth: CGFloat {
        codexIslandNotchSize.width
    }

    var codexIslandClosedHeight: CGFloat {
        if safeAreaInsets.top > 0 {
            return safeAreaInsets.top
        }

        return islandDefaultNotchSize.height
    }
}
