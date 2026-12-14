#if SNAPSHOT
import SwiftUI
// OWNER: lead. Each feature folder adds a `registerXxxSnapshots()` function in its own Snapshots.swift
// (inside #if SNAPSHOT); list them here.
@MainActor func registerAllSnapshots() {
    registerMenuBarSnapshots()
    registerMainWindowSnapshots()
    registerReminderPanelSnapshots()
}
#endif
