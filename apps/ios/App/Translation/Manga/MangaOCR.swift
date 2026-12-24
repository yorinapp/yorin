import CoreGraphics
import Foundation
import TranslationCore
import Vision

/// Text on a page picture, with Apple's Vision framework. Boxes come back normalised to 0…1 with the origin at the top
/// left, the space the core's `balloons` works in.
enum MangaOCR {
    /// Vision's names for the languages the Translate sheet offers.
    static func visionLanguages(for source: String) -> [String] {
        let map: [String: String] = [
            "ja": "ja-JP", "zh-Hans": "zh-Hans", "zh-Hant": "zh-Hant", "ko": "ko-KR", "en": "en-US", "fr": "fr-FR",
            "de": "de-DE", "es": "es-ES", "it": "it-IT", "pt": "pt-BR", "ru": "ru-RU", "uk": "uk-UA", "ar": "ar-SA",
            "th": "th-TH", "vi": "vi-VT", "tr": "tr-TR", "pl": "pl-PL", "nl": "nl-NL", "sv": "sv-SE", "da": "da-DK",
            "nb": "nb-NO", "fi": "fi-FI", "cs": "cs-CZ", "ro": "ro-RO", "id": "id-ID", "ms": "ms-MY", "hu": "hu-HU",
        ]
        return map[source].map { [$0] } ?? []
    }

    /// `quality`: `accurate` (slower, better with small and vertical text) or `fast`.
    static func recognize(_ image: CGImage, source: String, quality: String) async -> [TranslationOCRLine] {
        await Task.detached(priority: .userInitiated) {
            await recognizeSync(image, source: source, quality: quality)
        }.value
    }

    /// Webtoon strips are many times taller than wide. Vision's `minimumTextHeight` is relative to the image, and
    /// Vision scales big images down, so on a whole strip every speech balloon is too small to be read. Tall pages
    /// are read in overlapping tiles about 1.5× as tall as wide, and the boxes mapped back to the whole page.
    private static func recognizeSync(_ image: CGImage, source: String, quality: String) async -> [TranslationOCRLine] {
        let width = image.width, height = image.height
        let tileHeight = max(1, Int(Double(width) * 1.5))
        guard height > tileHeight * 5 / 4 else {
            return recognizeTile(image, source: source, quality: quality)
        }
        let overlap = tileHeight / 5
        let step = tileHeight - overlap
        var out: [TranslationOCRLine] = []
        var top = 0
        while top < height {
            let h = min(tileHeight, height - top)
            guard let tile = image.cropping(to: CGRect(x: 0, y: top, width: width, height: h)) else { break }
            let earlier = out
            for line in recognizeTile(tile, source: source, quality: quality) {
                let read = TranslationOCRLine(
                    x: line.x, y: (Double(top) + line.y * Double(h)) / Double(height), w: line.w,
                    h: line.h * Double(h) / Double(height), text: line.text, confidence: line.confidence
                )
                // A line in the overlap is read by both tiles: keep the earlier tile's copy.
                if earlier.contains(where: { shared($0, read) > 0.4 }) {
                    continue
                }
                out.append(read)
            }
            if top + h >= height {
                break
            }
            top += step
        }
        return out
    }

    /// Intersection over the smaller box, so a line cut by a tile edge still matches its whole copy.
    private static func shared(_ a: TranslationOCRLine, _ b: TranslationOCRLine) -> Double {
        let w = min(a.x + a.w, b.x + b.w) - max(a.x, b.x)
        let h = min(a.y + a.h, b.y + b.h) - max(a.y, b.y)
        guard w > 0, h > 0 else { return 0 }
        return w * h / max(1e-9, min(a.w * a.h, b.w * b.h))
    }

    private static func recognizeTile(_ image: CGImage, source: String, quality: String) -> [TranslationOCRLine] {
        let request = VNRecognizeTextRequest()
        let accurate = quality != "fast"
        request.recognitionLevel = accurate ? .accurate : .fast
        request.usesLanguageCorrection = accurate
        request.minimumTextHeight = accurate ? 0.008 : 0.02
        let wanted = visionLanguages(for: source)
        if wanted.isEmpty {
            request.automaticallyDetectsLanguage = true
        } else {
            let supported = (try? request.supportedRecognitionLanguages()) ?? []
            let usable = wanted.filter { w in supported.contains { $0.hasPrefix(w.prefix(2)) } }
            if usable.isEmpty {
                request.automaticallyDetectsLanguage = true
            } else {
                request.recognitionLanguages = usable
            }
        }
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do { try handler.perform([request]) } catch { return [] }
        return (request.results ?? []).compactMap { o in
            guard let best = o.topCandidates(1).first else { return nil }
            let b = o.boundingBox
            return TranslationOCRLine(
                x: Double(b.minX), y: Double(1 - b.maxY), w: Double(b.width), h: Double(b.height),
                text: best.string, confidence: Double(best.confidence)
            )
        }
    }
}
