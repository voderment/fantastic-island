import AppKit
import Combine
import SwiftUI

struct FanModuleRenderState {
    let animationState: IslandFanAnimationState
    let logoPreset: WindDriveLogoPreset
    let customImage: NSImage?
    let machineKind: FanMachineKind
    let airConditionerIsOn: Bool
    let airConditionerTemperature: Int
}

enum FanAirConditionerTemperatureRange {
    static let minimum = 16
    static let maximum = 30
    static let defaultValue = 24
}

@MainActor
final class FanModuleModel: ObservableObject, IslandModule {
    static let moduleID = "fan"

    let id = FanModuleModel.moduleID
    let title = "Fan"
    let symbolName = "fanblades.fill"
    let iconAssetName: String? = "fanicon"

    @Published private(set) var animationState = IslandFanAnimationState(
        anchorDate: .now,
        anchorDegrees: 0,
        rotationPeriod: 2,
        isSpinning: false
    )
    @Published private(set) var logoPreset: WindDriveLogoPreset = .defaultMark
    @Published private(set) var customImage: NSImage?
    @Published private(set) var machineKind: FanMachineKind = .fan
    @Published private(set) var airConditionerIsOn = true
    @Published private(set) var airConditionerTemperature = FanAirConditionerTemperatureRange.defaultValue

    var collapsedSummaryItems: [CollapsedSummaryItem] { [] }
    var taskActivityContribution = TaskActivityContribution()
    var allowsInternalScrolling: Bool { false }

    var preferredOpenedContentHeight: CGFloat {
        CodexIslandChromeMetrics.moduleChromeHeight + FanModuleMetrics.visualHeight
    }

    func makeRenderSnapshot(presentation: IslandModulePresentationContext) -> IslandModuleRenderSnapshot {
        IslandModuleRenderSnapshot(
            id: "\(id)::\(presentation.cacheKey)",
            moduleID: id,
            presentation: presentation,
            preferredHeight: preferredOpenedContentHeight,
            allowsInternalScrolling: allowsInternalScrolling,
            view: AnyView(FanModuleContentView(state: makeRenderState()))
        )
    }

    func makeLiveContentView(presentation: IslandModulePresentationContext) -> AnyView {
        AnyView(FanModuleLiveContentView(model: self))
    }

    func updatePresentation(
        animationState: IslandFanAnimationState,
        logoPreset: WindDriveLogoPreset,
        customImage: NSImage?,
        machineKind: FanMachineKind
    ) {
        let currentImageIdentifier = self.customImage.map(ObjectIdentifier.init)
        let nextImageIdentifier = customImage.map(ObjectIdentifier.init)
        guard self.animationState != animationState
            || self.logoPreset != logoPreset
            || currentImageIdentifier != nextImageIdentifier
            || self.machineKind != machineKind else {
            return
        }

        self.animationState = animationState
        self.logoPreset = logoPreset
        self.customImage = customImage
        self.machineKind = machineKind
    }

    func setAirConditionerPower(_ isOn: Bool) {
        guard airConditionerIsOn != isOn else {
            return
        }

        airConditionerIsOn = isOn
    }

    func decreaseAirConditionerTemperature() {
        setAirConditionerTemperature(airConditionerTemperature - 1)
    }

    func increaseAirConditionerTemperature() {
        setAirConditionerTemperature(airConditionerTemperature + 1)
    }

    func makeRenderState() -> FanModuleRenderState {
        FanModuleRenderState(
            animationState: animationState,
            logoPreset: logoPreset,
            customImage: customImage,
            machineKind: machineKind,
            airConditionerIsOn: airConditionerIsOn,
            airConditionerTemperature: airConditionerTemperature
        )
    }

    private func setAirConditionerTemperature(_ temperature: Int) {
        let clampedTemperature = min(
            FanAirConditionerTemperatureRange.maximum,
            max(FanAirConditionerTemperatureRange.minimum, temperature)
        )
        guard airConditionerTemperature != clampedTemperature else {
            return
        }

        airConditionerTemperature = clampedTemperature
    }
}
