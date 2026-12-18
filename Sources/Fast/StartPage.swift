import AppKit
import SwiftUI
import YabDesign

// The start page, as Safari's: what a new tab shows under ⌘T's field
// before a letter is typed. Favorites, the pins (pinned pages are the
// bookmarks: a saved link until opened, Tab.shelved), and the Reading List
// (ReadingList.swift). The field stands at its top (Omnibox's start
// layout); its suggestions drop from it once something is typed.

extension Browser {
    /// ⌘T's field, or a window or tab with nothing in front: the start
    /// page fills the page's card under the field. Not in a private
    /// window, a small window's field, Split View's or ⌘L's over a page.
    var startPageShown: Bool {
        fieldShowing && fieldGuest == nil && !splitShown && windowPurpose == .normal && active?.shy != true
            && (asked == .tab || active == nil || active?.isBlank == true)
    }

    /// The field with nothing typed in it on the start page: the field
    /// alone, no list under it, as Safari's.
    var startPageQuiet: Bool {
        startPageShown && query.typed.isEmpty && query.place == nil && !query.answering
            && emojiWords == nil && mailEmpty == nil
    }

    /// A favorite on the start page: its pin, opened if it was only saved.
    func openFavorite(_ tab: Tab) {
        if editing { dismiss() }
        select(tab)
    }
}

struct StartPage: View {
    let browser: Browser
    let corner: CGFloat
    @ObservedObject private var bookmarks = Bookmarks.shared

    /// Safari's measures: 72-point tiles on a 93-point pitch, 360 by 112
    /// reading list cards, the column at most 1096 across.
    static let tile: CGFloat = 72
    static let tileGap: CGFloat = 21
    static let card = CGSize(width: 360, height: 112)
    static let cardGap: CGFloat = 8
    static let column: CGFloat = 1096
    /// Room kept at the top for the field standing there.
    static let fieldTop: CGFloat = 20
    static let fieldClear: CGFloat = 120

    var body: some View {
        let favorites = browser.tabs.filter { $0.pin != nil }
        let reading = bookmarks.revision >= 0 ? ReadingList.items : []
        GeometryReader { space in
            let width = max(0, min(Self.column, space.size.width - 64))
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    if !favorites.isEmpty {
                        section("Favorites") {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.tile, maximum: Self.tile), spacing: Self.tileGap, alignment: .top)],
                                      alignment: .leading, spacing: 16) {
                                ForEach(favorites) { tab in
                                    StartFavorite(browser: browser, tab: tab)
                                }
                            }
                        }
                    }
                    section("Reading List") {
                        if reading.isEmpty {
                            Text("Pages you add with Bookmarks › Add to Reading List appear here.")
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.muted)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.card.width, maximum: Self.card.width), spacing: Self.cardGap, alignment: .top)],
                                      alignment: .leading, spacing: Self.cardGap) {
                                ForEach(reading) { item in
                                    StartReadingCard(browser: browser, item: item)
                                }
                            }
                        }
                    }
                }
                .frame(width: width, alignment: .leading)
                .padding(.top, max(Self.fieldClear, (space.size.height * 0.3).rounded()))
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.never)
        }
        .background(Palette.ground)
        // A click beside the tiles leaves the start page up, as Safari's.
        .background(ClickZone(away: browser.fieldAway))
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .onAppear { for item in ReadingList.items { Bookmark.site(item.title, item.url).fetchIcon() } }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Palette.ink)
            content()
        }
    }
}

/// A pin as a Favorite: its icon large on a square, its name under it, and
/// the dot of an open page (PinOpen) when it is open.
private struct StartFavorite: View {
    let browser: Browser
    @ObservedObject var tab: Tab
    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button { browser.openFavorite(tab) } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: Radius.floating, style: .continuous)
                        .fill(Palette.ink.opacity(hovering ? 0.12 : 0.07))
                    if let icon = tab.displayIcon {
                        Image(nsImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                    } else {
                        Text(tab.pin ?? tab.monogram)
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(Palette.ink)
                    }
                }
                .frame(width: StartPage.tile, height: StartPage.tile)
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: StartPage.tile + 16)
                PinOpen(tint: tab.shelved ? .clear : Palette.muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .keyTip(tab.home?.absoluteString ?? tab.address?.absoluteString ?? label)
        .contextMenu {
            Button("Open") { browser.openFavorite(tab) }
            Button("Unpin") { browser.unpin(tab) }
        }
        .accessibilityLabel(label)
    }

    /// Its own name, a short title, or its site's: "YouTube", "Twitter".
    private var label: String {
        if let name = tab.name, !name.isEmpty { return name }
        let title = (tab.homeTitle ?? tab.title).trimmingCharacters(in: .whitespaces)
        if !title.isEmpty, title.count <= 16 { return title }
        guard let host = (tab.home ?? tab.address).map(ReadingList.site) else { return title }
        let name = host.split(separator: ".").dropLast().last.map(String.init) ?? host
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}

/// A page of the Reading List as Safari's card: its picture, its title,
/// its site; faint once read.
private struct StartReadingCard: View {
    let browser: Browser
    let item: ReadingList.Item
    @State private var hovering = false

    var body: some View {
        Button { browser.openFromReadingList(item) } label: {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: Radius.surface, style: .continuous)
                        .fill(Palette.ink.opacity(0.07))
                    if let icon = Favicons.shared.cached(page: item.url) {
                        Image(nsImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 36, height: 36)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                    } else {
                        Text(String(item.host.prefix(1)).uppercased())
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .frame(width: 82, height: 82)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text(item.host)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(16)
            .frame(width: StartPage.card.width, height: StartPage.card.height)
            .background {
                RoundedRectangle(cornerRadius: Radius.floating, style: .continuous)
                    .fill(Palette.ink.opacity(hovering ? 0.09 : 0.05))
            }
            .opacity(item.read ? 0.6 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .keyTip(item.url.absoluteString)
        .contextMenu {
            Button("Open in New Tab") { browser.openFromReadingList(item) }
            Button(item.read ? "Mark as Unread" : "Mark as Read") { ReadingList.setRead(item.url, !item.read) }
            Divider()
            Button("Remove from Reading List") { ReadingList.remove(item.url) }
        }
        .accessibilityLabel("\(item.title), \(item.host)")
    }
}
