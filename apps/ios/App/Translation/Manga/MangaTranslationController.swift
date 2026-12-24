import CoreImage
import Foundation
import MangaCore
import Observation
import SwiftUI
import TranslationCore
import TranslationRuntime
import UIKit

/// Translate chapter in the manga reader: for the page on screen and a few ahead, reads the text (Vision), groups it
/// into
/// balloons in reading order (the core), translates with the neighbouring balloons as context, covers the original
/// and letters the translation, and keeps the OCR result on disk so Retranslate does not read the page again. Few
/// decoded pages are held: translated pictures further than a few pages from the reader are dropped and made again
/// from the disk results when needed.
@MainActor
@Observable
final class MangaTranslationController {
    enum Banner: Equatable {
        case none
        case working(page: Int)
        case failed(upToPage: Int?, message: String)
    }

    var enabled = false
    /// The Original / Translated toggle.
    var showTranslated = true
    var banner: Banner = .none
    var openSheet = false

    @ObservationIgnored private weak var model: ReaderModel?
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var wholeChapter = false
    @ObservationIgnored private var forced: Set<String> = []
    @ObservationIgnored private var current: ReaderPage?
    @ObservationIgnored private var failedPages: Set<String> = []
    @ObservationIgnored private let heldPictures = 4
    @ObservationIgnored private var debugStarted = false
    @ObservationIgnored private var debugSheetOpened = false

    // MARK: Control

    func start(wholeChapter: Bool) {
        enabled = true
        showTranslated = true
        self.wholeChapter = wholeChapter
        failedPages = []
        banner = .none
        apply(showing: true)
        kick()
    }

    func stop() {
        enabled = false
        worker?.cancel()
        worker = nil
        banner = .none
        for page in chapterPages() {
            page.translatedImage = nil
            page.blurredImage = nil
            page.translationState = .none
        }
    }

    func setShowTranslated(_ on: Bool) {
        showTranslated = on
        TranslationPreferences.shared.mangaShowOriginal = !on
        apply(showing: on)
    }

    private func apply(showing: Bool) {
        for page in model.map({ allPages($0) }) ?? [] {
            page.showsTranslation = showing
        }
    }

    func retranslate(page: ReaderPage) {
        guard enabled else { return }
        forced.insert(page.id)
        failedPages.remove(page.id)
        page.translatedImage = nil
        page.translationState = .pending
        kick()
    }

    func retranslateChapter() {
        guard enabled else { return }
        for page in chapterPages() {
            forced.insert(page.id)
            page.translatedImage = nil
            page.translationState = .pending
        }
        failedPages = []
        wholeChapter = true
        kick()
    }

    func retry() {
        failedPages = []
        banner = .none
        kick()
    }

