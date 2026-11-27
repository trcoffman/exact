// @ref LLP 1021 §5.4 — a content popover opened from glass lies over the
// keys. No window of the app's draws over the keyboard's, so while it does,
// the keys' window is made clear and a picture of the keys lies under the
// popover in its layer: the editor keeps the focus and the keys stay up as
// UIKit sees them, and nothing moves as the popover opens or closes. One
// picture serves an opening: once its ground goes (the editor, the keys, the
// mount, the scene), the keys come back at once and the popover stays above
// them until it closes.
#if os(iOS) || os(tvOS)
import UIKit

extension MenuHost {
    /// Where a lifted popover is placed: its layer, ended at the keys' top
    /// unless it may lie over them, with what lets it (`keysClaim`).
    func keysPlacement(_ entry: Lifted, _ popover: NodeView) -> (CGRect, KeysClaim?) {
        #if os(iOS)
        if let claim = keysClaim(entry, popover) { return (entry.layer.bounds, claim) }
        #endif
        return (abovePlacement(entry), nil)
    }

    /// After placing: a popover over the keys lays its cover; one that may
    /// not, or whose cover cannot be laid after all, is held above the keys
    /// in this pass.
    func keysPlaced(_ entry: Lifted, _ popover: NodeView, in placement: CGRect, claim: KeysClaim?) {
        var placement = placement
        #if os(iOS)
        if let claim {
            if lay(claim, entry, popover) { return }
            placement = abovePlacement(entry)
        }
        #endif
        holdAbove(popover, in: placement)
    }

    /// The layer's bounds, ended at the keys' top while they show.
    func abovePlacement(_ entry: Lifted) -> CGRect {
        var placement = entry.layer.bounds
        if let top = presenter?.keyboardTop {
            let end = entry.layer.convert(CGPoint(x: 0, y: top), from: nil).y
            placement.size.height = max(0, min(placement.maxY, end) - placement.minY)
        }
        return placement
    }

    func holdAbove(_ popover: NodeView, in placement: CGRect) {
        guard presenter?.keyboardTop != nil else { return }
        let height = popover.bounds.height
        let y = max(placement.minY + height / 2, min(popover.center.y, placement.maxY - height / 2))
        if popover.center.y != y { popover.center.y = y }
    }
}

#if os(iOS)
/// What lets a lifted popover lie over the keys, known before it is placed:
/// the opening's cover, kept while the keys stand as it took them, or the
/// keys' window, their frame and the editor that holds them.
enum KeysClaim {
    case kept(KeysCover)
    case new(keys: UIWindow, frame: CGRect, editor: UIView)
}

extension MenuHost {
    /// What lets `popover` lie over the keys: a content popover (no menu, by
    /// invocation or role, not manual, not nested in another) with no editor
    /// of its own, opened from glass, whose layer shows in the active window
    /// and has not spent its cover this opening, while the session's editor
    /// holds docked keys whose window is known. Nil keeps it above the keys,
    /// as UIKit lays out its own popover and menu, and spends a cover whose
    /// ground has gone.
    func keysClaim(_ entry: Lifted, _ popover: NodeView) -> KeysClaim? {
        let layer = entry.layer
        guard !layer.keysSpent, !entry.substitutesMenu, entry.ancestor == nil, !popover.isHidden,
              popover.props["popover"] != "manual", popover.props["accessibilityRole"] != "menu",
              let presenter, let window = presenter.viewport.window, layer.window === window, KeysCover.shows(layer),
              let opener = entry.source.flatMap({ presenter.views[$0] }), Materials.glass(opener.materialKind),
              let editor = presenter.keyboardEditor, editor.window === window, editor.isFirstResponder,
              let sample = KeyboardSampleIOS.existing(in: window)?.sample, sample.docked,
              let keys = KeyboardWindow.showing(sample.frame, over: window), !Self.edits(popover) else {
            spend(entry)
            return nil
        }
        if let cover = layer.keysCover {
            if cover.stands(keys, frame: sample.frame, editor: editor) { return .kept(cover) }
            spend(entry)
            return nil
        }
        return .new(keys: keys, frame: sample.frame, editor: editor)
    }

