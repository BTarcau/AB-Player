import SwiftUI
import UIKit

/// Lamplight's reading screen: the whole chapter with the sentence being read
/// highlighted, follow-along scrolling, and the player card at the bottom.
struct ReaderView: View {
    @Environment(ReaderPlayer.self) private var reader
    @Environment(ReaderSettings.self) private var settings
    @Environment(VoiceStatus.self) private var status
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase

    @State private var showContents = false
    @State private var showDisplay = false
    @State private var showVoice = false
    @State private var showSettings = false
    @State private var showCast = false
    @State private var currentVisible = true
    @State private var catchUp = 0
    /// Listening full screen: just the page and a play/pause button (a tap toggles it).
    @State private var fullScreen = false

    private var palette: ReaderPalette { ReaderPalette.resolve(settings.theme, scheme) }

    var body: some View {
        let p = palette
        ZStack(alignment: .bottom) {
            Color(p.paper).ignoresSafeArea()
            if let chapter = reader.chapter, let book = reader.book {
                BookTextView(
                    chapters: reader.chapters, bookTitle: book.title, place: BookPlace(ch: reader.ch, s: reader.s),
                    follow: settings.follow, fade: settings.fadeRead,
                    palette: p, font: settings.font, size: settings.fontSize, rules: settings.rules,
                    jumpCount: reader.jumpCount, catchUp: catchUp, readMode: settings.readMode,
                    fullScreen: fullScreen && !settings.readMode,
                    onTap: { fullScreen.toggle() },
                    onDoubleTap: { place in
                        // Read from the sentence that was double-tapped, playing or not.
                        reader.seek(place.ch, place.s)
                        settings.follow = true
                        if reader.state == .idle { reader.play() }
                    },
                    onUserScroll: { if settings.follow { settings.follow = false } },
                    onVisibility: { currentVisible = $0 },
                    onReadPosition: { if reader.state == .idle { reader.seek($0.ch, $0.s) } }
                )
                .ignoresSafeArea(edges: .bottom)
                // Full screen fades the bar but keeps its space, so the page doesn't jump.
                .safeAreaInset(edge: .top) {
                    topBar(book: book, chapter: chapter, p)
                        .opacity(fullScreen && !settings.readMode ? 0 : 1)
                        .allowsHitTesting(!(fullScreen && !settings.readMode))
                }

                if settings.readMode {
                    listenButton(p)
                        .frame(maxWidth: ReadingTextView.measure + 40, alignment: .trailing)
                } else {
                    // The catch-up button sits just above the player, whatever its height.
                    VStack(spacing: 10) {
                        if !settings.follow && !currentVisible {
                            Button {
                                settings.follow = true
                                catchUp += 1
                            } label: {
                                Label("Back to where it's reading", systemImage: "chevron.down")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 16).padding(.vertical, 10)
                                    .background(Color(p.lampDark), in: Capsule())
                                    .foregroundStyle(Color(p.paper))
                            }
                            .transition(.opacity)
                        }
                        if fullScreen {
                            fullScreenPlayButton(p)
                                .transition(.opacity)
                        } else {
                            PlayerCard(palette: p, showVoice: $showVoice, showCast: $showCast, onRead: enterReadMode)
                                .frame(maxWidth: ReadingTextView.measure + 40)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .transition(.move(edge: .bottom))
                }
            } else if reader.isLoading {
                ProgressView("Opening…").tint(Color(p.ink)).foregroundStyle(Color(p.ink))
            }
        }
        .preferredColorScheme(settings.theme == .auto ? nil : (settings.theme == .dark ? .dark : .light))
        .sheet(isPresented: $showContents) { ContentsSheet(palette: p) }
        .sheet(isPresented: $showDisplay) { DisplaySheet().presentationDetents([.medium]) }
        .sheet(isPresented: $showVoice) { VoiceSheet() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showCast) { if let book = reader.book { CharacterVoicesSheet(book: book) } }
        // Coming back to the app finds the sentence being read (in read mode the page stays put).
        .onChange(of: scenePhase) { _, phase in if phase == .active && !settings.readMode { catchUp += 1 } }
        .onChange(of: settings.follow) { _, on in if on { catchUp += 1 } }
        // Playing from the lock screen or headphones brings the player back.
        .onChange(of: reader.state) { _, state in if state != .idle && settings.readMode { leaveReadMode() } }
        // …as does opening the reader while it's already playing (from the mini player, say).
        .onAppear { if reader.state != .idle && settings.readMode { leaveReadMode() } }
        .animation(.easeInOut(duration: 0.25), value: settings.readMode)
        .animation(.easeInOut(duration: 0.2), value: currentVisible)
        .animation(.easeInOut(duration: 0.2), value: settings.follow)
        .animation(.easeInOut(duration: 0.25), value: fullScreen)
    }

    /// Full screen's only control.
    private func fullScreenPlayButton(_ p: ReaderPalette) -> some View {
        Button { reader.togglePlay() } label: {
            ZStack {
                Circle().fill(Color(p.lamp)).frame(width: 62, height: 62)
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
                if reader.state == .preparing {
                    ProgressView().tint(Color(p.paper))
                } else {
                    Image(systemName: reader.state == .idle ? "play.fill" : "pause.fill")
                        .font(.title2).foregroundStyle(Color(p.paper))
                }
            }
        }
        .accessibilityLabel(reader.state == .idle ? "Play" : "Pause")
        .accessibilityHint("Tap the page to bring back the player")
        .padding(.bottom, 10)
    }

    /// Puts the player away so the book can be read on the page, silently.
    private func enterReadMode() {
        if reader.state != .idle { reader.pause() }
        fullScreen = false
        settings.readMode = true
    }

    /// Brings the player back, from the place the reader has got to.
    private func leaveReadMode() {
        settings.readMode = false
        // Turning follow on brings the sentence into view (see onChange(of: follow)).
        if settings.follow { catchUp += 1 } else { settings.follow = true }
    }

    /// In read mode, the way back to listening.
    private func listenButton(_ p: ReaderPalette) -> some View {
        Button(action: leaveReadMode) {
            LampGlyph(kind: .listen)
                .foregroundStyle(Color(p.paper))
                .frame(width: 38, height: 38)
                .frame(width: 62, height: 62)
                .background(Color(p.lamp), in: Circle())
                .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
        }
        .accessibilityLabel("Listen")
        .accessibilityHint("Brings back the player, from where you've read to")
        .padding(.horizontal, 20).padding(.bottom, 10)
    }

    private func topBar(book: Book, chapter: TextChapter, _ p: ReaderPalette) -> some View {
        HStack(spacing: 4) {
            Button { reader.save(force: true); dismiss() } label: {
                Image(systemName: "chevron.down").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Back to library")
            Button { showContents = true } label: {
                VStack(spacing: 1) {
                    Text(chapter.title).font(.subheadline.weight(.bold)).lineLimit(1)
                    Text("Chapter \(reader.ch + 1) of \(reader.chapters.count) · tap for contents")
                        .font(.caption2).foregroundStyle(Color(p.inkSoft)).lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
            .accessibilityLabel("Contents. \(chapter.title)")
            Button { showDisplay = true } label: {
                Text("Aa").font(.system(size: 18, weight: .semibold, design: .serif)).frame(width: 40, height: 44)
            }
            .accessibilityLabel("Display")
            Button { showSettings = true } label: {
                Image(systemName: "slider.horizontal.3").font(.title3).frame(width: 40, height: 44)
            }
            .accessibilityLabel("Settings")
        }
        .foregroundStyle(Color(p.ink))
        .padding(.horizontal, 6)
        .background(.ultraThinMaterial)
    }
}

// MARK: - Player card

private struct PlayerCard: View {
    @Environment(ReaderPlayer.self) private var reader
    @Environment(ReaderSettings.self) private var settings
    @Environment(VoiceStatus.self) private var status
    let palette: ReaderPalette
    @Binding var showVoice: Bool
    @Binding var showCast: Bool
    let onRead: () -> Void
    private static let readWidth: CGFloat = 44
    @State private var store = CastStore.shared

    private var castOn: Bool {
        guard let id = reader.bookID, store.bookID == id, let cast = store.cast else { return false }
        return cast.enabled
    }

    var body: some View {
        let p = palette
        let info = reader.positionInfo
        VStack(spacing: 10) {
            if !status.line.isEmpty {
                Text(status.line).font(.caption).foregroundStyle(Color(p.inkSoft)).multilineTextAlignment(.center).lineLimit(3)
            }
            HStack(spacing: 10) {
                Text(Fmt.clock(info.chapterElapsed)).font(.caption.monospacedDigit())
                GeometryReader { geo in
                    let frac = info.chapterTotal > 0 ? min(1, info.chapterElapsed / info.chapterTotal) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(p.inkSoft).opacity(0.25))
                        Capsule().fill(LinearGradient(colors: [Color(p.brass).opacity(0.7), Color(p.brass)], startPoint: .leading, endPoint: .trailing))
                            .frame(width: geo.size.width * frac)
                    }
                    .frame(height: 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                        reader.seekChapterFraction(max(0, min(1, v.location.x / geo.size.width)))
                    })
                }
                .frame(height: 24)
                .accessibilityElement()
                .accessibilityLabel("Position in chapter")
                .accessibilityValue("\(Fmt.clock(info.chapterElapsed)) of \(Fmt.clock(info.chapterTotal))")
                .accessibilityAdjustableAction { dir in dir == .increment ? reader.next() : reader.previous() }
                Text("-" + Fmt.clock(max(0, info.chapterTotal - info.chapterElapsed))).font(.caption.monospacedDigit())
            }
            .foregroundStyle(Color(p.inkSoft))
            // Back, play/pause and forward, on their own row, with read mode at the end.
            HStack(spacing: 0) {
                // Balances the Read button so the transport stays centred.
                Color.clear.frame(width: Self.readWidth, height: 1)
                Spacer(minLength: 0)
                skipButton(back: true)
                Spacer(minLength: 6).frame(maxWidth: 22)
                Button { reader.togglePlay() } label: {
                    ZStack {
                        Circle().fill(Color(p.lamp)).frame(width: 58, height: 58)
                        if reader.state == .preparing {
                            ProgressView().tint(Color(p.paper))
                        } else {
                            Image(systemName: reader.state == .idle ? "play.fill" : "pause.fill")
                                .font(.title2).foregroundStyle(Color(p.paper))
                        }
                    }
                }
                .accessibilityLabel(reader.state == .idle ? "Play" : "Pause")
                Spacer(minLength: 6).frame(maxWidth: 22)
                skipButton(back: false)
                Spacer(minLength: 0)
                Button(action: onRead) {
                    VStack(spacing: 3) {
                        LampGlyph(kind: .book).frame(width: 34, height: 18)
                        Text("Read").font(.system(size: 9, weight: .semibold)).foregroundStyle(Color(p.inkSoft))
                    }
                    .frame(width: Self.readWidth, height: 48)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Read without audio")
                .accessibilityHint("Puts the player away so you can read on the page")
            }
            .foregroundStyle(Color(p.ink))
            // Speed, sleep timer, character voices and the voice, underneath.
            HStack {
                Button { showVoice = true } label: {
                    Text(String(format: "%.1f×", settings.speed)).font(.subheadline.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color(p.paper2), in: Capsule())
                }
                .accessibilityLabel("Speed \(String(format: "%.1f", settings.speed)). Voice and speed")
                Spacer(minLength: 0)
                SleepTimerMenu(sleep: reader.sleep, remaining: reader.sleepRemaining, tint: Color(p.brass), plain: Color(p.inkSoft)) { reader.setSleep($0) }
                Spacer(minLength: 0)
                Button { showCast = true } label: {
                    Image(systemName: castOn ? "person.2.wave.2.fill" : "person.2.wave.2")
                        .font(.body).foregroundStyle(castOn ? Color(p.brass) : Color(p.inkSoft))
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel(castOn ? "Character voices, on" : "Character voices")
                Spacer(minLength: 0)
                Button { showVoice = true } label: {
                    Text(voiceLabel).font(.subheadline.weight(.semibold)).lineLimit(1)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color(p.paper2), in: Capsule())
                }
                .accessibilityLabel("Voice \(voiceLabel)")
            }
            .foregroundStyle(Color(p.ink))
        }
        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 8)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22)
                .fill(Color(p.card))
                .shadow(color: .black.opacity(0.15), radius: 12, y: -2)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    /// Sentence or paragraph back/forward, captioned with what it moves by;
    /// press and hold to change that.
    private func skipButton(back: Bool) -> some View {
        Button { back ? reader.previous() : reader.next() } label: {
            VStack(spacing: 1) {
                Image(systemName: back ? "arrow.counterclockwise" : "arrow.clockwise").font(.title3.weight(.semibold))
                Text(settings.skipUnit.label).font(.system(size: 9, weight: .semibold)).foregroundStyle(Color(palette.inkSoft))
            }
            .frame(width: 58, height: 48)
        }
        .contextMenu {
            Section("Skip by") {
                ForEach(SkipUnit.allCases) { u in
                    Button { settings.skipUnit = u } label: {
                        if settings.skipUnit == u { Label(u.label, systemImage: "checkmark") } else { Text(u.label) }
                    }
                }
            }
        }
        .accessibilityLabel("\(back ? "Previous" : "Next") \(settings.skipUnit.rawValue)")
        .accessibilityHint("Press and hold to skip by sentence or paragraph")
    }

    private var voiceLabel: String {
        switch settings.source {
        case .kokoro: return friendlyVoiceName(settings.kokoroVoice).name
        case .device: return DeviceVoice.voices().first { $0.id == settings.deviceVoice }?.name ?? "Voice"
        case .pocket: return settings.pocketVoice.capitalized
        }
    }
}

// MARK: - Chapter text

/// Keeps lines at a comfortable length on wide screens (iPad, landscape) by
/// widening the side margins; on an iPhone they stay at 20 points.
final class ReadingTextView: UITextView {
    static let measure: CGFloat = 680

