import SwiftUI

/// Opens a library series in a details column instead of pushing it, when a library sits
/// beside one. The iPad shell now pushes the series over the whole page (its title page has a
/// side panel of its own), so nothing sets it; the library views still read it.
struct LibraryOpener: Sendable {
    /// The series shown in the details column.
    var selected: Int64?
    let open: @MainActor @Sendable (Int64) -> Void
}

extension EnvironmentValues {
    @Entry var libraryOpener: LibraryOpener?
}
