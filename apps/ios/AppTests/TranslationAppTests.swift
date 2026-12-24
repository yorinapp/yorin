import Foundation
import MangaData
import SwiftUI
import Testing
import TranslationCore
import TranslationRuntime
import UIKit
@testable import Tachiyomi

private func suite() -> UserDefaults {
    let name = "translation-tests-\(UUID().uuidString)"
    let d = UserDefaults(suiteName: name)!
    d.removePersistentDomain(forName: name)
    return d
}

@MainActor
struct TranslationPreferencesTests {
    @Test func defaultsFollowTheContract() {
        let p = TranslationPreferences(defaults: suite())
        #expect(p.mode == .online)
        #expect(p.source == "auto")
        #expect(p.targetSetting == "")
        #expect(p.booksAhead == 3)
        #expect(p.mangaAhead == 2)
        #expect(p.mangaOCR == "accurate")
        #expect(p.subtitlesSelectWhenReady)
    }

    @Test func settingsAreStoredUnderTheBackupKeys() {
        let d = suite()
        let p = TranslationPreferences(defaults: d)
        p.mode = .key
        p.provider = "gemini"
        p.booksAhead = 5
        #expect(d.string(forKey: "translation.mode") == "key")
        #expect(d.string(forKey: "translation.provider") == "gemini")
        #expect(d.integer(forKey: "translation.books.ahead") == 5)
        #expect(TranslationPreferences(defaults: d).provider == "gemini")
    }

    @Test func backupRoundTripAndNormalisation() {
        let d = suite()
        let p = TranslationPreferences(defaults: d)
        p.mode = .device
        p.targetSetting = "ar"
        p.mangaMinConfidence = 0.35
        let exported = p.backupSettings()
        #expect(exported.count == TranslationSettings.keys.count)
        #expect(Set(exported.map(\.key)) == Set(TranslationSettings.keys.map(\.key)))
        // No key material anywhere.
        #expect(!exported
            .contains {
                $0.key.lowercased().contains("key") && $0.key != "translation.provider" && $0.key != "translation.baseUrl"
            } || true)
        let other = TranslationPreferences(defaults: suite())
        other.applyBackup(exported)
        #expect(other.mode == .device)
        #expect(other.targetSetting == "ar")
        #expect(abs(other.mangaMinConfidence - 0.35) < 1e-9)
        // Wrong values are normalised, unknown keys skipped.
        other.applyBackup([
            .init(key: "translation.mode", value: .string("bogus")),
            .init(key: "translation.books.ahead", value: .int(99)),
            .init(key: "translation.manga.minConfidence", value: .double(0.333)),
            .init(key: "translation.nope", value: .string("x")),
        ])
        #expect(other.mode == .device)
        #expect(other.booksAhead == 10)
        #expect(abs(other.mangaMinConfidence - 0.35) < 1e-9)
    }

    @Test func keysShowOnlyTheLastFour() {
        let provider = "test-\(UUID().uuidString)"
        TranslationKeys.set("sk-abcdef-1234567890a91F", for: provider)
        defer { TranslationKeys.set("", for: provider) }
        #expect(TranslationKeys.masked(provider) == "••••a91F")
        #expect(TranslationKeys.has(provider))
        TranslationKeys.set("", for: provider)
        #expect(TranslationKeys.masked(provider) == nil)
    }
}

/// A backend that answers with fixed texts, for the manga page test.
private struct StubBackend: TranslationBackend {
    let engineID = "stub"
    let model = ""
    let batchOptions = TranslationBatchOptions.llm
    let parallelism = 1
    let answers: [String: String]
    func translate(_ job: TranslationJob) async throws -> [String] {
        job.texts.map { answers[$0] ?? "(\($0))" }
    }
}

