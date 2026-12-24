import CoreGraphics
import XCTest
@testable import IslandLogic

final class IslandShellStyleLogicTests: XCTestCase {
    func testEffectiveStyleForcesDockedNotchWhenHardwareNotchIsPresent() {
        XCTAssertEqual(
            IslandShellStyleLogic.effectiveStyle(preferred: .floatingCapsule, screenHasHardwareNotch: true),
            .dockedNotch
        )
        XCTAssertEqual(
            IslandShellStyleLogic.effectiveStyle(preferred: .dockedNotch, screenHasHardwareNotch: true),
            .dockedNotch
        )
    }

    func testEffectiveStyleRespectsPreferenceAndDefaultsToFloatingCapsule() {
        XCTAssertEqual(IslandShellPreferences.preferredStyle(storedRawValue: nil), .floatingCapsule)
        XCTAssertEqual(IslandShellPreferences.preferredStyle(storedRawValue: "not-a-style"), .floatingCapsule)
        XCTAssertEqual(IslandShellPreferences.preferredStyle(storedRawValue: "dockedNotch"), .dockedNotch)
        XCTAssertEqual(
            IslandShellStyleLogic.effectiveStyle(preferred: .floatingCapsule, screenHasHardwareNotch: false),
            .floatingCapsule
        )
        XCTAssertEqual(
            IslandShellStyleLogic.effectiveStyle(preferred: .dockedNotch, screenHasHardwareNotch: false),
            .dockedNotch
        )
    }

    func testCustomMenuBarVisibilityRequiresFloatingCapsuleAndSetting() {
        XCTAssertTrue(
            IslandShellPreferences.customMenuBarEnabled(hasStoredValue: false, storedValue: false)
        )
        XCTAssertFalse(
            IslandShellPreferences.customMenuBarEnabled(hasStoredValue: true, storedValue: false)
        )
        XCTAssertTrue(
            IslandShellStyleLogic.customMenuBarIsVisible(effectiveStyle: .floatingCapsule, settingEnabled: true)
        )
        XCTAssertFalse(
            IslandShellStyleLogic.customMenuBarIsVisible(effectiveStyle: .floatingCapsule, settingEnabled: false)
        )
        XCTAssertFalse(
            IslandShellStyleLogic.customMenuBarIsVisible(effectiveStyle: .dockedNotch, settingEnabled: true)
        )

        let notchEffective = IslandShellStyleLogic.effectiveStyle(
            preferred: .floatingCapsule,
            screenHasHardwareNotch: true
        )
        XCTAssertFalse(
            IslandShellStyleLogic.customMenuBarIsVisible(effectiveStyle: notchEffective, settingEnabled: true)
        )
    }

    func testClickExpandsBelowFivePointsAndDragDoesNot() {
        let click = endedSample(style: .floatingCapsule, translationY: 4.9, totalDistance: 4.9, restingTopInset: 10)
        XCTAssertEqual(IslandShellDragLogic.resolve(click), .expand)

        let drag = endedSample(style: .floatingCapsule, translationY: 5, totalDistance: 5, restingTopInset: 10)
        XCTAssertEqual(IslandShellDragLogic.resolve(drag), .springBack)

        let horizontal = endedSample(style: .dockedNotch, translationY: 0, totalDistance: 6, restingTopInset: 0)
        XCTAssertEqual(IslandShellDragLogic.resolve(horizontal), .springBack)
    }

    func testFloatingDragSnapsNearTheTopAndSpringsBackOtherwise() {
        let nearByDelta = endedSample(style: .floatingCapsule, translationY: 10, totalDistance: 10, restingTopInset: 10)
        XCTAssertEqual(IslandShellDragLogic.resolve(nearByDelta), .snapToDocked)

        let nearByProximity = endedSample(style: .floatingCapsule, translationY: 7, totalDistance: 7, restingTopInset: 10)
        XCTAssertEqual(IslandShellDragLogic.resolve(nearByProximity), .snapToDocked)

        let short = endedSample(style: .floatingCapsule, translationY: 6, totalDistance: 6, restingTopInset: 10)
        XCTAssertEqual(IslandShellDragLogic.resolve(short), .springBack)

        let tracking = IslandShellDragLogic.resolve(
            sample(style: .floatingCapsule, translationY: 12, totalDistance: 12, restingTopInset: 10, phase: .changed)
        )
        XCTAssertEqual(tracking, .tracking(upwardTranslation: 10, snapReady: true))
    }

