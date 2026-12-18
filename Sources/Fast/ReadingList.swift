import Foundation

/// Pages kept to read later, as Safari's Reading List: shown on the start
/// page (StartPage.swift) and added from Bookmarks › Add to Reading List,
/// the command field or a tab's menu. The same list chrome.readingList
/// keeps for extensions (ExtensionReadingList): a folder of the bookmarks,
/// "Reading List", with whether each was read kept beside it by address.
@MainActor
enum ReadingList {
    static let folderName = "Reading List"
    /// Shared with ExtensionReadingList, so an extension and the person
    /// see one list.
    static let stateKey = "extensions.readingList"

    struct Item: Identifiable, Equatable {
        let id: Bookmark.ID
        let url: URL
        let title: String
        let added: Date
        let read: Bool

        var host: String { ReadingList.site(url) }
    }

    /// The site a page is on, as the list says it: youtube.com.
    nonisolated static func site(_ url: URL) -> String {
        let host = url.host() ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private static var folder: Bookmark? {
        Bookmarks.shared.roots.first { $0.isFolder && $0.title == folderName }
    }

    private static var state: [String: [String: Any]] {
        get { Store.settings.dictionary(forKey: stateKey) as? [String: [String: Any]] ?? [:] }
        set { Store.settings.set(newValue, forKey: stateKey) }
    }

    /// Newest first, as Safari lists them.
    static var items: [Item] {
        let kept = state
        return (folder?.children ?? []).compactMap { node -> Item? in
            guard let string = node.url, let url = URL(string: string) else { return nil }
            let mine = kept[string] ?? [:]
            let added = (mine["creationTime"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) } ?? node.added ?? .distantPast
            return Item(id: node.id, url: url, title: node.title.isEmpty ? site(url) : node.title,
                        added: added, read: mine["hasBeenRead"] as? Bool ?? false)
        }
        .sorted { $0.added > $1.added }
    }

    static func contains(_ url: URL) -> Bool {
        folder?.children?.contains { $0.url == url.absoluteString } ?? false
    }

    /// Only a web page can be read later.
    static func keepable(_ url: URL?) -> Bool {
        url.map(Bookmark.keepable) ?? false
    }

    /// Kept, unread, at the top of the list. False when it was there already
    /// or is not a web page.
    @discardableResult
    static func add(_ url: URL, title: String) -> Bool {
        guard keepable(url), !contains(url) else { return false }
        let home = folder ?? Bookmarks.shared.insert(Bookmark(title: folderName, url: nil, children: []), into: nil)
        _ = Bookmarks.shared.insert(Bookmark.site(title, url), into: home.id)
        let now = Date().timeIntervalSince1970 * 1000
        var kept = state
        kept[url.absoluteString] = ["hasBeenRead": false, "creationTime": now, "lastUpdateTime": now]
        state = kept
        return true
    }

    static func remove(_ url: URL) {
        guard let node = folder?.children?.first(where: { $0.url == url.absoluteString }) else { return }
        Bookmarks.shared.remove(node.id)
        var kept = state
        kept[url.absoluteString] = nil
        state = kept
    }

    static func setRead(_ url: URL, _ read: Bool) {
        guard contains(url) else { return }
        var kept = state
        var mine = kept[url.absoluteString] ?? ["creationTime": Date().timeIntervalSince1970 * 1000]
        mine["hasBeenRead"] = read
        mine["lastUpdateTime"] = Date().timeIntervalSince1970 * 1000
        kept[url.absoluteString] = mine
        state = kept
        // Read or not is kept beside the folder: the bookmarks tell their
        // watchers (the start page) that something changed.
        Bookmarks.shared.objectWillChange.send()
    }
}

extension Browser {
    /// Bookmarks › Add to Reading List: the page in front, kept to read
    /// later, as Safari's ⇧⌘D.
    func addToReadingList(_ tab: Tab? = nil) {
        guard let tab = tab ?? active, let url = tab.address else { return }
        guard ReadingList.keepable(url) else {
            announce("Nothing to keep here", mark: "eyeglasses")
            return
        }
        guard ReadingList.add(url, title: tab.name ?? tab.title) else {
            announce("Already in Reading List", mark: "eyeglasses")
            return
        }
        NoticeFeedback.success.play()
        announce("Added to Reading List", mark: "eyeglasses")
    }

    /// A page of the Reading List, from the start page: where Return in
    /// ⌘T's field would put it, and read from then on.
    func openFromReadingList(_ item: ReadingList.Item) {
        ReadingList.setRead(item.url, true)
        if fieldShowing { send(item.url, .here) } else { open(item.url, foreground: true) }
    }
}