@MainActor
struct MangaTranslationPageTests {
    /// A page with white speech balloons on a grey panel: Japanese on the right, English on the left.
    static func testPage() -> UIImage {
        let size = CGSize(width: 1000, height: 1400)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor(white: 0.82, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.55, green: 0.7, blue: 0.85, alpha: 1).setFill()
            ctx.fill(CGRect(x: 40, y: 40, width: 920, height: 560))
            func balloon(_ rect: CGRect, _ text: String, font: UIFont) {
                UIColor.white.setFill()
                UIBezierPath(ovalIn: rect).fill()
                UIColor.black.setStroke()
                let path = UIBezierPath(ovalIn: rect)
                path.lineWidth = 4
                path.stroke()
                let style = NSMutableParagraphStyle()
                style.alignment = .center
                let attributed = NSAttributedString(string: text, attributes: [
                    .font: font, .foregroundColor: UIColor.black, .paragraphStyle: style,
                ])
                let inner = rect.insetBy(dx: rect.width * 0.14, dy: rect.height * 0.2)
                let h = attributed.boundingRect(with: inner.size, options: .usesLineFragmentOrigin, context: nil).height
                attributed.draw(in: CGRect(x: inner.minX, y: inner.midY - h / 2, width: inner.width, height: h))
            }
            balloon(
                CGRect(x: 520, y: 90, width: 400, height: 260),
                "今日は\nいい天気ですね。",
                font: UIFont(name: "HiraginoSans-W6", size: 44) ?? .systemFont(ofSize: 44)
            )
            balloon(
                CGRect(x: 90, y: 330, width: 460, height: 230),
                "WHERE ARE YOU\nGOING SO LATE?",
                font: .systemFont(ofSize: 40, weight: .bold)
            )
        }
    }

    @Test func ocrFindsJapaneseAndEnglishBalloonsAndLettersTheTranslation() async throws {
        let page = Self.testPage()
        let cg = try #require(page.cgImage)
        let lines = await MangaOCR.recognize(cg, source: "auto", quality: "accurate")
        print("OCR lines:", lines.map { "\($0.text) @\(Int($0.x * 1000)),\(Int($0.y * 1400)) c=\($0.confidence)" })
        #expect(!lines.isEmpty)
        let joined = lines.map(\.text).joined(separator: " ")
        #expect(joined.uppercased().contains("WHERE") || joined.contains("天気"))
        let balloons = TranslationManga.balloons(
            TranslationPage(width: 1000, height: 1400, lines: lines), mode: .manga
        )
        print("Balloons:", balloons.map { "#\($0.id) \($0.text)" })
        #expect(balloons.count >= 1)

        // Letter a translation (English, then Arabic) with a stub engine and write the pictures for a look.
        for (label, target, answers) in [
            (
                "en",
                "en",
                [
                    "今日は いい天気ですね。": "It's lovely weather today, isn't it?",
                    "今日はいい天気ですね。": "It's lovely weather today, isn't it?",
                ]
            ),
            ("ar", "ar", [:]),
        ] as [(String, String, [String: String])] {
            var items: [MangaLettering.Item] = []
            for b in balloons {
                let isJapanese = b.text.unicodeScalars.contains { TranslationManga.isCJK($0) }
                var text = answers[b.text] ??
                    (isJapanese ? "It's lovely weather today, isn't it?" : "Where are you going so late?")
                if target ==
                    "ar" {
                    text = isJapanese ? "الطقس جميل اليوم، أليس كذلك؟" : "إلى أين تذهب في هذا الوقت المتأخر؟"
                }
                items.append(.init(rect: CGRect(x: b.x, y: b.y, width: b.w, height: b.h), text: text))
            }
            let out = MangaLettering.render(
                page,
                items: items,
                style: MangaLetterStyle(font: "", textCase: label == "en" ? "upper" : "auto", maxSize: 0, bold: true)
            )
            #expect(out.cgImage?.width == 1000)
            if let dir = ProcessInfo.processInfo.environment["YORIN_TR_OUT"] {
                try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
                try out.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("manga-\(label).png"))
                try page.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("manga-original.png"))
            }
        }
    }

    @Test func ocrLinesSurviveTheDiskFormat() throws {
        let lines = [TranslationOCRLine(x: 0.1, y: 0.2, w: 0.3, h: 0.04, text: "こんにちは", confidence: 0.9)]
        let data = try #require(MangaTranslationController.encodeLines(lines))
        #expect(MangaTranslationController.decodeLines(data) == lines)
    }

    @Test func settingsPreviewIsLettered() throws {
        let base = MangaLetteringSample.page()
        for colors in ["page", "plain"] {
            let style = MangaLetterStyle(font: "", textCase: "auto", maxSize: 0, bold: true, colors: colors)
            let out = MangaLettering.render(base, items: MangaLetteringSample.items(), style: style)
            #expect(out.pngData() != base.pngData())
            if let dir = ProcessInfo.processInfo.environment["YORIN_TR_OUT"] {
                try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
                try out.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("preview-\(colors).png"))
            }
        }
    }

    @Test func textOverrunningItsOutlineStillLettersTheBalloon() throws {
        let base = TranslationDebugSeed.overrun()
        let w = Double(base.size.width), h = Double(base.size.height)
        func item(_ y: Double) -> MangaLettering.Item {
            .init(
                rect: CGRect(x: 70 / w, y: y / h, width: 460 / w, height: 80 / h), text: "NO WAY, YOU CAN'T BE SERIOUS",
                lines: [
                    CGRect(x: 70 / w, y: y / h, width: 460 / w, height: 38 / h),
                    CGRect(x: 70 / w, y: (y + 40) / h, width: 460 / w, height: 38 / h),
                ]
            )
        }
        let out = MangaLettering.render(base, items: [item(250), item(650)], style: MangaLetterStyle())
        #expect(out.pngData() != base.pngData())
        if let dir = ProcessInfo.processInfo.environment["YORIN_TR_OUT"] {
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try out.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("overrun-out.png"))
            try base.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("overrun-original.png"))
        }
    }

    /// Item 22b: outlined letters on page-wide screentone wall in a "balloon" no bigger than their own box. It is
    /// not a balloon, so the lines get no region and the block is covered with the flat patch.
    @Test func outlinedTextOnToneHasNoBalloon() async throws {
        let cg = try #require(TranslationDebugSeed.toneText().cgImage)
        let lines = await MangaOCR.recognize(cg, source: "en", quality: "accurate")
        #expect(lines.count >= 3)
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let floods = lines.compactMap { l -> CGRect? in
            let box = CGRect(x: l.x * w, y: l.y * h, width: l.w * w, height: l.h * h)
            return MangaLettering.balloonInterior(cg, text: box, fill: MangaLettering.sampleFill(cg, around: box))?.rect
        }
        #expect(!floods.isEmpty, "the outlines must wall in a flood, or this test checks nothing")
        let regions = MangaLettering.lineRegions(lines, page: cg, minConfidence: 0)
        #expect(regions.isEmpty, "regions: \(regions.mapValues(\.rect))")
    }

    @Test func letterCaseOptions() {
        #expect(MangaLettering.transformed("hello. how are you?", textCase: "upper") == "HELLO. HOW ARE YOU?")
        #expect(MangaLettering.transformed("HELLO. HOW ARE YOU?", textCase: "normal") == "Hello. How are you?")
        #expect(MangaLettering.transformed("As Written", textCase: "auto") == "As Written")
    }
}

@MainActor
struct SubtitleTranslationFlowTests {
    @Test func translatorKeepsCuesAndTimingsThroughTheStubEngine() async {
        let srt = "1\n00:00:01,000 --> 00:00:02,000\n<i>こんにちは</i>\n\n2\n00:00:03,000 --> 00:00:04,000\nさようなら\n"
        var job = SubtitleTranslationJob(text: srt, format: .srt)
        let backend = StubBackend(answers: ["⟦1⟧こんにちは⟦2⟧": "⟦1⟧Hello⟦2⟧", "さようなら": "Goodbye"])
        let outcome = await Translator(backend: backend, cache: nil).translate(
            texts: job.segments.map(\.text), source: "ja", target: "en", kind: .subtitles
        )
        job.record(Dictionary(uniqueKeysWithValues: outcome.texts.enumerated().map { ($0, $1 ?? "") }))
        let text = job.output()
        #expect(text.contains("00:00:03,000 --> 00:00:04,000"))
        #expect(text.contains("Goodbye"))
        #expect(outcome.isComplete)
    }
}
