import CloudKit
import MarktstandStore
import SwiftUI

/// Teilen-Blatt von iOS für eine vorhandene Freigabe.
struct SharingView: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer
    let store: ListStore

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(title: share[CKShare.SystemFieldKey.title] as? String, store: store) }

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let title: String?
        let store: ListStore
        init(title: String?, store: ListStore) {
            self.title = title
            self.store = store
        }
        func itemTitle(for controller: UICloudSharingController) -> String? { title }
        func cloudSharingController(_ controller: UICloudSharingController, failedToSaveShareWithError error: any Error) {
            store.addLog("Freigabe nicht gespeichert", error: error)
        }
    }
}
