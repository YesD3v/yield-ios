// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

import SwiftUI

@main struct YieldApp: SwiftUI.App {
    @UIApplicationDelegateAdaptor(Starter.self) private var starter
    var body: some Scene { WindowGroup { Root() } }
}

final class Starter: NSObject, UIApplicationDelegate {
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Letters.fit()
        app.open()
        lockScreen.open()
        outside.open()
        Trying.start()
        return true
    }
    func application(_ a: UIApplication, supportedInterfaceOrientationsFor w: UIWindow?) -> UIInterfaceOrientationMask { Turn.all }
    func applicationDidReceiveMemoryWarning(_ a: UIApplication) { Pictures.shared.forget() }
    func applicationWillTerminate(_ a: UIApplication) { outside.close(); deck.save(); Store.settle() }
}

struct Root: View {
    @Environment(\.colorScheme) private var system
    @Environment(\.scenePhase) private var phase
    @Namespace private var space

    var body: some View {
        @Bindable var y = app
        let mode = app.set.lightMode, shown = app.player ? nil : app.top.flatMap { o -> String? in switch o.place { case .setting, .shelf: nil; default: o.page?.image ?? o.image } }
        Tabs(space: space)
            .environment(\.look, theme.bright)
            .fullScreenCover(isPresented: $y.player) { Player().navigationTransition(.zoom(sourceID: "player", in: space)).environment(\.look, theme.dark).environment(\.colorScheme, .dark).preferredColorScheme(.dark).modifier(Sheets(over: 1)) }
            .modifier(Sheets(over: 0))
            .preferredColorScheme(mode == "light" ? .light : mode == "windows" ? nil : .dark)
            // The background is made of what's open, or of what plays.
            .onChange(of: "\(shown ?? "") \(stage.current?.key ?? "") \(app.coversFound)", initial: true) { app.backdrop(shown) }
            .onChange(of: "\(system) \(app.moodOf) \(app.set.look) \(app.set.lookColorMode) \(app.set.lookColor) \(mode)", initial: true) { theme.follow(system) }
            .onChange(of: phase) { _, now in
                Engine.shared.far = now == .background
                if now == .active { app.findLocals(); if loads.on, !loads.paused { loads.resume() } } else { deck.save() }
                if now == .active { sync.front(true) } else if now == .background { sync.front(false) }
                if now == .background { Task.detached { Store.settle() } }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIContentSizeCategory.didChangeNotification)) { _ in Letters.fit() }
            .onOpenURL { u in
                // yield://import?url=…, or a file that was opened with Yield.
                if u.isFileURL { app.work({ await OwnMusic.take([u]) }) { r in if (try? r.get()) ?? 0 > 0 { app.findLocals(); app.done(t("It's in your own music now")) } } }
                else if u.host == "player" { if stage.current != nil { app.sheet = nil; app.player = true } } // (the widget)
                else if let link = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value { app.bringIn(link) }
            }
            .background(WindowReader { w in Pull.shared.open(in: w); if let s = w.windowScene { Overlay.shared.open(in: s) } })
    }
}
extension Letters {
    /// As large as the phone's text size says, within reason.
    @MainActor static func fit() {
        scale = (UIFontMetrics.default.scaledValue(for: 100) / 100).clamped(0.86, 1.3)
        // The names of the pages are in Yield's letters too.
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: face(33 * scale, 700, wide: 1.16, big: true) as UIFont]
        bar.titleTextAttributes = [.font: face(16.5 * scale, 700) as UIFont]
    }
}
/// Tells which window it's in.
private struct WindowReader: UIViewRepresentable {
    let found: (UIWindow) -> Void
    final class V: UIView { var found: ((UIWindow) -> Void)?; override func didMoveToWindow() { if let window { found?(window) } } }
    func makeUIView(context: Context) -> V { let v = V(); v.found = found; v.isUserInteractionEnabled = false; return v }
    func updateUIView(_ v: V, context: Context) {}
}

