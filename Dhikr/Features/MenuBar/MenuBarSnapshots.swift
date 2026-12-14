#if SNAPSHOT
import SwiftUI
// Owned by the worker of this folder. Register states with fixtures (setup closure mutates the env, e.g. start a session).
@MainActor func registerMenuBarSnapshots() {
    SnapshotRegistry.add("PopoverRootView", size: CGSize(width: 360, height: 640)) { _ in AnyView(PopoverRootView()) }
}
#endif
