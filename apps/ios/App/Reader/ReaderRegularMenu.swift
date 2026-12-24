import MangaCore
import SwiftUI

extension ReaderView {
    /// The menu: floating bars on dark frosted glass, so the controls read on white and black
    /// pages alike, with J2K's controls (chapter buttons, page slider, reading mode, settings).
    var menu: some View {
        let placement = preferences.readerSliderPlacement
        let visibility = ReaderSettings.shared.visibility(pageNumber: preferences.showPageNumber)
        let showsSlider = visibility.shows(.pageSlider, in: .regular, pageCount: model.currentPageCount)
        let showsChapters = visibility.shows(.chapterButtons, in: .regular)
        let hasSlider = showsSlider || showsChapters
        return VStack(spacing: 0) {
            topBar
            Spacer()
            if placement.isVertical, hasSlider {
                HStack {
                    if placement == .right {
                        Spacer()
                    }
                    sideSlider
                    if placement == .left {
                        Spacer()
                    }
                }
                .padding(.horizontal, 10)
                Spacer()
            }
            VStack(spacing: 14) {
                if !placement.isVertical, hasSlider {
                    bottomSlider
                }
                // Every caption on one line; when they do not fit, each icon keeps a small caption,
                // and only huge text sizes drop to bare icons.
                ViewThatFits(in: .horizontal) {
                    bottomButtons(.labels)
                    bottomButtons(.captions)
                    bottomButtons(.icons)
                }
            }
            .padding(14)
            .readerBar()
            // J2K's reader sheet: swiping the bottom bar up opens the quick settings.
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                if drag.translation.height < -40, abs(drag.translation.height) > abs(drag.translation.width) {
                    openQuickSettings()
                }
            })
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
        }
        .foregroundStyle(.white)
        .tint(palette.primary)
        .environment(\.colorScheme, .dark)
        .overlayPreferenceValue(ReaderTipAnchorKey.self) { barTipOverlay($0) }
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
    }
}

extension ReaderView {
    /// Whether the one-time Translate tip may show (UI tests only with `-uitest-reader-tip`).
    var barTipAllowed: Bool {
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-uitest-reset") || arguments.contains("-uitest-strip-seed") {
                return arguments.contains("-uitest-reader-tip")
            }
        #endif
        return true
    }

    /// The tip pointing at the Translate button of whichever layout is showing.
    @ViewBuilder func barTipOverlay(_ anchor: Anchor<CGRect>?) -> some View {
        if let anchor, menuVisible, !ReaderSettings.shared.barTipSeen, barTipAllowed {
            GeometryReader { proxy in
                ZStack {
                    // Anywhere else dismisses it.
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { ReaderSettings.shared.barTipSeen = true }
                        .accessibilityHidden(true)
                    ReaderBarTip(anchor: proxy[anchor], size: proxy.size) {
                        ReaderSettings.shared.barTipSeen = true
                        settingsTab = .interface
                        showingSettings = true
                    } dismiss: {
                        ReaderSettings.shared.barTipSeen = true
                    }
                }
            }
            .transition(.opacity)
        }
    }
}

extension ReaderView {
    /// The bottom bar's row of buttons, equally spaced, with the captions of the tier: the
    /// buttons the reader chose in Settings, then the web button (if on) and Settings.
    func bottomButtons(_ tier: ReaderBarTier) -> some View {
        let chosen = ReaderSettings.shared.barButtons
        var items: [AnyView] = chosen.map { AnyView(barItem($0, tier)) }
        if preferences.readerShowWebButton, let chapter = model.currentChapter,
           let url = model.webURL(for: chapter, app: app) {
            let at = chosen.firstIndex(of: .translate).map { $0 + 1 } ?? items.count
            items.insert(
                AnyView(barControl("globe", "Open in WebView", caption: "Web", tier) { navigate(.webView(url)) }),
                at: at
            )
        }
        items.append(AnyView(
            Button { showingSettings = true } label: {
                ReaderControlLabel(systemImage: "gearshape.fill", title: "Settings", tier: tier)
            }
        ))
        return HStack {
            ForEach(items.indices, id: \.self) { index in
                if index > 0 {
                    Spacer()
                }
                items[index]
            }
        }
    }