// MARK: - the four places

private struct Tabs: View {
    let space: Namespace.ID
    @Environment(\.look) private var p

    var body: some View {
        TabView(selection: Binding(get: { app.tab }, set: { app.pick($0) })) {
            Tab(t("Home"), systemImage: "house.fill", value: MainTab.home) { Stack(tab: .home) { HomeScreen() } }
            Tab(t("Explore"), systemImage: "globe", value: MainTab.explore) { Stack(tab: .explore) { ExploreScreen() } }
            Tab(t("Library"), systemImage: "square.stack.fill", value: MainTab.library) { Stack(tab: .library) { LibraryScreen() } }
            Tab(value: MainTab.search, role: .search) { Stack(tab: .search) { SearchScreen() } }
        }
        .tint(p.accent).tabBarMinimizeBehavior(.never).modifier(MiniPlace(space: space))
    }
}
/// What plays has its place over the tabs, once there's something.
private struct MiniPlace: ViewModifier {
    let space: Namespace.ID
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) { content.tabViewBottomAccessory(isEnabled: stage.current != nil || stage.isFar) { Mini(space: space) } } else { content.tabViewBottomAccessory { Mini(space: space) } }
    }
}

/// A place, and the pages that were opened in it.
private struct Stack<C: View>: View {
    let tab: MainTab
    @ViewBuilder let content: C
    @Namespace private var space
    var body: some View {
        NavigationStack(path: Binding(get: { app.stacks[tab] ?? [] }, set: { app.stacks[tab] = $0 })) {
            content.navigationDestination(for: Open.self) { o in PageOf(o: o).modifier(Lands(from: o.from, space: space)) }
        }
        .environment(\.flight, space)
    }
}
/// A page grows out of the cover that was tapped, and shrinks back into it.
private struct Lands: ViewModifier {
    let from: String?, space: Namespace.ID
    func body(content: Content) -> some View { if let from { content.navigationTransition(.zoom(sourceID: from, in: space)) } else { content } }
}
private struct PageOf: View {
    let o: Open
    var body: some View {
        switch o.place {
        case .shelf(let what, let here): ShelfPage(what: what, here: here)
        case .setting(let page): SettingsPage(page: page)
        default: PageScreen(o: o)
        }
    }
}

extension View {
    /// A page: the cover's colors are behind it.
    func onBackdrop() -> some View { background { Backdrop() } }
    /// Tapped again, a tab goes back up to its start.
    func upAgain(_ tab: MainTab, _ at: Binding<ScrollPosition>) -> some View { onChange(of: app.upAgain) { if app.tab == tab { withAnimation(.smooth) { at.wrappedValue.scrollTo(edge: .top) } } } }
}

// MARK: - what plays, small

/// A tap opens the player, a wipe goes to the next song or back.
private struct Mini: View {
    let space: Namespace.ID
    @Environment(\.tabViewBottomAccessoryPlacement) private var place
    @Environment(\.look) private var p
    @State private var x: CGFloat = 0

