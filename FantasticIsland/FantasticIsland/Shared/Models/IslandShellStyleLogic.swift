import CoreGraphics
import Foundation

// Pure shell-style, drag, and custom menu bar decisions. The app target and
// the IslandLogic tests both compile this file.

nonisolated enum IslandShellStyle: String, CaseIterable, Equatable, Hashable, Sendable {
    case floatingCapsule
    case dockedNotch

    var settingsTitle: String {
        switch self {
        case .floatingCapsule:
            return "Floating Capsule"
        case .dockedNotch:
            return "Docked Notch"
        }
    }
}

nonisolated enum IslandShellPreferences {
    static func preferredStyle(storedRawValue: String?) -> IslandShellStyle {
        guard let storedRawValue, let style = IslandShellStyle(rawValue: storedRawValue) else {
            return .floatingCapsule
        }
        return style
    }

    /// Missing values stay on. An explicit stored false must remain false.
    static func customMenuBarEnabled(hasStoredValue: Bool, storedValue: Bool) -> Bool {
        hasStoredValue ? storedValue : true
    }
}

nonisolated enum IslandShellStyleLogic {
    static let floatingTopMargin: CGFloat = 10
    static let openedCornerRadius: CGFloat = 28
    static let clickDistance: CGFloat = 5
    static let snapUpwardDelta: CGFloat = 10
    static let snapTopProximity: CGFloat = 3
    static let detachDownwardDelta: CGFloat = 18
    static let maximumDownwardTranslation: CGFloat = 280
    static let menuBarHeight: CGFloat = 30
    static let menuBarEdgeClearance: CGFloat = 3
    static let menuBarClosedGapPadding: CGFloat = 18

    static func effectiveStyle(preferred: IslandShellStyle, screenHasHardwareNotch: Bool) -> IslandShellStyle {
        screenHasHardwareNotch ? .dockedNotch : preferred
    }

    static func customMenuBarIsVisible(effectiveStyle: IslandShellStyle, settingEnabled: Bool) -> Bool {
        effectiveStyle == .floatingCapsule && settingEnabled
    }

    static func closedCornerRadius(closedHeight: CGFloat) -> CGFloat {
        max(0, closedHeight / 2)
    }

    static func restingTopInset(for style: IslandShellStyle) -> CGFloat {
        style == .floatingCapsule ? floatingTopMargin : 0
    }

    /// Hardware-notch screens keep the original mouse-down expand. Everywhere else, click and drag split on mouse-up.
    static func expandsOnMouseDown(screenHasHardwareNotch: Bool) -> Bool {
        screenHasHardwareNotch
    }
}

nonisolated enum IslandShellDragPhase: Equatable, Sendable {
    case changed
    case ended
}

nonisolated enum IslandShellDragOutcome: Equatable, Sendable {
    /// `upwardTranslation` is positive when the shell moves toward the top of the screen.
    case tracking(upwardTranslation: CGFloat, snapReady: Bool)
    case expand
    case snapToDocked
    case detachToFloating
    case springBack
}

nonisolated enum IslandShellDragLogic {
    struct Sample: Equatable, Sendable {
        var style: IslandShellStyle
        var screenHasHardwareNotch: Bool
        /// Screen-space delta from mouse-down. Positive moves the pointer upward.
        var translationY: CGFloat
        var totalDistance: CGFloat
        var restingTopInset: CGFloat
        var phase: IslandShellDragPhase
    }

    static func resolve(_ sample: Sample) -> IslandShellDragOutcome {
        if sample.screenHasHardwareNotch {
            return .expand
        }

        let upward = displayedUpwardTranslation(
            translationY: sample.translationY,
            restingTopInset: sample.restingTopInset
        )
        let snapReady = isSnapReady(
            style: sample.style,
            translationY: sample.translationY,
            restingTopInset: sample.restingTopInset
        )

        switch sample.phase {
        case .changed:
            return .tracking(upwardTranslation: upward, snapReady: snapReady)
        case .ended:
            if sample.totalDistance < IslandShellStyleLogic.clickDistance {
                return .expand
            }
            switch sample.style {
            case .floatingCapsule:
                return snapReady ? .snapToDocked : .springBack
            case .dockedNotch:
                let downward = max(0, -sample.translationY)
                if downward >= IslandShellStyleLogic.detachDownwardDelta {
                    return .detachToFloating
                }
                return .springBack
            }
        }
    }

    static func displayedUpwardTranslation(translationY: CGFloat, restingTopInset: CGFloat) -> CGFloat {
        let upwardLimited = min(translationY, max(0, restingTopInset))
        return max(upwardLimited, -IslandShellStyleLogic.maximumDownwardTranslation)
    }

    static func isSnapReady(style: IslandShellStyle, translationY: CGFloat, restingTopInset: CGFloat) -> Bool {
        guard style == .floatingCapsule, translationY > 0 else {
            return false
        }
        if translationY >= IslandShellStyleLogic.snapUpwardDelta {
            return true
        }
        let applied = displayedUpwardTranslation(translationY: translationY, restingTopInset: restingTopInset)
        let topDistance = restingTopInset - applied
        return topDistance <= IslandShellStyleLogic.snapTopProximity
    }
}

nonisolated struct IslandMenuBarSplit: Equatable, Sendable {
    var left: CGRect
    var right: CGRect
    var barFrame: CGRect
}

nonisolated enum IslandMenuBarLayout {
    /// Two regions split around the island. The bar's vertical center matches the closed capsule unless the top edge clearance forces it down.
    static func split(
        screenFrame: CGRect,
        closedCapsuleFrame: CGRect,
        obstructionWidth: CGFloat,
        barHeight: CGFloat = IslandShellStyleLogic.menuBarHeight,
        edgeClearance: CGFloat = IslandShellStyleLogic.menuBarEdgeClearance
    ) -> IslandMenuBarSplit {
        let midY = closedCapsuleFrame.midY
        var barMinY = midY - (barHeight / 2)
        let maxBarMaxY = screenFrame.maxY - edgeClearance
        if barMinY + barHeight > maxBarMaxY {
            barMinY = maxBarMaxY - barHeight
        }
        if barMinY < screenFrame.minY {
            barMinY = screenFrame.minY
        }

        let gapWidth = max(obstructionWidth, closedCapsuleFrame.width, 0)
        let gapMinX = screenFrame.midX - (gapWidth / 2)
        let gapMaxX = gapMinX + gapWidth
        let left = CGRect(
            x: screenFrame.minX,
            y: barMinY,
            width: max(0, gapMinX - screenFrame.minX),
            height: barHeight
        )
        let right = CGRect(
            x: min(screenFrame.maxX, gapMaxX),
            y: barMinY,
            width: max(0, screenFrame.maxX - gapMaxX),
            height: barHeight
        )
        let barFrame = CGRect(x: screenFrame.minX, y: barMinY, width: screenFrame.width, height: barHeight)
        return IslandMenuBarSplit(left: left, right: right, barFrame: barFrame)
    }
}

nonisolated enum IslandMenuBarNetworkKind: Equatable, Sendable {
    case wifi
    case wired
    case other
    case disconnected

    static func resolve(isSatisfied: Bool, usesWiFi: Bool, usesWired: Bool) -> IslandMenuBarNetworkKind {
        guard isSatisfied else {
            return .disconnected
        }
        if usesWiFi {
            return .wifi
        }
        if usesWired {
            return .wired
        }
        return .other
    }

    var symbolName: String {
        switch self {
        case .wifi:
            return "wifi"
        case .wired:
            return "cable.connector"
        case .other:
            return "network"
        case .disconnected:
            return "wifi.slash"
        }
    }
}