    func testDockedDragDetachesAfterEighteenPoints() {
        let detach = endedSample(style: .dockedNotch, translationY: -18, totalDistance: 18, restingTopInset: 0)
        XCTAssertEqual(IslandShellDragLogic.resolve(detach), .detachToFloating)

        let stay = endedSample(style: .dockedNotch, translationY: -17.9, totalDistance: 17.9, restingTopInset: 0)
        XCTAssertEqual(IslandShellDragLogic.resolve(stay), .springBack)

        let upward = endedSample(style: .dockedNotch, translationY: 24, totalDistance: 24, restingTopInset: 0)
        XCTAssertEqual(IslandShellDragLogic.resolve(upward), .springBack)
    }

    func testHardwareNotchDragAlwaysExpandsAndCannotDetach() {
        XCTAssertTrue(IslandShellStyleLogic.expandsOnMouseDown(screenHasHardwareNotch: true))
        XCTAssertFalse(IslandShellStyleLogic.expandsOnMouseDown(screenHasHardwareNotch: false))

        let dragged = endedSample(
            style: .dockedNotch,
            translationY: -40,
            totalDistance: 40,
            restingTopInset: 0,
            screenHasHardwareNotch: true
        )
        XCTAssertEqual(IslandShellDragLogic.resolve(dragged), .expand)
    }

    func testClosedFloatingCornerRadiusIsHalfTheHeight() {
        XCTAssertEqual(IslandShellStyleLogic.closedCornerRadius(closedHeight: 38), 19)
        XCTAssertEqual(IslandShellStyleLogic.restingTopInset(for: .floatingCapsule), 10)
        XCTAssertEqual(IslandShellStyleLogic.restingTopInset(for: .dockedNotch), 0)
    }

    func testMenuBarCentersOnTheCapsuleAndKeepsTheTopEdgeClear() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 1000)
        let capsule = CGRect(x: 554, y: 952, width: 332, height: 38)
        let split = IslandMenuBarLayout.split(screenFrame: screen, closedCapsuleFrame: capsule, obstructionWidth: 368)

        XCTAssertEqual(split.barFrame.midY, capsule.midY, accuracy: 0.001)
        XCTAssertLessThanOrEqual(split.barFrame.maxY, screen.maxY - IslandShellStyleLogic.menuBarEdgeClearance)
        XCTAssertEqual(split.left.minX, screen.minX, accuracy: 0.001)
        XCTAssertEqual(split.right.maxX, screen.maxX, accuracy: 0.001)
        XCTAssertLessThanOrEqual(split.left.maxX, split.right.minX)
        XCTAssertGreaterThanOrEqual(split.right.minX - split.left.maxX, 368)

        let crowdedCapsule = CGRect(x: 620, y: 984, width: 200, height: 28)
        let crowded = IslandMenuBarLayout.split(
            screenFrame: screen,
            closedCapsuleFrame: crowdedCapsule,
            obstructionWidth: 200
        )
        XCTAssertEqual(
            crowded.barFrame.maxY,
            screen.maxY - IslandShellStyleLogic.menuBarEdgeClearance,
            accuracy: 0.001
        )
    }

    func testNetworkKindPrefersWiFiThenWired() {
        XCTAssertEqual(IslandMenuBarNetworkKind.resolve(isSatisfied: false, usesWiFi: true, usesWired: true), .disconnected)
        XCTAssertEqual(IslandMenuBarNetworkKind.resolve(isSatisfied: true, usesWiFi: true, usesWired: true), .wifi)
        XCTAssertEqual(IslandMenuBarNetworkKind.resolve(isSatisfied: true, usesWiFi: false, usesWired: true), .wired)
        XCTAssertEqual(IslandMenuBarNetworkKind.resolve(isSatisfied: true, usesWiFi: false, usesWired: false), .other)
    }

    private func endedSample(
        style: IslandShellStyle,
        translationY: CGFloat,
        totalDistance: CGFloat,
        restingTopInset: CGFloat,
        screenHasHardwareNotch: Bool = false
    ) -> IslandShellDragLogic.Sample {
        sample(
            style: style,
            translationY: translationY,
            totalDistance: totalDistance,
            restingTopInset: restingTopInset,
            phase: .ended,
            screenHasHardwareNotch: screenHasHardwareNotch
        )
    }

    private func sample(
        style: IslandShellStyle,
        translationY: CGFloat,
        totalDistance: CGFloat,
        restingTopInset: CGFloat,
        phase: IslandShellDragPhase,
        screenHasHardwareNotch: Bool = false
    ) -> IslandShellDragLogic.Sample {
        IslandShellDragLogic.Sample(
            style: style,
            screenHasHardwareNotch: screenHasHardwareNotch,
            translationY: translationY,
            totalDistance: totalDistance,
            restingTopInset: restingTopInset,
            phase: phase
        )
    }
}
