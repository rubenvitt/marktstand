import AppKit
import CloudKit
import MarktstandStore

/// Teilen-Fenster von macOS für eine Liste.
@MainActor
final class CloudSharing: NSObject, @preconcurrency NSCloudSharingServiceDelegate {
    /// Der Dienst hält seinen Delegate nicht selbst.
    private static var current: CloudSharing?
    private let model: AppModel

    private init(_ model: AppModel) { self.model = model }

    static func share(_ list: ShoppingList, _ model: AppModel) async {
        guard let share = await model.share(for: list), let cloud = model.cloud,
              let service = NSSharingService(named: .cloudSharing)
        else { return }
        let provider = NSItemProvider()
        provider.registerCKShare(
            share, container: cloud.transport.container,
            allowedSharingOptions: CKAllowedSharingOptions(
                allowedParticipantPermissionOptions: .readWrite, allowedParticipantAccessOptions: .specifiedRecipientsOnly))
        let delegate = CloudSharing(model)
        current = delegate
        service.delegate = delegate
        service.perform(withItems: [provider])
    }

    func options(for service: NSSharingService, share provider: NSItemProvider) -> NSSharingService.CloudKitOptions {
        [.allowPrivate, .allowReadWrite]
    }

    func sharingService(_ service: NSSharingService, didCompleteForItems items: [Any], error: (any Error)?) {
        if let error { model.store.addLog("Freigabe nicht gespeichert", error: error) }
        model.sync()
        Self.current = nil
    }
}
