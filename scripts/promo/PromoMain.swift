#if PROMO
import AppKit
import Foundation
import SwiftUI

// MARK: - Snapshot Compatibility Shims (SnapshotMain.swift is excluded when building Promo)

#if SNAPSHOT
@MainActor enum SnapshotRegistry {
    static func add(
        _ name: String,
        size: CGSize = CGSize(width: 360, height: 640),
        setup: @escaping (AppEnvironment) -> Void = { _ in },
        _ make: @escaping (AppEnvironment) -> AnyView
    ) {}
}

final class SnapNotifier: NotificationScheduling {
    func schedule(_ r: Reminder, silent: Bool) {}
    func cancel(requestIds: [String]) {}
}

final class SnapWake: WakeScheduling {
    func scheduleWake(at date: Date?) {}
}

final class SnapHeartbeat: HeartbeatStore {
    var lastHeartbeat: Date?
    var cleanShutdown = true
}

let snapshotNow = Date(timeIntervalSince1970: 1_797_240_000)
#endif

// MARK: - Promo Environment Mocks

final class PromoNotifier: NotificationScheduling {
    func schedule(_ r: Reminder, silent: Bool) {}
    func cancel(requestIds: [String]) {}
}

final class PromoWake: WakeScheduling {
    func scheduleWake(at date: Date?) {}
}

final class PromoHeartbeat: HeartbeatStore {
    var lastHeartbeat: Date?
    var cleanShutdown = true
}

final class PromoClock: Clock {
    var current: Date
    init(_ date: Date) { self.current = date }
    func now() -> Date { current }
}

// MARK: - Promo Entry Point

@main struct PromoMain {
    private static let fps: Double = 30.0
    private static let totalDuration: Double = 22.0
    private static let totalFrames: Int = Int(fps * totalDuration) // 660 frames
    private static let promoNow = Date(timeIntervalSince1970: 1_797_240_000)

    @MainActor static func main() {
        _ = NSApplication.shared
        NSApp.appearance = NSAppearance(named: .aqua)

        let args = CommandLine.arguments
        let outDir = args.count > 1 ? args[1] : "build/promo/frames-en"
        let langArg = args.count > 2 ? args[2].lowercased() : "en"
        let iconPath = args.count > 3 ? args[3] : "Dhikr/Resources/AppIcon.iconset/icon_512x512@2x.png"

        let lang: AppLanguage = (langArg == "ar") ? .ar : .en

        do {
            try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        } catch {
            fputs("Failed to create output directory \(outDir): \(error)\n", stderr)
            exit(1)
        }

        guard let appIcon = loadAppIcon(path: iconPath) else {
            fputs("Failed to load app icon at \(iconPath)\n", stderr)
            exit(1)
        }

        // Build and reuse environments once for performance.
        let pendingEnv = makePromoEnv(lang: lang, confirmPendingReminder: false)
        let activeEnv = makePromoEnv(lang: lang, confirmPendingReminder: true)

        for frame in 0..<totalFrames {
            let t = Double(frame) / fps
            autoreleasepool {
                let root = PromoCompositionView(
                    t: t,
                    lang: lang,
                    appIcon: appIcon,
                    pendingEnv: pendingEnv,
                    activeEnv: activeEnv
                )
                .environment(\.colorScheme, .light)
                .environment(\.locale, pendingEnv.settings.locale)
                .environment(\.layoutDirection, pendingEnv.settings.layoutDirection)
                .frame(width: 1920, height: 1080)

                let renderer = ImageRenderer(content: root)
                renderer.scale = 1
                guard let cgImage = renderer.cgImage else {
                    fputs("ImageRenderer failed at frame \(frame)\n", stderr)
                    exit(1)
                }
                let rep = NSBitmapImageRep(cgImage: cgImage)
                guard let pngData = rep.representation(using: .png, properties: [:]) else {
                    fputs("PNG encoding failed at frame \(frame)\n", stderr)
                    exit(1)
                }
                let filename = String(format: "f%05d.png", frame)
                let fileURL = URL(fileURLWithPath: outDir).appendingPathComponent(filename)
                do {
                    try pngData.write(to: fileURL)
                } catch {
                    fputs("Write failed for \(filename): \(error)\n", stderr)
                    exit(1)
                }
            }

            if frame % 30 == 0 || frame == totalFrames - 1 {
                print("[\(lang.rawValue)] rendered frame \(frame + 1)/\(totalFrames)")
                fflush(stdout)
            }
        }
    }

