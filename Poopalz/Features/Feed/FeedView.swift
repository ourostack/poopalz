import OuroHX
import PoopalzCore
import SwiftUI

/// Drops from your pals and you, newest first, with the reaction wheel.
struct FeedView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @State private var reacting: String?

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if model.offline {
                        OuroBanner("You're offline", description: "Showing what we had. Pull to try again.", tone: .secondary, icon: .system("wifi.slash")) { EmptyView() }
                    }
                    if model.feed.isEmpty {
                        if model.feedLoaded {
                            PalEmptyState(pose: .sleepy, title: "All quiet in here",
                                          message: "When you or your pals drop one, it lands here. Go spin the wheel!") {
                                OuroButton("Spin the wheel", systemImage: "circle.circle", shape: .pill) { model.tab = .wheel }
                            }
                            .padding(.top, 40)
                        } else {
                            OuroSkeleton(.row, count: 4).padding(.top, 12)
                        }
                    } else {
                        ForEach(model.feed) { item in
                            FeedCard(item: item, me: model.account?.id, open: reacting == item.id, focused: model.focusedDrop == item.id) {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { reacting = reacting == item.id ? nil : item.id }
                            } onReact: { emoji in
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { reacting = nil }
                                Task {
                                    do { try await model.react(to: item, with: emoji) } catch {
                                        toast("Couldn't send that reaction", description: error.localizedDescription, tone: .warning)
                                    }
                                }
                            }
                            .id(item.id)
                            .zIndex(reacting == item.id ? 1 : 0)
                            .onAppear { if item.id == model.feed.last?.id { Task { await model.loadMoreFeed() } } }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
            .background(Palette.cream)
            .navigationTitle("Feed")
            .toolbarBackground(Palette.cream, for: .navigationBar)
            .refreshable { await model.refreshFeed() }
            .task { await model.refreshFeed() }
            .onChange(of: model.feed.map(\.id)) { focus(proxy) }
            .onChange(of: model.focusedDrop) { focus(proxy) }
            }
        }
    }
}

extension FeedView {
    /// Scrolls to the drop a notification pointed at, glows it, then lets it go.
    private func focus(_ proxy: ScrollViewProxy) {
        guard let id = model.focusedDrop, model.feed.contains(where: { $0.id == id }) else { return }
        withAnimation(.smooth) { proxy.scrollTo(id, anchor: .center) }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation(.smooth) { if model.focusedDrop == id { model.focusedDrop = nil } }
        }
    }
}

struct FeedCard: View {
    let item: FeedItem
    let me: String?
    let open: Bool
    var focused = false
    let onToggle: () -> Void
    let onReact: (ReactionEmoji) -> Void

    private var headline: String {
        item.mine ? "You dropped a \(item.type.name.lowercased()) one" : "\(item.from.name) dropped a \(item.type.name.lowercased()) one"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Text(item.type.emoji)
                    .font(.system(size: 40))
                    .frame(width: 60, height: 60)
                    .background(Palette.caramel.opacity(0.2), in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline).font(.body.weight(.semibold)).foregroundStyle(Palette.cocoa)
                    HStack(spacing: 6) {
                        Text(item.type.hashtag).foregroundStyle(Palette.accent)
                        Text("·").foregroundStyle(Palette.muted)
                        Text(item.at, format: .relative(presentation: .named)).foregroundStyle(Palette.muted)
                    }
                    .font(.footnote.weight(.semibold))
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                ForEach(item.tally(me: me), id: \.emoji) { entry in
                    HStack(spacing: 4) {
                        Text(entry.emoji)
                        Text("\(entry.count)").font(.footnote.weight(.bold)).monospacedDigit()
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(entry.mine ? Palette.caramel.opacity(0.35) : Palette.cream, in: .capsule)
                    .overlay(Capsule().strokeBorder(entry.mine ? Palette.accent : Palette.line))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(entry.emoji) \(entry.count)\(entry.mine ? ", including you" : "")")
                }
                Spacer(minLength: 0)
                ReactionWheelButton(open: open, onToggle: onToggle)
            }
        }
        .padding(16)
        .background(Palette.card, in: .rect(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(focused ? Palette.accent : Palette.line, lineWidth: focused ? 2.5 : 1))
        .overlay {
            if open {
                ReactionRing(mine: item.reactions.first { $0.from.id == me }?.emoji, onReact: onReact)
                    .transition(.opacity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(headline), \(item.type.emoji)")
    }
}
