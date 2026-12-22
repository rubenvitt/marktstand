import SwiftUI

// Gibt es nur auf iOS. Leer nachgebaut, damit die gemeinsamen Einstellungen ohne `#if` auskommen.
enum TitleDisplayMode { case inline }
enum Autocapitalization { case never }

extension View {
    func navigationBarTitleDisplayMode(_ mode: TitleDisplayMode) -> some View { self }
    func textInputAutocapitalization(_ value: Autocapitalization) -> some View { self }
}