    private static func loadAppIcon(path: String) -> NSImage? {
        if let img = NSImage(contentsOfFile: path) {
            return img
        }
        let fallback = "Dhikr/Resources/AppIcon.iconset/icon_512x512@2x.png"
        return NSImage(contentsOfFile: fallback)
    }

    @MainActor
    private static func makePromoEnv(lang: AppLanguage, confirmPendingReminder: Bool) -> AppEnvironment {
        let repo = InMemoryRepository()
        let defaults = UserDefaults(suiteName: "dhikr.promo.\(lang.rawValue).\(UUID().uuidString)")!
        let settings = SettingsStore(defaults: defaults)
        settings.language = lang
        settings.appearance = .light
        settings.displayMode = .progress
        settings.reminderPopupEnabled = true
        L10n.language = lang

        let clock = PromoClock(promoNow.addingTimeInterval(-30 * 60))
        let coordinator = SessionCoordinator(
            repository: repo,
            notifier: PromoNotifier(),
            wake: PromoWake(),
            clock: clock,
            settings: { settings.coordinatorSettings },
            heartbeatStore: PromoHeartbeat()
        )
        let notifications = NotificationService()
        notifications.authorization = .authorized

        let env = AppEnvironment(
            coordinator: coordinator,
            repository: repo,
            settings: settings,
            notifications: notifications,
            loginItem: LoginItemService(),
            clock: clock
        )

        // Plan totaling 100 recitations across 3 hours (10 batches of 10 every 18 min).
        // First phrase matches the required pending reminder phrase: "سُبْحَانَ اللَّهِ وَبِحَمْدِهِ".
        let plan = Plan(
            entries: [
                PlanEntry(phraseId: nil, phraseSnapshot: "سُبْحَانَ اللَّهِ وَبِحَمْدِهِ", target: 50),
                PlanEntry(phraseId: nil, phraseSnapshot: "الْحَمْدُ لِلَّهِ", target: 50)
            ],
            durationSeconds: 3 * 3600,
            batchSize: 10,
            mode: .smartMix
        )

        try? coordinator.start(plan: plan, allowFrequent: false)
        // Log 33 on the second target so total is 33/100 and the first target remains pending with count 10.
        if let targets = coordinator.state?.session.targets, targets.indices.contains(1) {
            _ = coordinator.logManual(targetId: targets[1].id, count: 33)
        }

        // Advance past the 18-minute interval so the reminder becomes .pending.
        clock.current = promoNow
        coordinator.handleWake()

        if confirmPendingReminder {
            coordinator.confirmCurrent() // Advances completed from 33/100 -> 43/100 (43%)
        }

        return env
    }
}

// MARK: - Easing & Timing Helpers

private enum PromoAnim {
    static func clamp01(_ x: Double) -> Double {
        min(max(x, 0.0), 1.0)
    }

    static func easeInOut(_ x: Double) -> Double {
        let t = clamp01(x)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    static func easeOut(_ x: Double) -> Double {
        let t = clamp01(x)
        return 1 - pow(1 - t, 3)
    }

    static func progress(_ t: Double, start: Double, end: Double) -> Double {
        guard end > start else { return t >= end ? 1.0 : 0.0 }
        return easeInOut((t - start) / (end - start))
    }

    static func window(_ t: Double, fadeInStart: Double, fadeInEnd: Double, fadeOutStart: Double, fadeOutEnd: Double) -> Double {
        let up = progress(t, start: fadeInStart, end: fadeInEnd)
        let down = 1.0 - progress(t, start: fadeOutStart, end: fadeOutEnd)
        return min(up, down)
    }
}

// MARK: - Promo Composition

private struct PromoCompositionView: View {
    let t: Double
    let lang: AppLanguage
    let appIcon: NSImage
    let pendingEnv: AppEnvironment
    let activeEnv: AppEnvironment