    var body: some View {
        if let s = stage.current {
            let small = place == .inline, on = stage.playing && !app.player
            HStack(spacing: 0) {
                HStack(spacing: 10) {
                    SongCover(song: s).frame(width: small ? 28 : 34, height: small ? 28 : 34).clipShape(.rect(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 5) { Moving(s.title, type(14, 700), p.text, on: on); if !small { Marks(song: s) } }
                        if !small { if let d = sync.driven { HStack(spacing: 4) { Image(systemName: Sync.icon(d.system)).font(.system(size: 9.5, weight: .bold)); Moving("\(d.name) · \(s.artist)", type(12, 600), p.accent, on: on) }.foregroundStyle(p.accent) } else { Moving(s.artist, type(12), p.subtle, on: on) } }
                    }
                    Spacer(minLength: 0)
                }
                .offset(x: x).opacity(1 - Double(min(abs(x) / 130, 1))).contentShape(.rect)
                .onTapGesture { app.player = true }.accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityIdentifier("mini")
                .gesture(DragGesture(minimumDistance: 12).onChanged { g in if abs(g.translation.width) > abs(g.translation.height) { x = g.translation.width * 0.8 } }.onEnded { g in
                    // (A quick flick counts like a long way.)
                    let far = abs(g.translation.width) > 20 && abs(g.predictedEndTranslation.width) > 140 ? g.predictedEndTranslation.width : g.translation.width
                    if g.translation.height < -40, abs(g.translation.height) > abs(far) { app.player = true }
                    guard abs(far) > 64 else { return withAnimation(.spring(duration: 0.35)) { x = 0 } }
                    if far < 0 { stage.skip() } else { stage.previous() }
                    x = far < 0 ? 60 : -60
                    withAnimation(.spring(duration: 0.4, bounce: 0.25)) { x = 0 }
                })
                PlayRing(size: small ? 30 : 34)
                if !small { Button { stage.skip() } label: { Image(systemName: "forward.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(p.text).frame(width: 42, height: 42).contentShape(.rect) }.buttonStyle(.press(0.82)).accessibilityLabel(t("Next")) }
            }
            .padding(.leading, small ? 10 : 12).padding(.trailing, small ? 8 : 6).matchedTransitionSource(id: "player", in: space)
        } else if let d = sync.driven {
            // (Controlled, and quiet: a tap leads back to the list of devices.)
            Button { sync.press() } label: { HStack(spacing: 10) { Image(systemName: Sync.icon(d.system)).foregroundStyle(p.accent); Text("\(d.name) · \(t("Nothing is playing there"))").font(type(14, 600)).foregroundStyle(p.text).lineLimit(1); Spacer(minLength: 0) }.padding(.horizontal, 16).contentShape(.rect) }.buttonStyle(.press(0.98))
        } else { Text(t("Nothing is playing")).font(type(14)).foregroundStyle(p.subtle) }
    }
}

/// Play and pause, with how far along the song is around it.
struct PlayRing: View {
    var size: CGFloat = 34
    @Environment(\.look) private var p
    var body: some View {
        Button { stage.toggle() } label: {
            ZStack {
                // (It goes on by less than a dot of the screen at a time, so it doesn't have to be animated in between: that would keep the phone
                // drawing without a break, on every page.)
                TimelineView(.animation(minimumInterval: 0.25, paused: !stage.playing)) { _ in
                    let n = stage.jumps, part = stage.length > 0 ? (stage.position / stage.length).clamped(0, 1) : 0
                    ZStack { Circle().stroke(p.text.opacity(0.16), lineWidth: 2.2); Circle().trim(from: 0, to: part).stroke(p.accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.smooth(duration: 0.35), value: n) }
                }
                PlayState(size: size * 0.54, color: p.text)
            }
            .frame(width: size, height: size).padding(4).contentShape(.circle)
        }
        .buttonStyle(.press(0.86)).accessibilityLabel(t(stage.playing || stage.busy ? "Pause" : "Play"))
    }
}

// MARK: - what's said

/// A window of its own over everything, also over the player and the sheets: what it says is always seen, and everything else is still touched.
@MainActor final class Overlay {
    static let shared = Overlay()
    fileprivate var frame = CGRect.zero
    private var window: Through?
    private var host: Host?
    /// The phone asks the window on top what its bar with the clock looks like: 0 as the look is, 1 white, 2 not there at all.
    func bar(_ n: Int) { host?.bar = n }
    func open(in scene: UIWindowScene) {
        if window?.windowScene === scene { return }
        let w = Through(windowScene: scene)
        w.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue - 1)
        w.backgroundColor = .clear
        let c = Host(rootView: Said())
        c.view.backgroundColor = .clear
        w.rootViewController = c
        w.isHidden = false
        window = w
        host = c
    }
    fileprivate final class Host: UIHostingController<Said> {
        var bar = 0 { didSet { if bar != oldValue { UIView.animate(withDuration: 0.3) { self.setNeedsStatusBarAppearanceUpdate() } } } }
        override var preferredStatusBarStyle: UIStatusBarStyle { bar == 0 ? .default : .lightContent }
        override var prefersStatusBarHidden: Bool { bar == 2 }
        override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }
    }
    fileprivate final class Through: UIWindow {
        /// (Only while something is said. A notice still tells where it is on its way out, and what was under it couldn't be touched any more: the
        /// buttons of the player on the whole screen, and the place the player is pulled down from.)
        override func hitTest(_ p: CGPoint, with e: UIEvent?) -> UIView? { app.notice != nil && Overlay.shared.frame.contains(p) ? super.hitTest(p, with: e) : nil }
        override var canBecomeKey: Bool { false }
    }
}

private struct Said: View {
    var body: some View {
        let mode = app.set.lightMode, bar = without("clock") || app.full ? 2 : app.player ? app.bare ? 2 : 1 : app.top?.dark == true ? 1 : 0
        VStack {
            if let n = app.notice { NoticePill(n: n).id(n.sign == .busy && n.part != nil ? -1 : n.id).transition(.asymmetric(insertion: .move(edge: .top).combined(with: .scale(scale: 0.6)).combined(with: .opacity), removal: .scale(scale: 0.7).combined(with: .opacity))) }
            Spacer()
        }
        // (On the whole screen the buttons are at the top: it stands under them.)
        .padding(.top, app.full ? 54 : 6).frame(maxWidth: .infinity).animation(.spring(duration: 0.42, bounce: 0.28), value: app.notice?.id)
        .onChange(of: app.notice == nil) { if $1 { Overlay.shared.frame = .zero } }
        .onChange(of: bar) { Overlay.shared.bar($1) }
        .environment(\.look, app.player ? theme.dark : theme.bright).preferredColorScheme(app.player ? .dark : mode == "light" ? .light : mode == "windows" ? nil : .dark)
    }
}
private struct NoticePill: View {
    let n: Notice
    @State private var y: CGFloat = 0
    @Environment(\.look) private var p
    var body: some View {
        HStack(spacing: 10) {
            switch n.sign {
            case .busy: if let part = n.part { ZStack { Circle().stroke(p.text.opacity(0.18), lineWidth: 2.6); Circle().trim(from: 0, to: max(part, 0.03)).stroke(p.accent, style: StrokeStyle(lineWidth: 2.6, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.smooth(duration: 0.3), value: part) }.frame(width: 18, height: 18) } else { ProgressView().controlSize(.small).tint(p.text) }
            case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(p.accent).symbolEffect(.bounce, value: n.id)
            case .error: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(p.error)
            case .info: Image(systemName: "info.circle.fill").foregroundStyle(p.accent)
            }
            Text(n.text).font(type(14, 600)).foregroundStyle(p.text).lineLimit(3).multilineTextAlignment(.leading).contentTransition(.numericText())
            if n.click != nil, n.sign != .busy { Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(p.subtle) }
        }
        .font(.system(size: 17, weight: .semibold)).padding(.horizontal, 17).padding(.vertical, 12).plate(.rect(cornerRadius: 25, style: .continuous), p, touch: n.click != nil).padding(.horizontal, 18)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { Overlay.shared.frame = $0 }
        .offset(y: y).onTapGesture { if let c = n.click { app.hush(); c() } }
        // (Pulled down it's the player that's meant.)
        .gesture(DragGesture(minimumDistance: 6).onChanged { y = min($0.translation.height, 12); if app.player, $0.translation.height > 56 { app.player = false } }.onEnded { if $0.translation.height < -16 { app.hush() }; withAnimation(.spring) { y = 0 } })
        .sensoryFeedback(n.sign == .error ? .error : .success, trigger: n.id) { _, _ in n.sign == .error }
        .accessibilityElement(children: .combine).accessibilityAddTraits(n.click != nil ? .isButton : [])
    }
}
