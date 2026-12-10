import SwiftUI

/// With the macOS 27 SDK `@State` is a macro whose plugin ships only with full Xcode.
/// This alias points at the same property wrapper so the app also builds with the
/// Command Line Tools.
typealias ViewState<Value> = SwiftUI.State<Value>