    private var isArabic: Bool { lang == .ar }

    // 0.4 s crossfades centered at scene boundaries 3.0 s and 18.5 s.
    private var titleOpacity: Double {
        1.0 - PromoAnim.progress(t, start: 2.8, end: 3.2)
    }

    private var desktopOpacity: Double {
        let enter = PromoAnim.progress(t, start: 2.8, end: 3.2)
        let exit = 1.0 - PromoAnim.progress(t, start: 18.3, end: 18.7)
        return min(enter, exit)
    }

    private var endCardOpacity: Double {
        PromoAnim.progress(t, start: 18.3, end: 18.7)
    }

    var body: some View {
        ZStack {
            DS.ivory

            if titleOpacity > 0.001 {
                TitleSceneView(t: t, lang: lang, appIcon: appIcon)
                    .opacity(titleOpacity)
            }

            if desktopOpacity > 0.001 {
                DesktopScenesView(
                    t: t,
                    lang: lang,
                    pendingEnv: pendingEnv,
                    activeEnv: activeEnv
                )
                .opacity(desktopOpacity)
            }

            if endCardOpacity > 0.001 {
                EndCardSceneView(t: t, lang: lang, appIcon: appIcon)
                    .opacity(endCardOpacity)
            }
        }
        .frame(width: 1920, height: 1080)
        .clipped()
    }
}

// MARK: - Scene 1: Title (0–3 s)

private struct TitleSceneView: View {
    let t: Double
    let lang: AppLanguage
    let appIcon: NSImage

    private var isArabic: Bool { lang == .ar }

    var body: some View {
        let iconIn = PromoAnim.easeOut(t / 0.85)
        let titleIn = PromoAnim.easeOut((t - 0.30) / 0.80)
        let tagIn = PromoAnim.easeOut((t - 0.65) / 0.80)

        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.965, green: 0.957, blue: 0.925),
                    DS.ivory,
                    Color(red: 0.925, green: 0.945, blue: 0.930)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Soft ambient sage/gold glow behind the app mark
            Circle()
                .fill(
                    RadialGradient(
                        colors: [DS.sage.opacity(0.28), DS.gold.opacity(0.12), Color.clear],
                        center: .center,
                        startRadius: 20,
                        endRadius: 420
                    )
                )
                .frame(width: 840, height: 840)
                .offset(y: -40)

            VStack(spacing: 28) {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 224, height: 224)
                    .shadow(color: DS.forest.opacity(0.22), radius: 36, x: 0, y: 18)
                    .scaleEffect(0.84 + 0.16 * iconIn)
                    .opacity(iconIn)

                VStack(spacing: 16) {
                    Text("ذِكْر")
                        .font(.system(size: 108, weight: .bold))
                        .foregroundStyle(DS.forest)
                        .environment(\.layoutDirection, .rightToLeft)
                        .offset(y: 22 * (1 - titleIn))
                        .opacity(titleIn)

                    Text(isArabic ? "أذكارك موزّعة على يومك" : "Your daily dhikr, spread across your day")
                        .font(.system(size: 44, weight: .medium))
                        .foregroundStyle(DS.forest.opacity(0.80))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 120)
                        .offset(y: 16 * (1 - tagIn))
                        .opacity(tagIn)
                }
            }
        }
        .frame(width: 1920, height: 1080)
    }
}

// MARK: - Scenes 2–5: Stylized Mac Desktop & Real SwiftUI Views (3–18.5 s)

private struct DesktopScenesView: View {
    let t: Double
    let lang: AppLanguage
    let pendingEnv: AppEnvironment
    let activeEnv: AppEnvironment

    private var isArabic: Bool { lang == .ar }

