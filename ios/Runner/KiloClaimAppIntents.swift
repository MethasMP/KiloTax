import Foundation
#if canImport(AppIntents)
import AppIntents

@available(iOS 16.0, *)
struct StartKiloClaimTripIntent: AppIntent {
    static var title: LocalizedStringResource = "Start KiloClaim Trip"
    static var description = IntentDescription("Arms and starts KiloClaim trip tracking when you connect to CarPlay or vehicle Bluetooth.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        await MainActor.run {
            KiloClaimBackgroundEngine.shared.armPassiveDetectionIfAuthorized()
            KiloClaimBackgroundEngine.shared.startNativeRecording()
        }
        return .result(dialog: "KiloClaim trip tracking started.")
    }
}

@available(iOS 16.0, *)
struct ArmKiloClaimTripIntent: AppIntent {
    static var title: LocalizedStringResource = "Arm KiloClaim Auto-Tracking"
    static var description = IntentDescription("Arms KiloClaim in the background so it starts recording as soon as you drive.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        await MainActor.run {
            KiloClaimBackgroundEngine.shared.armPassiveDetectionIfAuthorized()
        }
        return .result(dialog: "KiloClaim is armed and ready for your drive.")
    }
}

@available(iOS 16.0, *)
struct KiloClaimShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartKiloClaimTripIntent(),
            phrases: [
                "Start trip in \(.applicationName)",
                "Start driving in \(.applicationName)"
            ],
            shortTitle: "Start Trip",
            systemImageName: "car.fill"
        )
        AppShortcut(
            intent: ArmKiloClaimTripIntent(),
            phrases: [
                "Arm \(.applicationName) for driving"
            ],
            shortTitle: "Arm Auto-Tracking",
            systemImageName: "location.fill"
        )
    }
}
#endif
