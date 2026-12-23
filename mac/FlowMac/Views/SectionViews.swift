import SwiftUI

extension EnvironmentValues {
    /// Set on the copy of a page shown beneath a back swipe, which must not start loading anything.
    @Entry var isSwipeUnderlay = false
}