    // Horizontal anchor of the Dhikr menu bar item & floating panels below it.
    private let menuBarHeight: CGFloat = 52
    private let anchorX: CGFloat = 1280
    private let panelScale: CGFloat = 1.50
    private let popoverScale: CGFloat = 1.32

    // Progress interpolation in Scene 4 (12.80 s -> 14.20 s)
    private var menuBarProgress: Double {
        let u = PromoAnim.progress(t, start: 12.80, end: 14.20)
        return 0.33 + 0.10 * u
    }

    private var menuBarText: String {
        let u = PromoAnim.progress(t, start: 12.80, end: 14.20)
        let count = Int((33.0 + 10.0 * u).rounded())
        return "\(count)/100"
    }

    // Scene 2 subtle highlight around the menu bar icon (3.4 -> 7.0 s)
    private var menuBarSpotlightOpacity: Double {
        let base = PromoAnim.window(t, fadeInStart: 3.4, fadeInEnd: 3.9, fadeOutStart: 6.5, fadeOutEnd: 7.0)
        let pulse = 0.78 + 0.22 * sin(max(0, t - 3.4) * 3.0)
        return base * pulse
    }

    // Scene 3 & 4 ReminderPanelView timing (7.0 -> 13.55 s)
    private var panelOpacity: Double {
        let enter = PromoAnim.progress(t, start: 7.0, end: 7.5)
        let exit = 1.0 - PromoAnim.progress(t, start: 12.80, end: 13.50)
        return min(enter, exit)
    }

    private var panelSlideY: CGFloat {
        if t < 7.5 {
            let u = PromoAnim.progress(t, start: 7.0, end: 7.5)
            return -28 * CGFloat(1.0 - u)
        } else if t > 12.80 {
            let u = PromoAnim.progress(t, start: 12.80, end: 13.50)
            return -34 * CGFloat(u)
        }
        return 0
    }

    // Gentle pulse halo around ReminderPanelView during Scene 3 (7.5 -> 12.0 s)
    private var panelHaloStrength: Double {
        let w = PromoAnim.window(t, fadeInStart: 7.5, fadeInEnd: 7.9, fadeOutStart: 11.7, fadeOutEnd: 12.1)
        let wave = (1.0 - cos(2.0 * .pi * max(0, t - 7.5) / 2.2)) / 2.0
        return w * (0.25 + 0.75 * wave)
    }

    // Soft circular "press" highlight on the Done button (12.05 -> 12.85 s)
    private var pressHighlightProgress: Double {
        PromoAnim.clamp01((t - 12.05) / 0.80)
    }

    private var pressHighlightVisible: Bool {
        t >= 12.05 && t <= 12.85
    }

    private var panelPressDip: CGFloat {
        guard t >= 12.20 && t <= 12.65 else { return 0 }
        let p = (t - 12.20) / 0.45
        return CGFloat(sin(p * .pi))
    }

    // Scene 5 PopoverRootView timing (15.0 -> 18.7 s)
    private var popoverOpacity: Double {
        PromoAnim.progress(t, start: 15.0, end: 15.45)
    }

