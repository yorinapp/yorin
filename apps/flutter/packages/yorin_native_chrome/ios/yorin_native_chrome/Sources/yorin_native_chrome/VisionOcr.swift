import CoreGraphics
import Flutter
import Foundation
import ImageIO
import Vision

/// Text on a manga page picture with Apple's Vision framework, the port of the iPhone app's `MangaOCR`. Boxes come back
/// normalised to 0…1 with the origin at the top left. Dart talks to it on `yorin_native_chrome/vision_ocr`:
/// `recognize {bytes, source, quality}` returns `{width, height, lines: [[x, y, w, h, text, confidence], ...]}`.
enum VisionOcr {
  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "yorin_native_chrome/vision_ocr", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "recognize" else { return result(FlutterMethodNotImplemented) }
      let args = call.arguments as? [String: Any] ?? [:]
      guard let data = (args["bytes"] as? FlutterStandardTypedData)?.data,
        let source = CGImageSourceCreateWithData(data as CFData, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
      else {
        return result(FlutterError(code: "bad_image", message: "The page picture could not be read", details: nil))
      }
      let language = args["source"] as? String ?? "auto"
      let quality = args["quality"] as? String ?? "accurate"
      DispatchQueue.global(qos: .userInitiated).async {
        let lines = recognizeSync(image, source: language, quality: quality)
        let rows: [[Any]] = lines.map { [$0.x, $0.y, $0.w, $0.h, $0.text, $0.confidence] }
        DispatchQueue.main.async {
          result(["width": image.width, "height": image.height, "lines": rows])
        }
      }
    }
  }

  struct Line {
    var x: Double, y: Double, w: Double, h: Double
    var text: String
    var confidence: Double
  }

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

  /// Webtoon strips are many times taller than wide, and Vision scales big images down, so a whole strip is read in
  /// overlapping tiles about 1.5x as tall as wide and the boxes are mapped back to the whole page (as the iPhone app).
  static func recognizeSync(_ image: CGImage, source: String, quality: String) -> [Line] {
    let width = image.width, height = image.height
    let tileHeight = max(1, Int(Double(width) * 1.5))
    guard height > tileHeight * 5 / 4 else {
      return recognizeTile(image, source: source, quality: quality)
    }
    let overlap = tileHeight / 5
    let step = tileHeight - overlap
    var out: [Line] = []
    var top = 0
    while top < height {
      let h = min(tileHeight, height - top)
      guard let tile = image.cropping(to: CGRect(x: 0, y: top, width: width, height: h)) else { break }
      let earlier = out
      for line in recognizeTile(tile, source: source, quality: quality) {
        let read = Line(
          x: line.x, y: (Double(top) + line.y * Double(h)) / Double(height), w: line.w,
          h: line.h * Double(h) / Double(height), text: line.text, confidence: line.confidence
        )
        // A line in the overlap is read by both tiles: keep the earlier tile's copy.
        if earlier.contains(where: { shared($0, read) > 0.4 }) { continue }
        out.append(read)
      }
      if top + h >= height { break }
      top += step
    }
    return out
  }

  /// Intersection over the smaller box, so a line cut by a tile edge still matches its whole copy.
  private static func shared(_ a: Line, _ b: Line) -> Double {
    let w = min(a.x + a.w, b.x + b.w) - max(a.x, b.x)
    let h = min(a.y + a.h, b.y + b.h) - max(a.y, b.y)
    guard w > 0, h > 0 else { return 0 }
    return w * h / max(1e-9, min(a.w * a.h, b.w * b.h))
  }

  private static func recognizeTile(_ image: CGImage, source: String, quality: String) -> [Line] {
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
      return Line(
        x: Double(b.minX), y: Double(1 - b.maxY), w: Double(b.width), h: Double(b.height),
        text: best.string, confidence: Double(best.confidence)
      )
    }
  }
}