    /// Lays the claim's cover under the placed popover, true when it lies
    /// there: its box meets the keys, its layer reaches over all of them,
    /// drawn one to one, and their window gives a picture.
    func lay(_ claim: KeysClaim, _ entry: Lifted, _ popover: NodeView) -> Bool {
        let layer = entry.layer
        guard let window = layer.window else { spend(entry); return false }
        switch claim {
        case .kept(let cover):
            guard reaches(popover, cover.frame, layer, window) else { spend(entry); return false }
            cover.lay(in: layer)
        case let .new(keys, frame, editor):
            guard reaches(popover, frame, layer, window), keys.alpha == 1,
                  let cover = KeysCover(keys, frame: frame, over: window, editor: editor, entry: entry, menus: self) else { return false }
            layer.keysCover = cover
            cover.lay(in: layer)
        }
        return true
    }

    /// The opening's cover gone, the keys back at once, and no other this opening.
    func spend(_ entry: Lifted) {
        guard entry.layer.keysCover != nil else { return }
        entry.layer.keysCover = nil
        entry.layer.keysSpent = true
    }

    /// A popover whose cover has gone held above the keys, where it still shows (not one `sync` hid).
    func holdAboveKeys(_ entry: Lifted) {
        guard let popover = entry.popover, !popover.isHidden, agentOpen.values.contains(where: { $0 === entry }) else { return }
        holdAbove(popover, in: abovePlacement(entry))
    }

    private func reaches(_ popover: NodeView, _ keys: CGRect, _ layer: PopoverLayer, _ window: UIWindow) -> Bool {
        guard popover.convert(popover.bounds, to: nil).intersects(keys),
              let reach = NativeGeometry.hitRegion(of: layer, in: window), reach.insetBy(dx: -0.5, dy: -0.5).contains(keys) else { return false }
        let unit = layer.convert(CGRect(x: 0, y: 0, width: 1, height: 1), to: window)
        return abs(unit.width - 1) < 0.001 && abs(unit.height - 1) < 0.001
    }

    private static func edits(_ view: UIView) -> Bool {
        view is UIKeyInput || view.subviews.contains(where: edits)
    }
}

/// The keys made clear in their window while a popover lies over them, and
/// their picture under it in its layer, which takes a touch on the keys as a
/// touch outside the popover: it light-dismisses it and presses nothing.
/// While laid it checks on each frame that its ground holds (`holds`) and
/// lets go when it does not; the scene's deactivation lets it go at once.
final class KeysCover {
    private(set) weak var keys: UIWindow?
    private let keysID: ObjectIdentifier
    let frame: CGRect
    private weak var editor: UIView?
    private weak var entry: MenuHost.Lifted?
    private weak var menus: MenuHost?
    private let picture: KeysPicture
    private(set) var isLaid = false
    private var deactivates: NSObjectProtocol?

    /// Nil when the keys' window gives no picture (not yet drawn where they rest).
    init?(_ keys: UIWindow, frame: CGRect, over window: UIWindow, editor: UIView, entry: MenuHost.Lifted, menus: MenuHost) {
        guard let shot = keys.snapshotView(afterScreenUpdates: false) else { return nil }
        self.keys = keys
        keysID = ObjectIdentifier(keys)
        self.frame = frame
        self.editor = editor
        self.entry = entry
        self.menus = menus
        picture = KeysPicture(menus: menus)
        // The windows share the screen's points but not, on iOS 27, a UIScreen object, across which
        // UIKit converts no rect: the picture is placed by the windows' frames
        shot.frame.origin = CGPoint(x: keys.frame.minX - window.frame.minX - frame.minX, y: keys.frame.minY - window.frame.minY - frame.minY)
        picture.addSubview(shot)
    }

