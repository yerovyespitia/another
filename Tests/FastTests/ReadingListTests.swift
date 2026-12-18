import AppKit
import Foundation
import Testing
@testable import Fast

/// The Reading List (ReadingList.swift) and the start page it shows on
/// (StartPage.swift): Add to Reading List from the command field, and ⌘T's
/// field alone at the top until something is typed.
@MainActor
@Suite(.serialized)
struct ReadingListTests {
    init() throws {
        try #require(Store.testing && Store.world != nil && Store.settings !== UserDefaults.standard)
        _ = NSApplication.shared
    }

    private func withBrowser(_ body: (Browser, Tab) throws -> Void) rethrows {
        let keys = ["mail", "search.suggest", "shortcuts", FieldRequest.key, ReadingList.stateKey]
        let saved = keys.map { Store.settings.object(forKey: $0) }
        let roots = Bookmarks.shared.roots.map(\.id)
        let id = UUID(), browser = Browser(windowID: id)
        defer {
            for bookmark in Bookmarks.shared.roots where !roots.contains(bookmark.id) { Bookmarks.shared.remove(bookmark.id) }
            for (key, value) in zip(keys, saved) {
                if let value { Store.settings.set(value, forKey: key) } else { Store.settings.removeObject(forKey: key) }
            }
            Keymap.shared.adoptStored()
            browser.dozing?.invalidate()
            browser.stuck.timer?.invalidate()
            browser.pressure?.cancel()
            browser.dropSpare()
            browser.letGo()
            Store.settings.removeObject(forKey: "window.\(id.uuidString).space")
            for prefix in ["session", "spaces"] {
                try? FileManager.default.removeItem(at: Store.file("\(prefix)-window-\(id.uuidString).json"))
            }
        }
        Store.settings.set(false, forKey: "mail")
        Store.settings.set(false, forKey: "search.suggest")
        Store.settings.set(false, forKey: FieldRequest.key)
        Store.settings.set([String: String](), forKey: "shortcuts")
        Keymap.shared.adoptStored()
        browser.lookForMailSignInLink = {}
        browser.dropSpare()
        browser.history = History([])
        let tab = Tab()
        tab.restore(url: URL(string: "https://reading-list.test/article")!, title: "An Article")
        browser.prepare(tab)
        browser.lay([tab])
        browser.activeID = tab.id
        try body(browser, tab)
    }

    @Test func aPageIsAddedOnceReadAndRemoved() throws {
        try withBrowser { browser, tab in
            let url = try #require(tab.address)
            #expect(!ReadingList.contains(url))
            browser.addToReadingList()
            #expect(ReadingList.contains(url))
            let item = try #require(ReadingList.items.first { $0.url == url })
            #expect(item.title == "An Article" && item.host == "reading-list.test" && !item.read)
            // A second time, nothing more.
            #expect(!ReadingList.add(url, title: "Again"))
            #expect(ReadingList.items.filter { $0.url == url }.count == 1)
            ReadingList.setRead(url, true)
            #expect(ReadingList.items.first { $0.url == url }?.read == true)
            ReadingList.remove(url)
            #expect(!ReadingList.contains(url))
            #expect(!ReadingList.add(URL(string: "about:blank")!, title: "Blank"))
        }
    }

    @Test func addToReadingListIsAnExactCommandAboveHistory() throws {
        try withBrowser { browser, tab in
            browser.history = History([Visit(url: "https://example.invalid/reading", key: "example.invalid/reading",
                                             title: "Add to Reading List tips", count: 5, last: Date())])
            browser.edit()
            browser.replaceTyped("Add to Reading List")
            #expect(browser.offers.first?.kind == .command(.addToReadingList))
            #expect(browser.offers.contains { $0.kind == .visited })
            // Already kept: no longer offered.
            ReadingList.add(try #require(tab.address), title: tab.title)
            browser.guessAgain()
            #expect(!browser.offers.contains { $0.kind == .command(.addToReadingList) })
        }
    }

    @Test func newTabsFieldStandsAloneOnTheStartPageUntilTyped() throws {
        try withBrowser { browser, _ in
            #expect(!browser.startPageShown)
            browser.openFresh()
            #expect(browser.startPageShown && browser.startPageQuiet)
            browser.replaceTyped("exa")
            #expect(browser.startPageShown && !browser.startPageQuiet)
            browser.dismiss()
            #expect(!browser.startPageShown)
            // ⌘L over a page is the page's field, no start page.
            browser.edit()
            #expect(!browser.startPageShown)
        }
    }
}