    private var popoverSlideY: CGFloat {
        let u = PromoAnim.progress(t, start: 15.0, end: 15.45)
        return -24 * CGFloat(1.0 - u)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Soft calm stylized Mac wallpaper
            DesktopWallpaperView()

            // Floating real ReminderPanelView (Scenes 3 & 4)
            if panelOpacity > 0.001 {
                let unscaledWidth: CGFloat = 320
                let scaledWidth = unscaledWidth * panelScale
                let panelPressScale = 1.0 - 0.012 * panelPressDip

                ReminderPanelView()
                    .environmentObject(pendingEnv)
                    .environment(\.colorScheme, .light)
                    .environment(\.locale, pendingEnv.settings.locale)
                    .environment(\.layoutDirection, pendingEnv.settings.layoutDirection)
                    .overlay {
                        if panelHaloStrength > 0.001 {
                            RoundedRectangle(cornerRadius: DS.Radius.md + 3, style: .continuous)
                                .stroke(DS.lightAccent.opacity(0.42 * panelHaloStrength), lineWidth: 3)
                                .padding(-3)
                                .shadow(color: DS.lightAccent.opacity(0.32 * panelHaloStrength), radius: 18)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if pressHighlightVisible {
                            DonePressHighlightView(progress: pressHighlightProgress)
                                // Computed from ReminderPanelView bottom layout constants:
                                // 16 (outer pad) + 37 (snooze/skip row) + 8 (spacing) + 18.5 (half Done button height) = 79.5 pt.
                                .offset(y: -79.5 + 32)
                        }
                    }
                    .shadow(color: Color.black.opacity(0.16), radius: 28, x: 0, y: 14)
                    .shadow(color: DS.forest.opacity(0.08), radius: 8, x: 0, y: 2)
                    .scaleEffect(panelScale * panelPressScale, anchor: .top)
                    .frame(width: scaledWidth, alignment: .top)
                    .offset(x: anchorX - scaledWidth / 2, y: menuBarHeight + 14 + panelSlideY)
                    .opacity(panelOpacity)
            }

            // Floating real PopoverRootView (Scene 5)
            if popoverOpacity > 0.001 {
                let unscaledWidth: CGFloat = 360
                let unscaledHeight: CGFloat = 556
                let scaledWidth = unscaledWidth * popoverScale
                let scaledHeight = unscaledHeight * popoverScale
                let shape = RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)

                PopoverRootView()
                    .environmentObject(activeEnv)
                    .environment(\.colorScheme, .light)
                    .environment(\.locale, activeEnv.settings.locale)
                    .environment(\.layoutDirection, activeEnv.settings.layoutDirection)
                    .frame(width: unscaledWidth, height: unscaledHeight, alignment: .top)
                    .clipShape(shape)
                    .overlay(
                        shape.strokeBorder(DS.cardBorder.opacity(0.9), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.18), radius: 32, x: 0, y: 16)
                    .shadow(color: DS.forest.opacity(0.08), radius: 8, x: 0, y: 2)
                    .scaleEffect(popoverScale, anchor: .top)
                    .frame(width: scaledWidth, height: scaledHeight, alignment: .top)
                    .offset(x: anchorX - scaledWidth / 2, y: menuBarHeight + 12 + popoverSlideY)
                    .opacity(popoverOpacity)
            }

            // Translucent macOS-style menu bar strip at top (drawn above sliding cards)
            MenuBarStripView(
                height: menuBarHeight,
                anchorX: anchorX,
                progress: menuBarProgress,
                progressText: menuBarText,
                spotlightOpacity: menuBarSpotlightOpacity,
                isArabic: isArabic
            )

            // Bottom captions with 0.4 s crossfade between Scenes 2, 3, 4, 5
            VStack {
                Spacer()
                DesktopCaptionStack(t: t, isArabic: isArabic)
                    .environment(\.layoutDirection, isArabic ? .rightToLeft : .leftToRight)
                    .padding(.bottom, 44)
            }
            .frame(width: 1920, height: 1080)
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(width: 1920, height: 1080)
    }
}

private struct DesktopWallpaperView: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.875, green: 0.905, blue: 0.885),
                    Color(red: 0.815, green: 0.865, blue: 0.835),
                    Color(red: 0.895, green: 0.900, blue: 0.865)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Soft organic sage and warm-ivory atmospheric washes (multi-stop smooth falloff)
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: Color(red: 0.48, green: 0.64, blue: 0.56).opacity(0.26), location: 0.0),
                            .init(color: Color(red: 0.48, green: 0.64, blue: 0.56).opacity(0.10), location: 0.55),
                            .init(color: Color.clear, location: 1.0)
                        ],
                        center: .center,
                        startRadius: 20,
                        endRadius: 720
                    )
                )
                .frame(width: 1440, height: 1440)
                .offset(x: 340, y: -120)

            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: DS.gold.opacity(0.22), location: 0.0),
                            .init(color: DS.gold.opacity(0.08), location: 0.55),
                            .init(color: Color.clear, location: 1.0)
                        ],
                        center: .center,
                        startRadius: 20,
                        endRadius: 680
                    )
                )
                .frame(width: 1360, height: 1360)
                .offset(x: -440, y: 240)
        }
        .frame(width: 1920, height: 1080)
    }
}