    /// Whether it was taken of `keys` at `frame` for `editor`.
    func stands(_ keys: UIWindow, frame: CGRect, editor: UIView) -> Bool {
        self.keys === keys && self.frame == frame && self.editor === editor
    }

    /// The picture at the bottom of `layer`, where the keys show, and the keys clear.
    func lay(in layer: UIView) {
        let place = layer.convert(frame, from: nil)
        if picture.frame != place { picture.frame = place }
        if picture.superview !== layer || layer.subviews.first !== picture { layer.insertSubview(picture, at: 0) }
        guard !isLaid, let keys else { return }
        isLaid = true
        KeysClearing.hold(keys, by: ObjectIdentifier(self))
        FrameClock.shared.want(self, .keysCover, rate: CAFrameRateRange(minimum: 10, maximum: 30, preferred: 30)) { [weak self] _ in
            guard let self, !holds else { return }
            retire()
        }
        deactivates = NotificationCenter.default.addObserver(forName: UIScene.willDeactivateNotification, object: layer.window?.windowScene, queue: .main) { [weak self] _ in
            self?.retire()
        }
    }

    /// The picture gone and, when no other cover of theirs is laid, the keys as they were, at once.
    func remove() {
        picture.removeFromSuperview()
        guard isLaid else { return }
        isLaid = false
        FrameClock.shared.drop(self)
        if let deactivates { NotificationCenter.default.removeObserver(deactivates) }
        deactivates = nil
        KeysClearing.release(keysID, by: ObjectIdentifier(self))
    }

    /// Its ground gone: the keys back at once, and its popover above them for the rest of its opening.
    func retire() {
        guard let entry, let menus else { return remove() }
        menus.spend(entry)
        menus.holdAboveKeys(entry)
    }

    deinit { remove() }

    /// While its keys are up and still clear, its editor holds them, and its
    /// picture shows under a shown popover in an active window.
    private var holds: Bool {
        guard let keys, !keys.isHidden, keys.alpha == 0, let editor, editor.isFirstResponder,
              menus?.presenter?.keyboardEditor === editor, let layer = picture.superview, Self.shows(layer),
              layer.subviews.contains(where: { $0 !== picture && !$0.isHidden }) else { return false }
        return true
    }

    /// Whether `view` shows: in a window of an active scene, with no hidden or clear ancestor.
    static func shows(_ view: UIView) -> Bool {
        guard let window = view.window, window.windowScene?.activationState == .foregroundActive else { return false }
        return sequence(first: view, next: { $0.superview }).allSatisfy { !$0.isHidden && $0.alpha > 0.01 }
    }

    /// Whether a touch at `point` (the window's points) that hits `hit` in the
    /// app's window lands over keys a laid cover has cleared, or on the popover over them.
    static func takes(_ hit: UIView, at point: CGPoint) -> Bool {
        guard let cover = PopoverLayer.containing(hit)?.keysCover, cover.isLaid, cover.keys?.alpha == 0 else { return false }
        return cover.frame.contains(point)
    }
}

/// The keys' picture under a popover: a touch on it is a touch outside the popover.
private final class KeysPicture: UIView {
    private weak var menus: MenuHost?
    init(menus: MenuHost) {
        self.menus = menus
        super.init(frame: .zero)
        clipsToBounds = true
    }
    required init?(coder: NSCoder) { nil }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { menus?.lightDismiss(self) }
}

/// The keys' windows made clear, each while one of its covers is laid: its
/// alpha as it was comes back when its last cover goes, unless UIKit has
/// set another since.
enum KeysClearing {
    private struct Clear { weak var window: UIWindow?; let alpha: CGFloat; var covers: Set<ObjectIdentifier> }
    nonisolated(unsafe) private static var clear: [ObjectIdentifier: Clear] = [:]

    static func hold(_ window: UIWindow, by cover: ObjectIdentifier) {
        let id = ObjectIdentifier(window)
        if clear[id] == nil {
            clear[id] = Clear(window: window, alpha: window.alpha, covers: [])
            window.alpha = 0
        }
        clear[id]?.covers.insert(cover)
    }

