#if SNAPSHOT
import SwiftUI
// Owned by the worker of this folder. Register states with fixtures (setup closure mutates the env, e.g. start a session).
@MainActor func registerMainWindowSnapshots() {
    SnapshotRegistry.add("MainWindowView", size: CGSize(width: 720, height: 600)) { _ in AnyView(MainWindowView()) }
}
#endif