    /// The text view keeps its text storage only weakly, so this holds it.
    private var storage: NSTextStorage?

    /// A text view drawn by a `ReadingLayoutManager`.
    static func make() -> ReadingTextView {
        let storage = NSTextStorage()
        let lm = ReadingLayoutManager()
        storage.addLayoutManager(lm)
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        lm.addTextContainer(container)
        let tv = ReadingTextView(frame: .zero, textContainer: container)
        tv.storage = storage
        return tv
    }

    override func layoutSubviews() {
        let side = max(20, ((bounds.width - Self.measure) / 2).rounded())
        if textContainerInset.left != side {
            textContainerInset.left = side
            textContainerInset.right = side
        }
        super.layoutSubviews()
    }
}

/// Draws the read text faded and a glow behind the sentence being read while
/// drawing, so moving them only redraws: changing the text's own attributes
/// would make it lay out again, from there to the end of the loaded chapters.
final class ReadingLayoutManager: NSLayoutManager {
    /// Characters before this are drawn in `fadeColor`.
    var fadeEnd = 0
    var fadeColor: UIColor?
    var glow: NSRange?
    var glowColor: UIColor?
    private var fading: UIColor?

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let glow, let color = glowColor, let container = textContainers.first else { return }
        let glyphs = NSIntersectionRange(glyphRange(forCharacterRange: glow, actualCharacterRange: nil), glyphsToShow)
        guard glyphs.length > 0 else { return }
        color.setFill()
        enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                in: container) { rect, _ in
            UIRectFillUsingBlendMode(rect.offsetBy(dx: origin.x, dy: origin.y), .normal)
        }
    }

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        guard let color = fadeColor, fadeEnd > 0, let storage = textStorage else {
            super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
            return
        }
        let edge = fadeEnd >= storage.length ? numberOfGlyphs : glyphIndexForCharacter(at: fadeEnd)
        let faded = NSIntersectionRange(glyphsToShow, NSRange(location: 0, length: edge))
        if faded.length > 0 {
            fading = color
            super.drawGlyphs(forGlyphRange: faded, at: origin)
            fading = nil
        }
        let rest = NSIntersectionRange(glyphsToShow, NSRange(location: edge, length: max(0, numberOfGlyphs - edge)))
        if rest.length > 0 { super.drawGlyphs(forGlyphRange: rest, at: origin) }
    }

    override func showCGGlyphs(_ glyphs: UnsafePointer<CGGlyph>, positions: UnsafePointer<CGPoint>, count glyphCount: Int,
                               font: UIFont, textMatrix: CGAffineTransform, attributes: [NSAttributedString.Key: Any] = [:],
                               in context: CGContext) {
        guard let color = fading else {
            super.showCGGlyphs(glyphs, positions: positions, count: glyphCount, font: font, textMatrix: textMatrix, attributes: attributes, in: context)
            return
        }
        var faded = attributes
        faded[.foregroundColor] = color
        context.setFillColor(color.cgColor)
        super.showCGGlyphs(glyphs, positions: positions, count: glyphCount, font: font, textMatrix: textMatrix, attributes: faded, in: context)
    }
}

