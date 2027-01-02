import OuroA2UI
import OuroApp
import OuroHX
import PoopalzPages
import Security
import SwiftUI

@main struct PagesApp: App {
    private static let host = makeHost()

    init() {
        for job in ownJobs.values { job.started { Self.host.open($0) } }
    }

    private static func makeHost() -> OuroAppHost {
        let folder = URL.applicationSupportDirectory.appending(path: "Pages"), keychain = "com.poopalz.pages"
        #if DEBUG
        forget(folder, keychain)
        #endif
        let store = OuroAppStore(folder: folder, keychainService: keychain)
        let brain = SwiftBrain()
        var jobs = OuroAppJobs()
        for (kind, job) in ownJobs { jobs.kind(kind, limit: job.limit) { try await job.answer($0) } }
        return OuroAppHost(store: store, jobs: jobs, rules: WheelPart.rules, report: { print("PAGES problem \($0)") }) { await brain.reply(to: $0) }
    }

    #if DEBUG
    /// Starts as if just installed when a test opens it for the first time (Tests/Fresh.swift). A real install takes half a minute.
    private static func forget(_ folder: URL, _ keychain: String) {
        let settings = UserDefaults.standard
        guard let test = ProcessInfo.processInfo.environment["FRESH"], settings.string(forKey: "Fresh") != test else { return }
        if let app = Bundle.main.bundleIdentifier { settings.removePersistentDomain(forName: app) }
        try? FileManager.default.removeItem(at: folder)
        SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: keychain] as CFDictionary)
        settings.set(test, forKey: "Fresh")
    }
    #endif

    var body: some Scene {
        WindowGroup {
            OuroApp(Self.host) { screen in
                Page(screen: screen)
            } fallback: { page in
                Text("The page can't show: \(page.reason.rawValue)")
            }
            .ouroTheme(.app)
        }
    }
}

private struct Page: View {
    let screen: OuroAppScreen
    @Environment(\.ouroColors) private var colors

    var body: some View {
        Group {
            // It fills the window, and has a bar, margins and scrolling of its own.
            if screen.tree.component == "Screen.Page" {
                parts
            } else {
                ScrollView { parts.padding(16) }
                    .background(colors.background.ignoresSafeArea())
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var parts: some View { OuroAppParts(screen, components: ownParts) }
}

/// The rules and pages in Packages/PoopalzPages.
private actor SwiftBrain {
    private var brain = Brain()

    func reply(to message: OuroAppMessage) -> OuroAppReply {
        // Empty JSON isn't a reply, so the host reports it and shows its fallback.
        guard let packed = try? message.packed(), let reply = try? brain.reply(to: Packet(json: packed.json, bytes: packed.bytes)) else { return OuroAppReply(OuroAppPacket(json: Data())) }
        return OuroAppReply(OuroAppPacket(json: reply.json, bytes: reply.bytes))
    }
}
