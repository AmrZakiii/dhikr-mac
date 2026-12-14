import SwiftUI

/// Direct adapter to N1's contract `PlanEditorView(context:onDone:)`.
struct PlanEditorHost: View {
    let context: PlanEditorContext
    var onDone: (() -> Void)?

    var body: some View {
        PlanEditorView(context: context, onDone: onDone)
    }
}