    func pageShown(_ page: ReaderPage, in model: ReaderModel) {
        self.model = model
        current = page
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-uitest-translate-sheet"), !debugSheetOpened {
                debugSheetOpened = true
                openSheet = true
            }
            if !enabled, !debugStarted,
               arguments.contains("-uitest-translate-manga") || arguments.contains("-uitest-translate-manga-chapter") {
                debugStarted = true
                start(wholeChapter: arguments.contains("-uitest-translate-manga-chapter"))
                if arguments.contains("-uitest-translate-script") {
                    Task { await debugScript() }
                }
            }
        #endif
        guard enabled else { return }
        page.showsTranslation = showTranslated
        kick()
    }

    #if DEBUG
        /// Simulator check: 25 s after the start show the originals, at 40 s the translation again, at 55 s
        /// retranslate.
        private func debugScript() async {
            try? await Task.sleep(for: .seconds(25))
            setShowTranslated(false)
            try? await Task.sleep(for: .seconds(15))
            setShowTranslated(true)
            try? await Task.sleep(for: .seconds(15))
            if let current {
                retranslate(page: current)
            }
        }
    #endif

    // MARK: Pages

    private func allPages(_ model: ReaderModel) -> [ReaderPage] {
        model.items.compactMap {
            if case let .page(p) = $0 {
                p
            } else {
                nil
            }
        }
    }

    private func chapterPages() -> [ReaderPage] {
        guard let model, let current else { return [] }
        return allPages(model).filter { $0.chapterID == current.chapterID }
    }

    /// The pages to work on now, in order: the page on screen, then ahead (all the chapter when asked).
    private func wanted() -> [ReaderPage] {
        let pages = chapterPages()
        guard let current, let at = pages.firstIndex(where: { $0.id == current.id }) else { return [] }
        let ahead = TranslationPreferences.shared.mangaAhead
        return wholeChapter ? Array(pages[at...]) + Array(pages[..<at]) : Array(pages[at ..< min(
            pages.count,
            at + 1 + ahead
        )])
    }

    private func kick() {
        guard enabled, worker == nil else { return }
        worker = Task { [weak self] in
            await self?.work()
            self?.worker = nil
        }
    }

    private func work() async {
        let prefs = TranslationPreferences.shared
        let translator: Translator
        switch TranslationService.shared.translator(prefs) {
        case let .success(t): translator = t
        case let .failure(e):
            banner = .failed(upToPage: nil, message: TranslationService.sentence(e))
            return
        }
        while enabled, !Task.isCancelled {
            let list = wanted()
            for page in list
                where prefs.mangaBlur && page.translationState == .none && page.state == .ready && page
                .blurredImage == nil {
                page.translationState = .pending
                page.blurredImage = Self.blurred(page.image)
            }
            guard let page = list.first(where: { needsWork($0) }) else { break }
            banner = .working(page: page.index + 1)
            let ok = await translate(page, translator: translator, prefs: prefs)
            if !ok {
                failedPages.insert(page.id)
                if case let .failed(message) = page.translationState {
                    banner = .failed(upToPage: page.index > 0 ? page.index : nil, message: message)
                }
                return
            }
            evict()
        }
        if enabled {
            banner = .none
        }
    }

    private func needsWork(_ page: ReaderPage) -> Bool {
        if failedPages.contains(page.id) {
            return false
        }
        switch page.translationState {
        case .translated, .noText: return forced.contains(page.id)
        case .none, .pending, .failed: return true
        }
    }

    /// Drops translated pictures far from the reader (a few are kept); they are made again from disk results.
    private func evict() {
        guard let current else { return }
        let pages = chapterPages()
        guard let at = pages.firstIndex(where: { $0.id == current.id }) else { return }
        for (i, page) in pages.enumerated() where abs(i - at) > heldPictures {
            if page.translatedImage != nil {
                page.translatedImage = nil
                page.translationState = .none
            }
            page.blurredImage = nil
        }
    }

    // MARK: One page

    private func waitReady(_ page: ReaderPage) async -> Bool {
        for _ in 0 ..< 80 {
            if page.state == .ready, page.image != nil {
                return true
            }
            if case .failed = page.state {
                return false
            }
            if Task.isCancelled || !enabled {
                return false
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    private var readingMode: TranslationReadingMode {
        switch model?.readingMode ?? .rightToLeft {
        case .rightToLeft, .default: .manga
        case .leftToRight, .vertical: .comic
        case .webtoon, .continuousVertical: .webtoon
        }
    }

    private func letterStyle(_ prefs: TranslationPreferences) -> MangaLetterStyle {
        MangaLetterStyle(
            font: prefs.mangaFont,
            textCase: prefs.mangaTextCase,
            maxSize: prefs.mangaSize,
            bold: true,
            colors: prefs.mangaColors
        )
    }

    /// OCR (or its stored result), balloons, translation, lettering. `false` leaves the page failed.
    func translate(_ page: ReaderPage, translator: Translator, prefs: TranslationPreferences) async -> Bool {
        page.translationState = .pending
        guard await waitReady(page), let shown = page.image else {
            page.translationState = .failed("The page didn't load.")
            return false
        }
        #if DEBUG
            if ProcessInfo.processInfo.arguments
                .contains("-uitest-translate-slow") {
                try? await Task.sleep(for: .seconds(8))
            }
        #endif
        let from = prefs.source
        let to = prefs.target
        let cache = TranslationService.shared.cache
        let ocrKey = TranslationCache.key(
            text: "ocr2:\(page.id):\(prefs.mangaOCR)",
            source: from,
            target: "",
            engine: "vision",
            model: ""
        )
        var lines: [TranslationOCRLine]
        if let data = cache.getData(ocrKey), let stored = Self.decodeLines(data) {
            lines = stored
        } else {
            guard let full = await page.fullImage(from: model?.source), let cg = full.cgImage else {
                page.translationState = .failed("The page couldn't be read.")
                return false
            }
            lines = await MangaOCR.recognize(cg, source: from, quality: prefs.mangaOCR)
            if !lines.isEmpty, let data = Self.encodeLines(lines) {
                cache.setData(ocrKey, data)
            }
        }
        let size = CGSize(width: shown.cgImage?.width ?? 1, height: shown.cgImage?.height ?? 1)
        var balloons = TranslationManga.balloons(
            TranslationPage(width: Double(size.width), height: Double(size.height), lines: lines),
            mode: readingMode, minConfidence: prefs.mangaMinConfidence
        )
        var regions: [Int: MangaLettering.Region] = [:]
        if let pageImage = shown.cgImage {
            (balloons, regions) = await Self.blocks(
                balloons, lines: lines, page: pageImage, mode: readingMode, minConfidence: prefs.mangaMinConfidence
            )
        }
        #if DEBUG
            Self.log(lines, regions: regions, balloons: balloons, size: size)
        #endif
        guard !balloons.isEmpty else {
            page.blurredImage = nil
            page.translationState = .noText
            return true
        }
        let segments = balloons.map { TranslationSegments.protect($0.text, format: .plain) }
        let outcome = await translator.translate(
            texts: segments.map(\.text), source: from, target: to, kind: .manga,
            bypassCache: forced.contains(page.id)
        )
        if Task.isCancelled {
            return false
        }
        guard outcome.isComplete else {
            // A page is never half lettered: the failure leaves it as it was, with the banner saying where it stopped.
            page.translationState = .failed(outcome.failure.map(TranslationService.sentence) ?? "Stopped.")
            return false
        }
        var items: [MangaLettering.Item] = []
        let thicknesses = lines.map { min($0.w * Double(size.width), $0.h * Double(size.height)) }.sorted()
        let usual = thicknesses.isEmpty ? 0 : CGFloat(thicknesses[thicknesses.count / 2])
        for (k, balloon) in balloons.enumerated() {
            let translated = outcome.texts[k] ?? segments[k].text
            let text = TranslationSegments.restore(segments[k], translated: translated, format: .plain)
            let originals = balloon.lines.compactMap { lines.indices.contains($0) ? lines[$0] : nil }
            let letters = originals.flatMap(\.text.unicodeScalars).filter { CharacterSet.letters.contains($0) }
            let capitals = letters.filter { CharacterSet.uppercaseLetters.contains($0) }.count
            items.append(.init(
                rect: CGRect(x: balloon.x, y: balloon.y, width: balloon.w, height: balloon.h),
                text: text,
                lines: originals.map { CGRect(x: $0.x, y: $0.y, width: $0.w, height: $0.h) },
                upper: letters.count >= 3 && Double(capitals) / Double(letters.count) > 0.8,
                usualThickness: usual,
                skipEffects: prefs.mangaMinConfidence > 0,
                caption: Self.caption(of: balloon, regions: regions, size: size),
                others: lines.enumerated().filter { !balloon.lines.contains($0.offset) }
                    .map { CGRect(x: $0.element.x, y: $0.element.y, width: $0.element.w, height: $0.element.h) }
            ))
        }
        let style = letterStyle(prefs)
        let rendered = await Task.detached(priority: .userInitiated) {
            MangaLettering.render(shown, items: items, style: style)
        }.value
        #if DEBUG
            Self.dump(rendered, page: page.index + 1)
        #endif
        forced.remove(page.id)
        page.blurredImage = nil
        page.translatedImage = rendered
        page.showsTranslation = showTranslated
        page.translationState = .translated
        return true
    }

    // MARK: Helpers

    /// The screentone caption box a block sits in, normalised: the union of its lines' boxes.
    private static func caption(
        of balloon: TranslationBalloon, regions: [Int: MangaLettering.Region], size: CGSize
    ) -> CGRect? {
        let boxes = balloon.lines.compactMap { regions[$0] }.filter(\.caption).map(\.rect)
        guard let first = boxes.first else { return nil }
        let r = boxes.reduce(first) { $0.union($1) }
        return CGRect(
            x: r.minX / size.width, y: r.minY / size.height, width: r.width / size.width, height: r.height / size.height
        )
    }

    #if DEBUG
        /// Simulator check (`-uitest-translate-log`): the OCR lines with their regions and the blocks, in page pixels.
        private static func log(
            _ lines: [TranslationOCRLine], regions: [Int: MangaLettering.Region], balloons: [TranslationBalloon],
            size: CGSize
        ) {
            guard ProcessInfo.processInfo.arguments.contains("-uitest-translate-log") else { return }
            let (pw, ph) = (Double(size.width), Double(size.height))
            for (i, l) in lines.enumerated() {
                let region = regions[i].map { reg in
                    let r = reg.rect.integral
                    return "\(reg.caption ? "box" : "balloon") \(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))"
                } ?? "-"
                NSLog(
                    "TROCR %.2f [%.0f,%.0f,%.0f,%.0f] %@ | %@",
                    l.confidence, l.x * pw, l.y * ph, l.w * pw, l.h * ph, l.text, region
                )
            }
            for b in balloons {
                NSLog("TRBAL [%.0f,%.0f,%.0f,%.0f] %@", b.x * pw, b.y * ph, b.w * pw, b.h * ph, b.text)
            }
        }
    #endif

    #if DEBUG
        /// Simulator check (`-uitest-translate-dump`): every lettered page as a PNG in Caches/translated.
        private static func dump(_ image: UIImage, page: Int) {
            guard ProcessInfo.processInfo.arguments.contains("-uitest-translate-dump"),
                  let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
                      .appendingPathComponent("translated", isDirectory: true) else { return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? image.pngData()?.write(to: folder.appendingPathComponent("page-\(page).png"))
        }
    #endif

    /// Each line's region (caption box or closed balloon), then the balloons split per balloon (items 13, 13b) and
    /// joined per caption (item 18): one block per balloon or caption, translated and lettered as one paragraph.
    private static func blocks(
        _ balloons: [TranslationBalloon], lines: [TranslationOCRLine], page: CGImage, mode: TranslationReadingMode,
        minConfidence: Double
    ) async -> ([TranslationBalloon], [Int: MangaLettering.Region]) {
        let regions = await Task.detached(priority: .userInitiated) {
            MangaLettering.lineRegions(lines, page: page, minConfidence: minConfidence)
        }.value
        // Splitting and joining go by closed balloons only: caption boxes are found too rarely on real scans to
        // keep lines apart (or together).
        let enclosing = regions.filter { !$0.value.caption }
        let split = MangaLettering.splitByBalloon(
            balloons, lines: lines, page: page, mode: mode, minConfidence: minConfidence, regions: enclosing
        )
        let w = CGFloat(page.width), h = CGFloat(page.height)
        let merged = TranslationManga.mergeBlocks(
            split,
            page: TranslationPage(width: Double(w), height: Double(h), lines: lines),
            regions: enclosing.mapValues {
                TranslationBox(x: $0.rect.minX / w, y: $0.rect.minY / h, w: $0.rect.width / w, h: $0.rect.height / h)
            },
            mode: mode
        )
        return (merged, regions)
    }

    static func blurred(_ image: UIImage?) -> UIImage? {
        guard let cg = image?.cgImage else { return nil }
        let ci = CIImage(cgImage: cg)
        let scale = max(1, CGFloat(cg.width) / 160)
        let small = ci.transformed(by: CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
        guard let blur = CIFilter(name: "CIGaussianBlur") else { return nil }
        blur.setValue(small.clampedToExtent(), forKey: kCIInputImageKey)
        blur.setValue(4, forKey: kCIInputRadiusKey)
        guard let out = blur.outputImage?.cropped(to: small.extent).transformed(by: CGAffineTransform(
            scaleX: scale,
            y: scale
        )) else { return nil }
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let result = context.createCGImage(out, from: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        else { return nil }
        return UIImage(cgImage: result)
    }

    static func encodeLines(_ lines: [TranslationOCRLine]) -> Data? {
        var rows: [[Any]] = []
        for l in lines {
            rows.append([l.x, l.y, l.w, l.h, l.confidence, l.text])
        }
        return try? JSONSerialization.data(withJSONObject: rows)
    }

    static func decodeLines(_ data: Data) -> [TranslationOCRLine]? {
        guard let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[Any]] else { return nil }
        return rows.compactMap { r in
            guard r.count == 6, let x = r[0] as? Double, let y = r[1] as? Double, let w = r[2] as? Double,
                  let h = r[3] as? Double, let c = r[4] as? Double, let t = r[5] as? String else { return nil }
            return TranslationOCRLine(x: x, y: y, w: w, h: h, text: t, confidence: c)
        }
    }
}

/// Translate chapter's sheet in the reader.
struct MangaTranslateSheet: View {
    let controller: MangaTranslationController
    @Environment(\.dismiss) private var dismiss
    @Bindable private var prefs = TranslationPreferences.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TranslationOptionsCard(prefs: prefs)
                    NavigationLink {
                        MangaSettingsView(prefs: prefs)
                    } label: {
                        HStack(spacing: 12) {
                            MangaLetteringPreview(style: MangaLetteringChoices.style(prefs))
                                .frame(width: 72)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Lettering").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                Text(MangaLetteringChoices.summary(prefs)).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .background(
                            Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("translate.lettering")
                    HStack(spacing: 10) {
                        Button {
                            controller.start(wholeChapter: false)
                            dismiss()
                        } label: {
                            Text("This page")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(Color.accentColor, in: Capsule())
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("translate.start")
                        Button {
                            controller.start(wholeChapter: true)
                            dismiss()
                        } label: {
                            Text("Whole chapter")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                                .foregroundStyle(.primary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("translate.chapter")
                    }
                }
                .padding(16)
            }
            .navigationTitle("Translate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
        }
        .appleTranslationHost()
        .presentationDetents([.large])
    }
}

/// The banner over the reader while pages translate, with Retry when one failed.
struct MangaTranslationBanner: View {
    let controller: MangaTranslationController

    var body: some View {
        switch controller.banner {
        case .none:
            EmptyView()
        case let .working(page):
            pill {
                ProgressView().controlSize(.small)
                Text("Translating page \(page)…").font(.footnote)
            }
        case let .failed(upTo, message):
            pill {
                VStack(alignment: .leading, spacing: 2) {
                    Text(upTo.map { "Translated up to page \($0)" } ?? "Not translated")
                        .font(.footnote.weight(.semibold))
                    Text(message).font(.caption).opacity(0.8).lineLimit(2)
                }
                Button("Retry") { controller.retry() }.font(.footnote.weight(.semibold))
                Button("Stop") { controller.stop() }.font(.footnote)
            }
        }
    }

    private func pill(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 10, content: content)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
    }
}