private struct MenuBarStripView: View {
    let height: CGFloat
    let anchorX: CGFloat
    let progress: Double
    let progressText: String
    let spotlightOpacity: Double
    let isArabic: Bool

    var body: some View {
        let iconImage = MenuBarIcon.image(progress: progress)

        ZStack(alignment: .leading) {
            Rectangle()
                .fill(Color.white.opacity(0.76))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Color.black.opacity(0.08))
                        .frame(height: 1)
                }
                .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 2)

            // Right-aligned macOS system cluster (clock + battery + wifi; no Apple logo or brand marks)
            HStack(spacing: 24) {
                Spacer()
                Image(systemName: "wifi")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.82))
                Image(systemName: "battery.100percent")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(Color.black.opacity(0.82))
                Text(isArabic ? "10:15 ص" : "10:15 AM")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.85))
            }
            .padding(.trailing, 38)

            // App's real MenuBarIcon + live progress text centered at anchorX
            HStack(spacing: 7) {
                Image(nsImage: iconImage)
                    .renderingMode(.template)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 27, height: 27)
                    .foregroundStyle(Color.black.opacity(0.90))

                Text(progressText)
                    .font(.system(size: 18, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.black.opacity(0.90))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background {
                if spotlightOpacity > 0.001 {
                    Capsule()
                        .fill(DS.lightAccent.opacity(0.16 * spotlightOpacity))
                        .overlay(
                            Capsule()
                                .stroke(DS.forest.opacity(0.55 * spotlightOpacity), lineWidth: 2)
                        )
                }
            }
            .frame(width: 160, alignment: .center)
            .offset(x: anchorX - 80)
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(width: 1920, height: height)
    }
}

private struct DonePressHighlightView: View {
    let progress: Double

    var body: some View {
        let tapBell = sin(PromoAnim.clamp01(progress) * .pi)
        let ringScale = 0.65 + 0.65 * PromoAnim.easeOut(progress)
        let ringOpacity = (1.0 - PromoAnim.progress(progress, start: 0.45, end: 1.0)) * min(1.0, progress * 5.0)

        ZStack {
            Circle()
                .fill(DS.gold.opacity(0.28 * tapBell))
                .frame(width: 48, height: 48)

            Circle()
                .stroke(DS.ivory.opacity(0.92 * ringOpacity), lineWidth: 3)
                .frame(width: 44, height: 44)
                .scaleEffect(ringScale)

            Circle()
                .stroke(DS.gold.opacity(0.85 * ringOpacity), lineWidth: 2)
                .frame(width: 56, height: 56)
                .scaleEffect(0.80 + 0.55 * PromoAnim.easeOut(progress))
        }
        .frame(width: 64, height: 64)
    }
}

private struct DesktopCaptionStack: View {
    let t: Double
    let isArabic: Bool

    var body: some View {
        let c2 = PromoAnim.window(t, fadeInStart: 3.1, fadeInEnd: 3.5, fadeOutStart: 6.8, fadeOutEnd: 7.2)
        let c3 = PromoAnim.window(t, fadeInStart: 6.8, fadeInEnd: 7.2, fadeOutStart: 11.8, fadeOutEnd: 12.2)
        let c4 = PromoAnim.window(t, fadeInStart: 11.8, fadeInEnd: 12.2, fadeOutStart: 14.8, fadeOutEnd: 15.2)
        let c5 = PromoAnim.window(t, fadeInStart: 14.8, fadeInEnd: 15.2, fadeOutStart: 18.3, fadeOutEnd: 18.7)

        ZStack {
            if c2 > 0.001 {
                CaptionPill(
                    text: isArabic
                        ? "اختر أذكارك وعددها، وحدد وقتك"
                        : "Pick your adhkar, set your time"
                )
                .opacity(c2)
            }
            if c3 > 0.001 {
                CaptionPill(
                    text: isArabic
                        ? "تذكير لطيف… يبقى حتى تضغط «تمّ»"
                        : "A gentle reminder that stays until you press Done"
                )
                .opacity(c3)
            }
            if c4 > 0.001 {
                CaptionPill(
                    text: isArabic
                        ? "اضغط «تمّ» ويتقدّم عدّادك"
                        : "Tap Done, watch your progress grow"
                )
                .opacity(c4)
            }
            if c5 > 0.001 {
                CaptionPill(
                    text: isArabic
                        ? "يتوقف تلقائيًا عند النوم والقفل وساعات الهدوء"
                        : "Pauses on its own when you sleep, lock, or rest"
                )
                .opacity(c5)
            }
        }
    }
}

