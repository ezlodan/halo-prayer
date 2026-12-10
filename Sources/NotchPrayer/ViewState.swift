import SwiftUI

/// `@State` is a macro in the macOS 27 SDK whose plugin ships only with full Xcode.
/// Referencing the underlying property wrapper through this alias builds with the
/// Command Line Tools too, and behaves identically.
typealias ViewState<Value> = SwiftUI.State<Value>
