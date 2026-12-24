#if DEBUG
    import Foundation
    import MangaCore
    import MangaData
    import TranslationCore
    import UIKit

    /// Simulator checks for manga translation (debug builds only): `-uitest-translate-seed` writes a local series
    /// "Translate Test" (one chapter of generated pages: horizontal Japanese, vertical Japanese and English balloons)
    /// and opens its reader (`-uitest-paged` for paged, else the long strip). `-uitest-translate-manga` starts
    /// "Translate pages" by itself, `-uitest-translate-manga-chapter` the whole chapter. `-uitest-translate-manhwa`
    /// seeds the colour, joined, twin, screentone caption and boxless tone text pages, `-uitest-translate-captions`
    /// only the last two; `-uitest-translate-file <name>` one page image from the app's Documents folder (a real page,
    /// copied in
    /// by hand for a check and never committed); `-uitest-translate-dump` writes each lettered page to
    /// Caches/translated.
    @MainActor
    enum TranslationDebugSeed {
        static let title = "Translate Test"

        static func runIfRequested(app: AppModel, preferences: AppPreferences) async {
            let arguments = ProcessInfo.processInfo.arguments
            guard arguments.contains("-uitest-translate-seed") else { return }
            let folder = app.localSource.root.appendingPathComponent(title, isDirectory: true)
            await Task.detached { writePages(in: folder) }.value
            do {
                let manga = try await app.database.networkToLocalManga(
                    SManga(url: title, title: title), source: LocalSource.sourceID
                )
                let update = try await app.localSource.mangaUpdate(
                    manga.sManga, chapters: [], fetchDetails: false, fetchChapters: true
                )
                try await app.database.syncChapters(update.chapters, manga: manga)
                guard let mangaID = manga.id,
                      let chapter = try await app.database.chapters(mangaID: mangaID).first,
                      let chapterID = chapter.id else { return }
                preferences.defaultReadingMode = arguments.contains("-uitest-paged") ? .rightToLeft : .webtoon
                app.continuity.open(.reader(mangaID: mangaID, chapterID: chapterID))
            } catch {
                print("Translate seed failed: \(error)")
            }
        }

        private nonisolated static func writePages(in folder: URL) {
            let directory = folder.appendingPathComponent("Chapter 01")
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for (i, page) in pages().enumerated() {
                let file = directory.appendingPathComponent(String(format: "%03d.png", i + 1))
                try? page.pngData()?.write(to: file)
            }
        }

        nonisolated static func pages() -> [UIImage] {
            // A page image put in the app's Documents folder by hand (`xcrun simctl get_app_container … data`),
            // never one from the repository.
            let arguments = ProcessInfo.processInfo.arguments
            if let at = arguments.firstIndex(of: "-uitest-translate-file"), arguments.indices.contains(at + 1),
               let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
               let image = UIImage(contentsOfFile: documents.appendingPathComponent(arguments[at + 1]).path) {
                return [image]
            }
            if ProcessInfo.processInfo.arguments.contains("-uitest-translate-overrun") {
                return [overrun()]
            }
            if ProcessInfo.processInfo.arguments.contains("-uitest-translate-captions") {
                return [captions(), toneText()]
            }
            return ProcessInfo.processInfo.arguments.contains("-uitest-translate-manhwa")
                ? [joined(), twins(), manhwa(), captions(), toneText()]
                : [page(index: 0), page(index: 1), page(index: 2), strip(), manhwa()]
        }

        /// A colour manhwa page: a pink balloon with dark red letters, a gradient narration box with white letters,
        /// white outlined letters on art, and a white balloon over hatching.
        private nonisolated static func manhwa() -> UIImage {
            let size = CGSize(width: 800, height: 1200)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                let c = ctx.cgContext
                let sky = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: [
                        UIColor(red: 0.23, green: 0.17, blue: 0.31, alpha: 1).cgColor,
                        UIColor(red: 0.85, green: 0.45, blue: 0.2, alpha: 1).cgColor,
                    ] as CFArray,
                    locations: [0, 1]
                )!
                c.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: 1200), options: [])
                // Hatching behind the last balloon.
                UIColor(white: 0.1, alpha: 0.35).setStroke()
                for i in stride(from: -400, to: 800, by: 14) {
                    let path = UIBezierPath()
                    path.move(to: CGPoint(x: CGFloat(i), y: 860))
                    path.addLine(to: CGPoint(x: CGFloat(i) + 340, y: 1200))
                    path.lineWidth = 3
                    path.stroke()
                }
                // Pink balloon, dark red letters.
                let pink = CGRect(x: 60, y: 70, width: 400, height: 220)
                UIColor(red: 1, green: 0.85, blue: 0.9, alpha: 1).setFill()
                UIBezierPath(ovalIn: pink).fill()
                UIColor(red: 0.76, green: 0.33, blue: 0.5, alpha: 1).setStroke()
                let pinkRim = UIBezierPath(ovalIn: pink)
                pinkRim.lineWidth = 4
                pinkRim.stroke()
                draw(
                    "YOU CAME BACK?\nAFTER ALL THIS TIME?",
                    in: pink.insetBy(dx: 60, dy: 60),
                    font: .systemFont(ofSize: 28, weight: .heavy),
                    color: UIColor(
                        red: 0.45,
                        green: 0.08,
                        blue: 0.2,
                        alpha: 1
                    )
                )
                // Gradient narration box, white letters.
                let box = CGRect(x: 380, y: 360, width: 380, height: 170)
                let fill = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: [
                        UIColor(red: 0.1, green: 0.08, blue: 0.2, alpha: 1).cgColor,
                        UIColor(red: 0.3, green: 0.2, blue: 0.5, alpha: 1).cgColor,
                    ] as CFArray,
                    locations: [0, 1]
                )!
                c.saveGState()
                c.clip(to: box)
                c.drawLinearGradient(
                    fill,
                    start: CGPoint(x: 0, y: box.minY),
                    end: CGPoint(x: 0, y: box.maxY),
                    options: []
                )
                c.restoreGState()
                draw(
                    "THAT NIGHT, THE\nSWORD CLAN RETURNED.",
                    in: box.insetBy(dx: 24, dy: 40),
                    font: .systemFont(ofSize: 26, weight: .bold),
                    color: UIColor(
                        red: 0.96,
                        green: 0.92,
                        blue: 1,
                        alpha: 1
                    )
                )
                // White letters with a black outline straight on the art.
                draw(
                    "WAIT!",
                    in: CGRect(x: 80, y: 600, width: 400, height: 140),
                    font: .systemFont(ofSize: 96, weight: .black),
                    color: .white,
                    stroke: .black
                )
                // White balloon over the hatching.
                let white = CGRect(x: 380, y: 900, width: 360, height: 200)
                UIColor.white.setFill()
                UIBezierPath(ovalIn: white).fill()
                UIColor.black.setStroke()
                let rim = UIBezierPath(ovalIn: white)
                rim.lineWidth = 4
                rim.stroke()
                draw(
                    "I WON'T LOSE\nTHIS TIME.",
                    in: white.insetBy(dx: 50, dy: 55),
                    font: .systemFont(ofSize: 30, weight: .heavy),
                    color: .black
                )
            }
        }

        /// Narration on screentone, as in many scanned manga: two halftone-dot grey boxes with black letters in a
        /// white outline (the second box darkens towards the bottom and has a short last line), and free text on
        /// white. Each box's lines are read as one block and lettered inside the box.
        nonisolated static func captions() -> UIImage {
            let size = CGSize(width: 800, height: 1200)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                let c = ctx.cgContext
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                // Panel borders and a dark shape under the second box, like the art around real captions.
                UIColor.black.setStroke()
                for panel in [
                    CGRect(x: 20, y: 20, width: 760, height: 560),
                    CGRect(x: 20, y: 600, width: 760, height: 580),
                ] {
                    let border = UIBezierPath(rect: panel)
                    border.lineWidth = 6
                    border.stroke()
                }
                UIColor(white: 0.12, alpha: 1).setFill()
                let shirt = UIBezierPath()
                shirt.move(to: CGPoint(x: 60, y: 1180))
                shirt.addLine(to: CGPoint(x: 260, y: 1060))
                shirt.addLine(to: CGPoint(x: 520, y: 1100))
                shirt.addLine(to: CGPoint(x: 640, y: 1180))
                shirt.close()
                shirt.fill()
                let boxA = CGRect(x: 480, y: 120, width: 250, height: 330)
                halftone(boxA, in: c) { _ in 1.9 }
                let boxB = CGRect(x: 110, y: 700, width: 330, height: 400)
                halftone(boxB, in: c) { t in 1.4 + 1.3 * t }
                let face = UIFont(name: "ChalkboardSE-Bold", size: 30) ?? .systemFont(ofSize: 30, weight: .bold)
                outlined(
                    "My\nroom from\na couple\nyears ago",
                    in: CGRect(x: 490, y: 150, width: 230, height: 230),
                    font: face
                )
                outlined("…", in: CGRect(x: 490, y: 382, width: 230, height: 30), font: face.withSize(22))
                outlined(
                    "It wasn't that\nlong ago, not\nenough to make\nme forget the\ndays I spent here.",
                    in: CGRect(x: 120, y: 760, width: 310, height: 260),
                    font: face
                )
                draw(
                    "I'm back in\nthis town.",
                    in: CGRect(x: 120, y: 260, width: 260, height: 90),
                    font: UIFont(name: "ChalkboardSE-Bold", size: 28) ?? .systemFont(ofSize: 28, weight: .bold),
                    color: .black
                )
            }
        }

        /// Outlined letters straight on page-wide screentone, with no box (item 22b): they must get one flat patch.
        nonisolated static func toneText() -> UIImage {
            let size = CGSize(width: 800, height: 1200)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                halftone(CGRect(origin: .zero, size: size), in: ctx.cgContext) { t in 1.3 + 0.8 * t }
                let face = UIFont(name: "ChalkboardSE-Bold", size: 30) ?? .systemFont(ofSize: 30, weight: .bold)
                outlined(
                    "I don't know\nwhich part of\nthis town",
                    in: CGRect(x: 420, y: 160, width: 300, height: 150),
                    font: face
                )
                outlined(
                    "I should keep\nmy eyes on.",
                    in: CGRect(x: 100, y: 800, width: 300, height: 110),
                    font: face
                )
            }
        }

        /// Black dots on a square grid; `radius` maps 0 (top) … 1 (bottom) to the dot radius.
        private nonisolated static func halftone(_ rect: CGRect, in c: CGContext, radius: (CGFloat) -> CGFloat) {
            c.saveGState()
            c.clip(to: rect)
            UIColor.white.setFill()
            c.fill(rect)
            UIColor.black.setFill()
            let step: CGFloat = 5
            var y = rect.minY
            var row = 0
            while y < rect.maxY + step {
                var x = rect.minX + (row.isMultiple(of: 2) ? 0 : step / 2)
                let r = radius((y - rect.minY) / rect.height)
                while x < rect.maxX + step {
                    c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                    x += step
                }
                y += step
                row += 1
            }
            c.restoreGState()
        }

        /// Black letters with a white outline around them (the outline drawn first, under the letters).
        private nonisolated static func outlined(_ text: String, in rect: CGRect, font: UIFont) {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let halo = NSAttributedString(string: text, attributes: [
                .font: font, .paragraphStyle: style, .strokeColor: UIColor.white, .strokeWidth: 22,
            ])
            let ink = NSAttributedString(string: text, attributes: [
                .font: font, .paragraphStyle: style, .foregroundColor: UIColor.black,
            ])
            let h = ink.boundingRect(with: rect.size, options: .usesLineFragmentOrigin, context: nil).height
            let box = CGRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h)
            halo.draw(in: box)
            ink.draw(in: box)
        }

        /// One outline with two lobes (as in many manhwa): text in the lower left of the first lobe and the upper
        /// right of the second.
        private nonisolated static func joined() -> UIImage {
            let size = CGSize(width: 800, height: 1200)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                let a = UIBezierPath(ovalIn: CGRect(x: 40, y: 140, width: 500, height: 500))
                let b = UIBezierPath(ovalIn: CGRect(x: 320, y: 540, width: 420, height: 420))
                UIColor.black.setFill()
                a.lineWidth = 10
                b.lineWidth = 10
                UIColor.black.setStroke()
                a.stroke()
                b.stroke()
                UIColor.white.setFill()
                a.fill()
                b.fill()
                draw(
                    "IN\nMY PREVIOUS\nLIFE, I TOSSED IT\nINTO A CORNER AND\nTHEN COMPLETELY\nFORGOT ABOUT\nIT",
                    in: CGRect(x: 90, y: 230, width: 400, height: 320),
                    font: .systemFont(ofSize: 28, weight: .heavy),
                    color: .black
                )
                draw(
                    "BECAUSE\nMY RELATIONSHIP\nWITH MOTHER WAS\nSTRAINED SHORTLY\nBEFORE THE\nBLOOMING.",
                    in: CGRect(x: 360, y: 610, width: 360, height: 280),
                    font: .systemFont(ofSize: 28, weight: .heavy),
                    color: .black
                )
            }
        }

        /// Two balloons that touch, their text close enough that the OCR groups it as one.
        /// Two ellipses (flat white, and a vertical gradient) whose text runs over the left outline.
        nonisolated static func overrun() -> UIImage {
            let size = CGSize(width: 800, height: 1200)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                let c = ctx.cgContext
                UIColor(red: 0.8, green: 0.88, blue: 0.95, alpha: 1).setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                let flat = CGRect(x: 120, y: 160, width: 520, height: 240)
                UIColor.white.setFill()
                UIBezierPath(ovalIn: flat).fill()
                UIColor.black.setStroke()
                let flatRim = UIBezierPath(ovalIn: flat)
                flatRim.lineWidth = 5
                flatRim.stroke()
                draw(
                    "NO WAY, YOU CAN'T\nBE SERIOUS ABOUT IT",
                    in: CGRect(x: 70, y: 250, width: 460, height: 80),
                    font: .systemFont(ofSize: 30, weight: .heavy),
                    color: .black
                )
                let grad = CGRect(x: 120, y: 560, width: 520, height: 240)
                c.saveGState()
                UIBezierPath(ovalIn: grad).addClip()
                let colors = [
                    UIColor(red: 1, green: 0.95, blue: 0.7, alpha: 1).cgColor,
                    UIColor(red: 0.95, green: 0.6, blue: 0.5, alpha: 1).cgColor,
                ] as CFArray
                c.drawLinearGradient(
                    CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!,
                    start: CGPoint(x: 0, y: grad.minY), end: CGPoint(x: 0, y: grad.maxY), options: []
                )
                c.restoreGState()
                UIColor.black.setStroke()
                let gradRim = UIBezierPath(ovalIn: grad)
                gradRim.lineWidth = 5
                gradRim.stroke()
                draw(
                    "NO WAY, YOU CAN'T\nBE SERIOUS ABOUT IT",
                    in: CGRect(x: 70, y: 650, width: 460, height: 80),
                    font: .systemFont(ofSize: 30, weight: .heavy),
                    color: .black
                )
            }
        }

        private nonisolated static func twins() -> UIImage {
            let size = CGSize(width: 800, height: 1200)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                for rect in [
                    CGRect(x: 40, y: 140, width: 500, height: 500),
                    CGRect(x: 330, y: 560, width: 420, height: 420),
                ] {
                    UIColor.white.setFill()
                    UIBezierPath(ovalIn: rect).fill()
                    UIColor.black.setStroke()
                    let rim = UIBezierPath(ovalIn: rect)
                    rim.lineWidth = 5
                    rim.stroke()
                }
                draw(
                    "BECAUSE MY RELATIONSHIP\nWITH MY MOTHER",
                    in: CGRect(x: 90, y: 460, width: 400, height: 90),
                    font: .systemFont(ofSize: 28, weight: .heavy),
                    color: .black
                )
                draw(
                    "WAS TENSE BEFORE\nTHE COMING OF AGE.",
                    in: CGRect(x: 380, y: 680, width: 320, height: 90),
                    font: .systemFont(ofSize: 28, weight: .heavy),
                    color: .black
                )
            }
        }

        private nonisolated static func draw(
            _ text: String,
            in rect: CGRect,
            font: UIFont,
            color: UIColor,
            stroke: UIColor? = nil
        ) {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: style,
            ]
            if let stroke {
                attributes[.strokeColor] = stroke
                attributes[.strokeWidth] = -6
            }
            let s = NSAttributedString(string: text, attributes: attributes)
            let h = s.boundingRect(with: rect.size, options: .usesLineFragmentOrigin, context: nil).height
            s.draw(in: CGRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h))
        }

        /// A webtoon strip, 800 × 9600, with English balloons spread down it (Korean-style manhwa scans are English).
        private nonisolated static func strip() -> UIImage {
            let size = CGSize(width: 800, height: 9600)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                UIColor(red: 0.12, green: 0.14, blue: 0.2, alpha: 1).setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                let en = UIFont.systemFont(ofSize: 30, weight: .bold)
                let lines = [
                    "THE SWORD CLAN\nNEVER FORGIVES.", "YOU CAME BACK?\nAFTER ALL THIS TIME?",
                    "I REMEMBER\nEVERYTHING.", "THEN DRAW\nYOUR BLADE.", "THIS TIME\nI WON'T LOSE.",
                ]
                for (i, text) in lines.enumerated() {
                    let y = 600 + CGFloat(i) * 1800
                    let rect = CGRect(x: i.isMultiple(of: 2) ? 60 : 340, y: y, width: 400, height: 220)
                    balloon(rect, in: ctx.cgContext)
                    horizontal(text, in: rect, font: en)
                }
            }
        }

        private nonisolated static func balloon(_ rect: CGRect, in ctx: CGContext) {
            UIColor.white.setFill()
            UIBezierPath(ovalIn: rect).fill()
            UIColor.black.setStroke()
            let path = UIBezierPath(ovalIn: rect)
            path.lineWidth = 4
            path.stroke()
        }

        private nonisolated static func horizontal(_ text: String, in rect: CGRect, font: UIFont) {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let s = NSAttributedString(
                string: text,
                attributes: [.font: font, .foregroundColor: UIColor.black, .paragraphStyle: style]
            )
            let inner = rect.insetBy(dx: rect.width * 0.14, dy: rect.height * 0.2)
            let h = s.boundingRect(with: inner.size, options: .usesLineFragmentOrigin, context: nil).height
            s.draw(in: CGRect(x: inner.minX, y: inner.midY - h / 2, width: inner.width, height: h))
        }

        /// Vertical Japanese: columns right to left, characters top to bottom.
        private nonisolated static func vertical(_ columns: [String], in rect: CGRect, size: CGFloat) {
            let font = UIFont(name: "HiraginoSans-W6", size: size) ?? .systemFont(ofSize: size)
            let step = size * 1.15
            let width = CGFloat(columns.count) * step
            var x = rect.midX + width / 2 - step
            for column in columns {
                let chars = Array(column)
                var y = rect.midY - CGFloat(chars.count) * step / 2
                for ch in chars {
                    NSAttributedString(string: String(ch), attributes: [.font: font, .foregroundColor: UIColor.black])
                        .draw(at: CGPoint(x: x + (step - size) / 2, y: y))
                    y += step
                }
                x -= step
            }
        }

        private nonisolated static func page(index: Int) -> UIImage {
            let size = CGSize(width: 800, height: 1200)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                UIColor(white: 0.9, alpha: 1).setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                UIColor(red: 0.62, green: 0.78, blue: 0.9, alpha: 1).setFill()
                ctx.fill(CGRect(x: 30, y: 30, width: 740, height: 1140))
                let jp = UIFont(name: "HiraginoSans-W6", size: 40) ?? .systemFont(ofSize: 40)
                let en = UIFont.systemFont(ofSize: 36, weight: .bold)
                switch index {
                case 0:
                    let a = CGRect(x: 380, y: 80, width: 360, height: 240)
                    balloon(a, in: ctx.cgContext)
                    horizontal("今日は\nいい天気ですね。", in: a, font: jp)
                    let b = CGRect(x: 60, y: 420, width: 420, height: 220)
                    balloon(b, in: ctx.cgContext)
                    horizontal("WHERE ARE YOU\nGOING SO LATE?", in: b, font: en)
                    let c = CGRect(x: 360, y: 760, width: 380, height: 240)
                    balloon(c, in: ctx.cgContext)
                    horizontal("海に行こう。\nきっと誰もいないよ。", in: c, font: jp)
                case 1:
                    let a = CGRect(x: 470, y: 90, width: 250, height: 420)
                    balloon(a, in: ctx.cgContext)
                    vertical(["君は誰なの", "どこから来たの"], in: a, size: 38)
                    let b = CGRect(x: 80, y: 600, width: 250, height: 400)
                    balloon(b, in: ctx.cgContext)
                    vertical(["待って！", "行かないで"], in: b, size: 38)
                default:
                    let a = CGRect(x: 80, y: 120, width: 460, height: 230)
                    balloon(a, in: ctx.cgContext)
                    horizontal("I DON'T KNOW WHAT\nTO SAY ANYMORE.", in: a, font: en)
                    let b = CGRect(x: 330, y: 700, width: 400, height: 240)
                    balloon(b, in: ctx.cgContext)
                    horizontal("ありがとう、\nまた明日ね。", in: b, font: jp)
                }
            }
        }
    }
#endif
