import SwiftUI

/// Wraps tab content in a standard `ScrollView` at runtime, while pinning content to the top
/// edge under `#if SNAPSHOT` because macOS SwiftUI `ImageRenderer` draws `ScrollView` blank.
struct MainWindowScrollContainer<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        #if SNAPSHOT
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                content
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .clipped()
        #else
        ScrollView {
            content
        }
        #endif
    }
}
