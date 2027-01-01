import SwiftUI

extension View {
    /// Lays `layer` over the split view's detail column, from outside the split view.
    ///
    /// Laid over the navigation stack itself it goes missing: macOS puts an opened page's own
    /// view above anything SwiftUI draws over the stack. The detail column is the trailing one,
    /// so its size is enough to place the layer on it.
    func overDetail<Layer: View>(_ size: CGSize, @ViewBuilder _ layer: () -> Layer) -> some View {
        overlay(alignment: .bottomTrailing) {
            layer().frame(width: size.width, height: size.height)
        }
    }
}