private struct CaptionPill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 40, weight: .semibold))
            .foregroundStyle(DS.ivory)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 44)
            .padding(.vertical, 20)
            .background(
                Capsule()
                    .fill(DS.forest.opacity(0.92))
                    .overlay(
                        Capsule()
                            .stroke(DS.sage.opacity(0.28), lineWidth: 1.5)
                    )
                    .shadow(color: DS.forest.opacity(0.22), radius: 22, x: 0, y: 10)
            )
            .frame(maxWidth: 1640)
    }
}

// MARK: - Scene 6: End Card (18.5–22 s)

private struct EndCardSceneView: View {
    let t: Double
    let lang: AppLanguage
    let appIcon: NSImage

    private var isArabic: Bool { lang == .ar }

    var body: some View {
        let iconIn = PromoAnim.easeOut((t - 18.45) / 0.65)
        let titleIn = PromoAnim.easeOut((t - 18.65) / 0.65)
        let metaIn = PromoAnim.easeOut((t - 18.85) / 0.65)
        let urlIn = PromoAnim.easeOut((t - 19.05) / 0.65)

        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.965, green: 0.957, blue: 0.925),
                    DS.ivory,
                    Color(red: 0.920, green: 0.942, blue: 0.928)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(
                    RadialGradient(
                        colors: [DS.sage.opacity(0.26), DS.gold.opacity(0.12), Color.clear],
                        center: .center,
                        startRadius: 20,
                        endRadius: 440
                    )
                )
                .frame(width: 880, height: 880)
                .offset(y: -40)

            VStack(spacing: 28) {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 184, height: 184)
                    .shadow(color: DS.forest.opacity(0.22), radius: 32, x: 0, y: 16)
                    .scaleEffect(0.88 + 0.12 * iconIn)
                    .opacity(iconIn)

                VStack(spacing: 18) {
                    HStack(spacing: 16) {
                        Text("ذِكْر")
                        Text("—")
                        Text("Dhikr for Mac")
                    }
                    .font(.system(size: 56, weight: .bold))
                    .foregroundStyle(DS.forest)
                    .environment(\.layoutDirection, .leftToRight)
                    .offset(y: 16 * (1 - titleIn))
                    .opacity(titleIn)

                    Text(
                        isArabic
                            ? "مجاني • مفتوح المصدر • بدون إنترنت • بدون تتبّع"
                            : "Free • Open source • Offline • No tracking"
                    )
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(DS.forest.opacity(0.82))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 100)
                    .offset(y: 14 * (1 - metaIn))
                    .opacity(metaIn)
                }

                Text("github.com/AmrZakiii/dhikr-mac")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(DS.forest)
                    .environment(\.layoutDirection, .leftToRight)
                    .padding(.horizontal, 34)
                    .padding(.vertical, 14)
                    .background(
                        Capsule()
                            .fill(DS.lightAccent.opacity(0.14))
                            .overlay(
                                Capsule()
                                    .stroke(DS.lightAccent.opacity(0.32), lineWidth: 1.5)
                            )
                    )
                    .offset(y: 12 * (1 - urlIn))
                    .opacity(urlIn)
            }
        }
        .frame(width: 1920, height: 1080)
    }
}
#endif