/// A place in the book: chapter and sentence.
struct BookPlace: Equatable {
    var ch: Int
    var s: Int
}

/// The book in one UITextView that scrolls from chapter to chapter. Only a
/// few chapters are laid out at a time: the next one is added when you're
/// within two screens of the end of what's loaded (the previous one, scrolling
/// back), and a chapter is dropped once it's three screens out of view.
/// Sentences are ranges that can be highlighted, faded, tapped and scrolled to
/// without laying the text out again.
struct BookTextView: UIViewRepresentable {
    let chapters: [TextChapter]
    let bookTitle: String
    let place: BookPlace
    let follow: Bool
    let fade: Bool
    let palette: ReaderPalette
    let font: ReaderFont
    let size: Double
    let rules: TextRules
    let jumpCount: Int
    let catchUp: Int
    let readMode: Bool
    /// Listening with only the play/pause button showing.
    let fullScreen: Bool
    /// A single tap on the page while listening.
    let onTap: () -> Void
    let onDoubleTap: (BookPlace) -> Void
    let onUserScroll: () -> Void
    let onVisibility: (Bool) -> Void
    /// In read mode, the sentence at the top of the page once scrolling stops.
    let onReadPosition: (BookPlace) -> Void

    static func bottomInset(_ readMode: Bool) -> CGFloat { readMode ? 110 : 240 }
    /// How much of the bottom of the screen the controls cover.
    var coveredBottom: CGFloat { readMode || fullScreen ? 100 : 230 }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextView {
        let tv = ReadingTextView.make()
        tv.isEditable = false
        tv.isSelectable = false
        tv.textContainerInset = UIEdgeInsets(top: 22, left: 20, bottom: Self.bottomInset(readMode), right: 20)
        tv.alwaysBounceVertical = true
        // Exact positions for the chapters loaded above and below (estimates would
        // make chapters load and drop over and over). Only a few chapters are
        // ever loaded, so laying them out in full is cheap.
        tv.layoutManager.allowsNonContiguousLayout = false
        tv.delegate = context.coordinator
        let double = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTapped(_:)))
        double.numberOfTapsRequired = 2
        let single = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        single.require(toFail: double)
        tv.addGestureRecognizer(double)
        tv.addGestureRecognizer(single)
        context.coordinator.textView = tv
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        let c = context.coordinator
        c.parent = self
        tv.backgroundColor = palette.paper
        if tv.textContainerInset.bottom != Self.bottomInset(readMode) {
            tv.textContainerInset.bottom = Self.bottomInset(readMode)
        }
        let key = "\(bookTitle)|\(chapters.count)|\(font.rawValue)|\(size)|\(palette.ink)|\(rules.filterEnabled)|\(String(describing: rules.filterRegex?.pattern))|\(fade)"
        if key != c.renderKey || c.segments.isEmpty {
            c.renderKey = key
            c.readMode = readMode
            c.lastJump = jumpCount
            c.lastCatchUp = catchUp
            c.lastCh = place.ch
            c.rebuild(around: place.ch)
            return
        }
        if c.readMode && !readMode {
            // Back to listening: stop any fling where it is and pick up from that page,
            // rather than catching up to where the place was before the scroll.
            tv.setContentOffset(tv.contentOffset, animated: false)
            // A settle that didn't move the place (audio had started) mustn't swallow the next jump.
            c.suppressScroll = false
            if let top = c.topPlace(), top != place {
                c.lastCatchUp = catchUp
                DispatchQueue.main.async { onReadPosition(top) }
            }
        }
        if c.readMode != readMode {
            // Read mode drops the highlight and the fading; redo every sentence.
            c.readMode = readMode
            c.highlight()
        } else if c.highlightedPlace != place { c.highlight() }
        if jumpCount != c.lastJump {
            c.lastJump = jumpCount
            // A jump to another chapter (from the contents, say) always goes there.
            let otherChapter = place.ch != c.lastCh
            if c.suppressScroll { c.suppressScroll = false } else if follow || otherChapter { c.scrollToCurrent(animated: false) }
        } else if catchUp != c.lastCatchUp {
            c.lastCatchUp = catchUp
            c.scrollToCurrent(animated: true)
        } else if follow, c.lastFollowed != place {
            c.scrollToCurrent(animated: true)
        }
        c.lastCh = place.ch
        c.reportVisibility()
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        /// One loaded chapter: where its text sits in the text view, and its
        /// sentences' place in `ranges`.
        struct Segment {
            var ch: Int
            var start: Int
            var length: Int
            var first: Int
            var count: Int
        }

        weak var textView: UITextView?
        var parent: BookTextView?
        var renderKey = ""
        var segments: [Segment] = []
        /// Every loaded sentence, in order, as a range of the text view's text.
        var ranges: [NSRange] = []
        /// Index into `ranges` of the place as last drawn (where it would be, if its chapter isn't loaded).
        var highlightedPlace: BookPlace?
        var lastFollowed: BookPlace?
        var lastJump = 0
        var lastCatchUp = 0
        var lastCh = 0
        var suppressScroll = false
        var lastVisible = true
        /// Set while our own animated scroll runs, so its end isn't taken as the reader moving.
        var ownScroll = false
        var readMode = false
        private var adjusting = false
        /// While the status bar's scroll to the top runs.
        private var systemScroll = false
        /// From a rebuild until it has scrolled to the place: the old scroll position means nothing.
        private var rebuilding = false

        // MARK: Chapters in and out

        /// Starts again with just the place's chapter; its neighbours are added once it's on screen.
        func rebuild(around ch: Int) {
            guard let tv = textView, let v = parent, v.chapters.indices.contains(ch) else { return }
            let (text, rel) = chapterText(ch, v)
            segments = [Segment(ch: ch, start: 0, length: text.length, first: 0, count: rel.count)]
            ranges = rel
            rebuilding = true
            tv.attributedText = text
            highlight()
            // Scroll once the text view has its size and the text is laid out.
            DispatchQueue.main.async { [weak self] in
                guard let self, let tv = self.textView, let v = self.parent else { return }
                self.rebuilding = false
                tv.layoutIfNeeded()
                tv.layoutManager.ensureLayout(for: tv.textContainer)
                // The place may have moved to another chapter since (a jump, the audio).
                guard self.segmentIndex(v.place.ch) != nil else { self.rebuild(around: v.place.ch); return }
                self.scrollToCurrent(animated: false)
                self.maintainWindow()
                // With its neighbours in, the place can sit where it belongs rather
                // than wherever the edge of a lone chapter allowed.
                self.scrollToCurrent(animated: false)
            }
        }

        /// Adds chapters near the edges of the page and drops the far-off ones.
        func maintainWindow() {
            guard !adjusting, !rebuilding, let tv = textView, let v = parent, !segments.isEmpty else { return }
            adjusting = true
            defer { adjusting = false }
            let screen = max(tv.bounds.height, 1)
            // Above the page only changes while the text is still, so the page doesn't jump mid-flick.
            let still = !tv.isDragging && !tv.isDecelerating && !ownScroll && !systemScroll
            for _ in 0..<6 {
                let top = tv.contentOffset.y + tv.adjustedContentInset.top
                let bottom = tv.contentOffset.y + tv.bounds.height
                let first = segments[0], last = segments[segments.count - 1]
                if last.ch + 1 < v.chapters.count, textBottom() - bottom < 2 * screen {
                    append(last.ch + 1, v)
                } else if still, first.ch > 0, top - y(ofChar: 0) < 2 * screen {
                    prepend(first.ch - 1, v)
                } else if still, segments.count > 1, y(ofChar: segments[1].start) < top - 3 * screen {
                    dropFirst()
                } else if segments.count > 1, y(ofChar: last.start) > bottom + 3 * screen {
                    dropLast()
                } else {
                    break
                }
            }
        }

        // Each edit notes where the page should be, then puts it there once the text
        // view has caught up: the text view moves the scroll position itself when its
        // text changes length, so its own position afterwards can't be trusted.

        private func append(_ ch: Int, _ v: BookTextView) {
            guard let tv = textView else { return }
            let keep = tv.contentOffset.y
            let (text, rel) = chapterText(ch, v)
            let start = tv.textStorage.length
            tv.textStorage.append(text)
            segments.append(Segment(ch: ch, start: start, length: text.length, first: ranges.count, count: rel.count))
            ranges += rel.map { NSRange(location: $0.location + start, length: $0.length) }
            redrawEverything()
            restore(keep)
        }

        private func prepend(_ ch: Int, _ v: BookTextView) {
            guard let tv = textView else { return }
            let keep = tv.contentOffset.y
            let (text, rel) = chapterText(ch, v)
            let before = y(ofChar: 0)
            tv.textStorage.insert(text, at: 0)
            for i in segments.indices {
                segments[i].start += text.length
                segments[i].first += rel.count
            }
            segments.insert(Segment(ch: ch, start: 0, length: text.length, first: 0, count: rel.count), at: 0)
            ranges = rel + ranges.map { NSRange(location: $0.location + text.length, length: $0.length) }
            redrawEverything()
            // The page moves down by however tall the new chapter is.
            restore(keep + y(ofChar: text.length) - before)
        }

        private func dropFirst() {
            guard let tv = textView else { return }
            let keep = tv.contentOffset.y
            let gone = segments.removeFirst()
            let cut = y(ofChar: gone.length)
            tv.textStorage.deleteCharacters(in: NSRange(location: 0, length: gone.length))
            for i in segments.indices {
                segments[i].start -= gone.length
                segments[i].first -= gone.count
            }
            ranges = ranges.dropFirst(gone.count).map { NSRange(location: $0.location - gone.length, length: $0.length) }
            redrawEverything()
            // …and up by however tall the dropped one was.
            restore(keep - (cut - y(ofChar: 0)))
        }

        private func dropLast() {
            guard let tv = textView else { return }
            let keep = tv.contentOffset.y
            let gone = segments.removeLast()
            tv.textStorage.deleteCharacters(in: NSRange(location: gone.start, length: gone.length))
            ranges.removeLast(gone.count)
            redrawEverything()
            restore(keep)
        }

        /// Lets the text view finish laying out an edit, then puts the page at `y`.
        private func restore(_ y: CGFloat) {
            guard let tv = textView else { return }
            tv.layoutIfNeeded()
            if abs(tv.contentOffset.y - y) > 0.5 { tv.contentOffset = CGPoint(x: tv.contentOffset.x, y: y) }
        }

        /// A chapter's text: the book and chapter titles, its paragraphs and,
        /// after the last chapter, the end of the book. `ranges` are its sentences.
        private func chapterText(_ ch: Int, _ v: BookTextView) -> (NSAttributedString, [NSRange]) {
            let chapter = v.chapters[ch]
            let p = v.palette
            let body = v.font.uiFont(size: v.size)
            let para = NSMutableParagraphStyle()
            para.lineHeightMultiple = 1.45
            para.paragraphSpacing = v.size * 0.8
            let out = NSMutableAttributedString()
            let kicker = NSMutableParagraphStyle()
            kicker.paragraphSpacing = 6
            kicker.paragraphSpacingBefore = v.size * 2.5   // the gap after the chapter before
            out.append(NSAttributedString(string: v.bookTitle.uppercased() + "\n", attributes: [
                .font: UIFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: p.inkSoft, .kern: 1.2, .paragraphStyle: kicker]))
            let titleStyle = NSMutableParagraphStyle()
            titleStyle.paragraphSpacing = v.size
            out.append(NSAttributedString(string: chapter.title + "\n", attributes: [
                .font: v.font.uiFont(size: v.size * 1.25, bold: true), .foregroundColor: p.ink, .paragraphStyle: titleStyle]))
            var ranges: [NSRange] = []
            for pIdx in chapter.paragraphStarts.indices {
                let paragraph = chapter.paragraphRange(pIdx)
                for sIdx in paragraph {
                    let text = TextPipeline.displayText(chapter.sentences[sIdx], v.rules)
                    let start = out.length
                    out.append(NSAttributedString(string: text, attributes: [.font: body, .foregroundColor: p.ink, .paragraphStyle: para]))
                    ranges.append(NSRange(location: start, length: out.length - start))
                    out.append(NSAttributedString(string: sIdx + 1 < paragraph.upperBound ? " " : "\n",
                                                  attributes: [.font: body, .paragraphStyle: para]))
                }
            }
            if ch == v.chapters.count - 1 {
                let end = NSMutableParagraphStyle()
                end.alignment = .center
                end.paragraphSpacingBefore = 20
                out.append(NSAttributedString(string: "End of the book", attributes: [
                    .font: UIFont.italicSystemFont(ofSize: 13), .foregroundColor: p.inkSoft, .paragraphStyle: end]))
            }
            return (out, ranges)
        }

        // MARK: Places and positions

        func segmentIndex(_ ch: Int) -> Int? { segments.firstIndex { $0.ch == ch } }

        /// The place's index in `ranges`, and whether its chapter is loaded. If it
        /// isn't, the index is where it would fall, so the fading still works.
        func index(of place: BookPlace) -> (Int, loaded: Bool) {
            if let i = segmentIndex(place.ch) {
                let seg = segments[i]
                return (seg.first + max(0, min(seg.count - 1, place.s)), true)
            }
            return (segments.filter { $0.ch < place.ch }.reduce(0) { $0 + $1.count }, false)
        }

        func place(at i: Int) -> BookPlace? {
            guard let seg = segments.first(where: { i >= $0.first && i < $0.first + $0.count }) else { return nil }
            return BookPlace(ch: seg.ch, s: i - seg.first)
        }

        /// Top of the line holding a character, in the text view's content coordinates.
        private func y(ofChar c: Int) -> CGFloat {
            guard let tv = textView, tv.textStorage.length > 0 else { return 0 }
            let lm = tv.layoutManager
            let g = lm.glyphIndexForCharacter(at: min(c, tv.textStorage.length - 1))
            return lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil).minY + tv.textContainerInset.top
        }

        /// Bottom of the loaded text, in content coordinates.
        private func textBottom() -> CGFloat {
            guard let tv = textView, tv.textStorage.length > 0 else { return 0 }
            let lm = tv.layoutManager
            let g = lm.glyphIndexForCharacter(at: tv.textStorage.length - 1)
            return lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil).maxY + tv.textContainerInset.top
        }

        func rect(_ i: Int) -> CGRect? {
            guard let tv = textView, ranges.indices.contains(i) else { return nil }
            let lm = tv.layoutManager
            let glyphs = lm.glyphRange(forCharacterRange: ranges[i], actualCharacterRange: nil)
            var r = lm.boundingRect(forGlyphRange: glyphs, in: tv.textContainer)
            r.origin.y += tv.textContainerInset.top
            return r
        }

        // MARK: Highlight and scrolling

        /// Moves the fading and the glow. They're drawn by the layout manager, so
        /// this only redraws the text between the old and new places.
        func highlight() {
            guard let tv = textView, let lm = tv.layoutManager as? ReadingLayoutManager, let v = parent, !ranges.isEmpty else { return }
            let length = tv.textStorage.length
            let (current, loaded) = index(of: v.place)
            let oldEnd = lm.fadeEnd, oldGlow = lm.glow
            let showing = !v.readMode
            lm.fadeColor = v.palette.inkSoft
            lm.glowColor = v.palette.glow
            lm.fadeEnd = showing && v.fade ? (current < ranges.count ? ranges[current].location : length) : 0
            lm.glow = showing && loaded ? ranges[current] : nil
            func redraw(_ r: NSRange?) {
                guard let r else { return }
                let clipped = NSIntersectionRange(r, NSRange(location: 0, length: length))
                if clipped.length > 0 { lm.invalidateDisplay(forCharacterRange: clipped) }
            }
            redraw(NSRange(location: min(oldEnd, lm.fadeEnd), length: abs(oldEnd - lm.fadeEnd)))
            redraw(oldGlow)
            redraw(lm.glow)
            highlightedPlace = v.place
        }

        /// After the text itself changes, everything is redrawn (no layout).
        private func redrawEverything() {
            guard let tv = textView else { return }
            highlight()
            tv.layoutManager.invalidateDisplay(forCharacterRange: NSRange(location: 0, length: tv.textStorage.length))
        }

        func scrollToCurrent(animated: Bool) {
            // A rebuild scrolls to the place itself once it's laid out.
            guard !rebuilding, let tv = textView, let v = parent else { return }
            let (i, loaded) = index(of: v.place)
            // Somewhere not loaded (far off, or dropped while scrolling away): start again there.
            guard loaded else { rebuild(around: v.place.ch); return }
            guard let r = rect(i) else { return }
            lastFollowed = v.place
            let maxY = max(0, tv.contentSize.height - tv.bounds.height + tv.adjustedContentInset.bottom)
            // Listening keeps the sentence a third of the way down; reading puts it at the top of the page.
            let target = v.readMode ? r.minY - 8 : r.minY - tv.bounds.height * 0.35
            let y = min(maxY, max(-tv.adjustedContentInset.top, target))
            // (A jump replaces any animation still running, which then never reports its end.)
            ownScroll = animated && abs(tv.contentOffset.y - y) > 0.5
            systemScroll = false
            tv.setContentOffset(CGPoint(x: 0, y: y), animated: animated)
            DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0.4 : 0.05)) {
                self.reportVisibility()
                self.maintainWindow()
            }
        }

        func reportVisibility() {
            guard let tv = textView, let v = parent else { return }
            let (i, loaded) = index(of: v.place)
            var visible = false
            if loaded, let r = rect(i) {
                let top = tv.contentOffset.y + tv.adjustedContentInset.top
                visible = r.minY > top + 20 && r.maxY < tv.contentOffset.y + tv.bounds.height - v.coveredBottom
            }
            if visible != lastVisible {
                lastVisible = visible
                // Often called from updateUIView, where a state change made directly is
                // dropped (and, with lastVisible already moved on, never retried): this is
                // why the sentence could read on below the screen with no way back to it.
                DispatchQueue.main.async { v.onVisibility(visible) }
            }
        }

        /// In read mode the place follows the page: the first sentence that
        /// starts on screen becomes where listening would pick up.
        func settleReadPosition() {
            guard let v = parent, v.readMode, let top = topPlace(), top != v.place else { return }
            suppressScroll = true
            v.onReadPosition(top)
        }

        /// The first sentence that ends below the top of the page.
        func topPlace() -> BookPlace? {
            guard let tv = textView, !ranges.isEmpty else { return nil }
            let top = tv.contentOffset.y + tv.adjustedContentInset.top + 8
            let pt = CGPoint(x: 1, y: top - tv.textContainerInset.top)
            let idx = tv.layoutManager.characterIndex(for: pt, in: tv.textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
            // The first sentence ending past the top of the page (a chapter's titles count as before its first).
            return place(at: ranges.firstIndex { NSMaxRange($0) > idx } ?? ranges.count - 1)
        }

        /// The sentence under a tap, if any.
        private func sentence(at g: UITapGestureRecognizer) -> BookPlace? {
            guard let tv = textView, parent?.readMode != true else { return nil }
            var pt = g.location(in: tv)
            pt.x -= tv.textContainerInset.left
            pt.y -= tv.textContainerInset.top
            let idx = tv.layoutManager.characterIndex(for: pt, in: tv.textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
            return ranges.firstIndex { NSLocationInRange(idx, $0) || idx == NSMaxRange($0) }.flatMap(place(at:))
        }

        /// One tap, while listening, toggles full screen.
        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let v = parent, !v.readMode else { return }
            v.onTap()
        }

        /// Two taps move there and start reading.
        @objc func doubleTapped(_ g: UITapGestureRecognizer) {
            guard let v = parent, let s = sentence(at: g) else { return }
            suppressScroll = true
            v.onDoubleTap(s)
        }

        // MARK: Scroll view

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            ownScroll = false
            systemScroll = false
            parent?.onUserScroll()
        }
        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !adjusting else { return }
            reportVisibility()
            maintainWindow()
        }
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { scrollStopped() }
        }
        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { scrollStopped() }
        // Tapping the status bar, and VoiceOver's page scrolls.
        func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
            systemScroll = true
            return true
        }
        func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
            systemScroll = false
            scrollStopped()
        }
        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            if ownScroll { ownScroll = false; maintainWindow() } else { scrollStopped() }
        }

        private func scrollStopped() {
            maintainWindow()
            settleReadPosition()
        }
    }
}