    static func release(_ window: ObjectIdentifier, by cover: ObjectIdentifier) {
        guard var entry = clear[window] else { return }
        entry.covers.remove(cover)
        if entry.covers.isEmpty {
            if entry.window?.alpha == 0 { entry.window?.alpha = entry.alpha }
            clear[window] = nil
        } else {
            clear[window] = entry
        }
    }
}
#else
enum KeysClaim {}
final class KeysCover {
    static func takes(_ hit: UIView, at point: CGPoint) -> Bool { false }
}
#endif
#if os(iOS)

/// The window UIKit draws the keys in, known by what UIKit says of it rather
/// than by its class: the one window no scene lists in its `windows` that
/// became visible, alone, since the keyboard last showed or hid, and holds
/// the frame the keyboard's local `keyboardWillShowNotification` then gives
/// (LLP 1021 §5.4, measured on iOS 26.0 to 27.1; its scene is not the
/// app's). The watch starts as the app first uses Exact (`ExactApp.shared`).
enum KeyboardWindow {
    /// Each window so confirmed, while it lives, with the keys' last frame
    /// in it the keyboard gave, in screen points.
    nonisolated(unsafe) private static let seen = NSHashTable<UIWindow>.weakObjects()
    nonisolated(unsafe) private static var ends: [ObjectIdentifier: CGRect] = [:]
    /// The windows no scene lists that became visible since the keyboard last showed or hid.
    nonisolated(unsafe) private static let pending = NSHashTable<UIWindow>.weakObjects()
    nonisolated(unsafe) private static var watching: [NSObjectProtocol] = []

    static func watch() {
        guard watching.isEmpty else { return }
        let center = NotificationCenter.default
        watching = [
            center.addObserver(forName: UIWindow.didBecomeVisibleNotification, object: nil, queue: .main) { note in
                guard let window = note.object as? UIWindow, let scene = window.windowScene, !scene.windows.contains(window) else { return }
                pending.add(window)
            },
            center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { note in
                defer { pending.removeAllObjects() }
                guard let end = local(note) else { return }
                let candidates = pending.allObjects.filter { !$0.isHidden && $0.frame.contains(end) }
                if candidates.count == 1 { seen.add(candidates[0]) }
                // (The frame's change was told before this show: the window it confirms takes it now.)
                for window in seen.allObjects where !window.isHidden && window.frame.contains(end) { ends[ObjectIdentifier(window)] = end }
            },
            center.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { note in
                guard let end = local(note) else { return }
                for window in seen.allObjects where !window.isHidden && window.frame.contains(end) { ends[ObjectIdentifier(window)] = end }
            },
            center.addObserver(forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main) { _ in
                pending.removeAllObjects()
            },
        ]
    }

    /// A notification's end frame, in screen points, when it is this app's keyboard's.
    private static func local(_ note: Notification) -> CGRect? {
        guard (note.userInfo?[UIResponder.keyboardIsLocalUserInfoKey] as? Bool) != false else { return nil }
        return (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
    }

    /// The keys' window while it shows `keys`, a frame in `window`'s points,
    /// where the keyboard last said it would: one visible, above `window` and
    /// as large; nil unless exactly one answers.
    static func showing(_ keys: CGRect, over window: UIWindow) -> UIWindow? {
        let shown = keys.offsetBy(dx: window.frame.minX, dy: window.frame.minY)
        let found = seen.allObjects.filter { candidate in
            guard candidate !== window, !candidate.isHidden, let scene = candidate.windowScene, !scene.windows.contains(candidate),
                  candidate.windowLevel > window.windowLevel, candidate.frame == window.frame,
                  candidate.bounds.contains(keys), let end = ends[ObjectIdentifier(candidate)] else { return false }
            return abs(end.minX - shown.minX) < 1 && abs(end.minY - shown.minY) < 1 && abs(end.width - shown.width) < 1 && abs(end.height - shown.height) < 1
        }
        return found.count == 1 ? found[0] : nil
    }
}
#endif
#endif