    @ViewBuilder private func barItem(_ button: ReaderBarButton, _ tier: ReaderBarTier) -> some View {
        switch button {
        case .readingMode:
            Menu {
                ForEach(ReadingMode.allCases.filter { $0 != .default }) { mode in
                    Button(mode.title, systemImage: mode.systemImage) {
                        Task {
                            await model.setReadingMode(mode, app: app, preferences: preferences)
                            position = model.items.first { $0.id == position }?.id ?? position
                        }
                    }
                }
            } label: {
                ReaderControlLabel(
                    systemImage: model.readingMode.systemImage,
                    title: model.readingMode.title,
                    caption: model.readingMode.shortTitle,
                    tier: tier
                )
            }
            .accessibilityLabel("Reading mode")
            .accessibilityValue(model.readingMode.title)
        case .translate:
            translateMenu(tier: tier)
        case .autoScroll:
            barControl(
                autoScroll.isRunning ? "pause.fill" : "play.fill",
                autoScroll.isRunning ? "Pause auto-scroll" : "Auto-scroll",
                caption: autoScroll.isRunning ? "Pause" : "Auto-scroll",
                tier
            ) { toggleAutoScroll() }
        case .quickSettings:
            barControl("slider.horizontal.3", "Quick settings", caption: "Page", tier) { openQuickSettings() }
        }
    }

    /// A button that is a round icon with the full captions, and an icon with a caption under it
    /// in the narrow tier.
    @ViewBuilder private func barControl(
        _ image: String,
        _ title: String,
        caption: String,
        _ tier: ReaderBarTier,
        action: @escaping () -> Void
    ) -> some View {
        if tier == .captions {
            Button(action: action) {
                ReaderControlLabel(systemImage: image, title: title, caption: caption, tier: tier)
            }
            .buttonStyle(.plain)
        } else {
            ReaderControl(systemImage: image, label: title, action: action)
        }
    }
}

extension ReaderView {
    /// Translate chapter: opens the sheet, or once on, the Original / Translated toggle and Retranslate.
    @ViewBuilder func translateMenu(tier: ReaderBarTier = .labels) -> some View {
        let translation = model.translation
        if translation.enabled {
            Menu {
                translateMenuItems
            } label: {
                // Always "Translate"; the active state is the filled icon in the accent colour.
                ReaderControlLabel(
                    systemImage: "character.bubble.fill",
                    title: "Translate",
                    highlighted: translation.showTranslated,
                    tier: tier
                )
                .anchorPreference(key: ReaderTipAnchorKey.self, value: .bounds) { $0 }
            }
            .accessibilityLabel("Translate")
            .accessibilityValue(translation.showTranslated ? "Translated" : "Original")
            .accessibilityIdentifier("reader.translate")
        } else {
            Button { translation.openSheet = true } label: {
                ReaderControlLabel(systemImage: "character.bubble", title: "Translate", tier: tier)
                    .anchorPreference(key: ReaderTipAnchorKey.self, value: .bounds) { $0 }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("reader.translate")
        }
    }
}

extension ReaderView {
    /// The entries of the translate menu, shared by the regular and the Minimal bar.
    @ViewBuilder var translateMenuItems: some View {
        let translation = model.translation
        Button(translation.showTranslated ? "Show original" : "Show translated", systemImage: "character.bubble") {
            translation.setShowTranslated(!translation.showTranslated)
        }
        if let page = model.items.compactMap({ item -> ReaderPage? in
            if case let .page(p) = item, p.index == model.currentPageIndex,
               p.chapterID == model.currentChapter?.id {
                p
            } else {
                nil
            }
        }).first {
            Button("Retranslate page", systemImage: "arrow.clockwise") { translation.retranslate(page: page) }
        }
        Button("Retranslate chapter", systemImage: "arrow.clockwise.circle") { translation.retranslateChapter() }
        Button("Translation settings", systemImage: "slider.horizontal.3") { translation.openSheet = true }
        Button("Stop translating", systemImage: "xmark.circle", role: .destructive) { translation.stop() }
    }
}
