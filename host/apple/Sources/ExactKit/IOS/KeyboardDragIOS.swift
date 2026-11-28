#if os(iOS) || os(tvOS)
import ObjectiveC
import UIKit

extension Presenter {
    /// A finger drags a scroller in an interactive dismiss mode, the keyboard following it: the session's page, a
    /// node's scroller or a primary route's page.
    var interactiveKeyboardDrag: Bool {
        let drags = { (sv: UIScrollView) in
            [.interactive, .interactiveWithAccessory].contains(sv.keyboardDismissMode) && (sv.isTracking || sv.isDragging)
        }
        return drags(viewport) || scrollers.contains { views[$0]?.scrollView.map(drags) ?? false }
            || navigation.primaryRouteSurfaces.contains { $0.contentViewport.map(drags) ?? false }
    }
}
#endif

#if os(iOS)

/// A scroller's keyboard drag (LLP 1123 D7). While a finger drags the scroll view in an interactive dismiss mode, the
/// drag holds its window's dismiss padding (`KeyboardSampleIOS.hold`): its node's `-exact-keyboard-dismiss-padding` in
/// the window's points, read again whenever the window settles its padding, or, while a route bar's search field UIKit
/// carried onto the keys is the keyboard's editor, at least the field's top, which the drag takes once as it begins.
/// It lets the padding go as the drag ends, is cancelled or fails, which UIKit reports too for a scroll view taken out
/// of its window mid-drag. The scroll view's own pan target
/// was added first and hears the end first, so the release leaves UIKit's choice to dismiss the keyboard or bring it
/// back as it was (§"Evidence: measured on expo/exact", "Keyboard dismissal").
package final class KeyboardDrag: NSObject {
    private weak var scroll: UIScrollView?
    private var node: () -> NodeView?
    private weak var holding: KeyboardSampleIOS?
    /// The bar's search field UIKit carried onto the keys as this drag began, and how far its top was above theirs
    /// then, at rest: the field is part of the keys for the whole drag while it still edits (`carriedOnKeys`).
    private weak var carriedField: UIView?
    private var carriedOffset: CGFloat = 0

    nonisolated(unsafe) private static var key: UInt8 = 0

    private init(_ scroll: UIScrollView, node: @escaping () -> NodeView?) {
        self.scroll = scroll
        self.node = node
        super.init()
    }

    /// Watches `scroll`'s drags, whose padding is `node`'s: once per scroll view, a later call naming its node again.
    package static func watch(_ scroll: UIScrollView, node: @escaping () -> NodeView?) {
        if let drag = objc_getAssociatedObject(scroll, &key) as? KeyboardDrag {
            drag.node = node
            return
        }
        let drag = KeyboardDrag(scroll, node: node)
        objc_setAssociatedObject(scroll, &key, drag, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        scroll.panGestureRecognizer.addTarget(drag, action: #selector(panned(_:)))
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        guard let scroll else { return }
        switch pan.state {
        case .began, .changed:
            let interactive = scroll.keyboardDismissMode == .interactive || scroll.keyboardDismissMode == .interactiveWithAccessory
            guard interactive, let window = scroll.window, let sampler = KeyboardSampleIOS.existing(in: window) else { return release() }
            if holding !== sampler { release() }
            // Whether the keys carry the field is decided once, from the keys at rest before they follow the finger
            if holding == nil { takeCarriedField(in: window, keys: sampler.sample?.frame) }
            holding = sampler
            sampler.hold(for: scroll) { [weak self] in self?.padding() ?? 0 }
        default:
            release()
            node()?.presenter?.keyboardDragEnded()
        }
    }

    /// The padding this drag holds now, in its window's points: its node's, or at least the top of the field the keys
    /// carried as the drag began, while that field still edits in this window outside this scroller. The window asks
    /// it of its newest drag whenever it settles its padding, so a drag that takes it back from a newer one gives it
    /// as things are then, not as they were.
    private func padding() -> CGFloat {
        guard let scroll, let window = scroll.window else { return 0 }
        let authored = max(0, CGFloat(node()?.style["keyboard_dismiss_padding"]?.number ?? 0))
        let held = scroll.convert(CGRect(x: 0, y: 0, width: 0, height: authored), to: window).height
        guard let field = carriedField, field.isFirstResponder, field.window === window, !field.isDescendant(of: scroll) else { return held }
        return max(held, carriedOffset)
    }

    /// Takes the bar's search field UIKit carried onto the keys, if the keyboard's editor is one and the dragged
    /// scroller does not hold it (a field inside it moves with it).
    private func takeCarriedField(in window: UIWindow, keys: CGRect?) {
        carriedField = nil
        guard let scroll, let keys, let editor = node()?.presenter?.keyboardEditor, editor.window === window,
              !editor.isDescendant(of: scroll), Self.carriedOnKeys(editor, keys: keys, in: window) else { return }
        carriedField = editor
        carriedOffset = keys.minY - editor.convert(editor.bounds, to: window).minY
    }

    /// Whether `editor` is the search field of a route's bar that UIKit carried onto the keys (LLP 1123 D7), its
    /// owner found as the bar set it up: the field's delegate, which knows the navigation item the search is on.
    static func carriedOnKeys(_ editor: UIView, keys: CGRect, in window: UIWindow) -> Bool {
        guard let field = editor as? UITextField, let item = (field.delegate as? any BarSearchOwner)?.searchItem,
              item.searchController?.searchBar.searchTextField === field else { return false }
        return carriedOnKeys(field, item: item, keys: keys, in: window)
    }

    /// The test itself: the item's realized placement is integrated (on an iPhone, the toolbar's, which UIKit lays on
    /// the keys while the field edits); the field is in no navigation bar, its own route's or another column's, into
    /// which UIKit can integrate a split sidebar's search at the top; and it rests on the keys, its bottom at their top
    /// and less than its own height above it. A field UIKit keeps at the top meets none of these.
    static func carriedOnKeys(_ field: UIView, item: UINavigationItem, keys: CGRect, in window: UIWindow) -> Bool {
        guard #available(iOS 26.0, *), item.searchController != nil, field.window === window else { return false }
        let placement = item.searchBarPlacement
        guard placement == .integrated || placement == .integratedButton || placement == .integratedCentered else { return false }
        guard !sequence(first: field, next: { $0.superview }).contains(where: { $0 is UINavigationBar }) else { return false }
        let shown = field.convert(field.bounds, to: window)
        return shown.maxY <= keys.minY + 0.5 && keys.minY - shown.maxY < shown.height
    }

    private func release() {
        holding?.release(scroll)
        holding = nil
    }
}
/// The owner of a route bar's search field, which the bar makes the field's delegate: the navigation item the search
/// is on (LLP 1123 D7).
package protocol BarSearchOwner: AnyObject {
    var searchItem: UINavigationItem? { get }
}
#endif
