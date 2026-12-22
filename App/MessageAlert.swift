import SwiftUI

extension View {
    /// Meldungen des Modells. Liegt ein Blatt darüber (`isCovered`), muss es sie selbst zeigen.
    func messageAlert(_ model: AppModel, isCovered: Bool = false) -> some View {
        alert(
            "Hinweis", isPresented: Binding { model.message != nil && !isCovered } set: { if !$0, !isCovered { model.message = nil } }
        ) {} message: { Text(model.message ?? "") }
    }
}
