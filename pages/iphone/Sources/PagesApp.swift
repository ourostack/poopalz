import OuroA2UI
import OuroApp
import OuroHX
import PoopalzPages
import SwiftUI

@main struct PagesApp: App {
    private static let host = makeHost()

    init() {
        Exporting.forget()
        Pooping.opens { Self.host.open($0) }
    }

    private static func makeHost() -> OuroAppHost {
        let store = OuroAppStore(folder: .applicationSupportDirectory.appending(path: "Pages"), keychainService: "com.poopalz.pages")
        let brain = SwiftBrain()
        var jobs = Pooping.jobs
        Exporting.add(to: &jobs)
        Pings.add(to: &jobs)
        return OuroAppHost(store: store, jobs: jobs, rules: WheelPart.rules, report: { print("PAGES problem \($0)") }) { await brain.reply(to: $0) }
    }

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
        ScrollView {
            OuroAppParts(screen, components: [
                "App.IdeaBoard": OuroScreenComponent { IdeaBoardPart(part: $0) },
                "App.ReviewCards": OuroScreenComponent { ReviewCardsPart(part: $0) },
                "App.Throwing": OuroScreenComponent { ThrowingPart(part: $0) },
                "App.Wheel": OuroScreenComponent { WheelPart(part: $0) },
            ]).padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(colors.background.ignoresSafeArea())
    }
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
