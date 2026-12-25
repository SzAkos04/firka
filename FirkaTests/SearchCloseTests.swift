import SwiftUI
import Testing
@testable import Firka

extension Global {
    /// Üzenetek in the app's own tabs, in a window, animated: the UI tests' demo isn't, and XCTest looks only once an
    /// animation is over. (In a plain TabView, or closed by isActive = false, iOS doesn't cut the list.)
    @MainActor @Suite("Closing a search", .serialized)
    final class SearchClose {
        private let saved = SavedAppState()

        @Test("the list isn't cut at the leaving keyboard: animated back, it sank half of it over the search field, then snapped up")
        func listIsNotCut() async throws {
            let store = AppStore()
            store.data = .demo
            store.data.updated = Date()
            store.loggedIn = true
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: MainTabs().environment(store))
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            NotificationTaps.shared.link = URL(string: "firka://more/messages")
            var found: UISearchController?
            for _ in 0..<50 where found == nil {
                try await Task.sleep(for: .seconds(0.1))
                found = Self.search(in: window.rootViewController)
            }
            let search = try #require(found)
            try await Task.sleep(for: .seconds(0.7))  // the page's push
            nonisolated(unsafe) var keyboard = CGFloat.zero
            let shown = NotificationCenter.default.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main) {
                keyboard = ($0.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect)?.height ?? 0
            }
            defer { NotificationCenter.default.removeObserver(shown) }
            search.isActive = true
            search.searchBar.searchTextField.becomeFirstResponder()
            let list = try #require(Self.all(UICollectionView.self, in: window).first { $0.bounds.width == window.bounds.width })
            for _ in 0..<30 where keyboard < 200 { try await Task.sleep(for: .seconds(0.1)) }
            try #require(keyboard > 200, "without the keyboard this proves nothing")
            try await Task.sleep(for: .seconds(0.7))  // the ✕ slides in beside the field

            let whole = list.frame.height
            let close = try #require(Self.all(UIButton.self, in: window).last {  // the ✕ beside the field
                let f = $0.convert($0.bounds, to: window)
                return f.minX > window.bounds.width - 80 && f.minY > 0 && f.maxY < 200
            })
            close.sendActions(for: .touchUpInside)
            close.sendActions(for: .primaryActionTriggered)
            try #require(!search.isActive, "the ✕ closes it")
            var shortest = list.frame.height, lowest = CGFloat.zero
            for _ in 0..<60 {
                try await Task.sleep(for: .milliseconds(10))
                shortest = min(shortest, list.frame.height)
                lowest = max(lowest, list.layer.presentation()?.frame.minY ?? 0)
            }
            #expect(shortest == whole && lowest < 5, "cut from \(whole) to \(shortest), sank \(lowest) pt")
        }

        private static func search(in c: UIViewController?) -> UISearchController? {
            guard let c else { return nil }
            return c.navigationItem.searchController ?? c.children.lazy.compactMap(search).first
        }
        private static func all<V: UIView>(_ type: V.Type, in v: UIView) -> [V] {
            v.isHidden ? [] : [v as? V].compactMap { $0 } + v.subviews.flatMap { all(type, in: $0) }
        }
    }
}
