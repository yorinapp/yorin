import SwiftUI
import UIKit

/// The lettering choices as shown in the Translate sheet's Lettering row.
enum MangaLetteringChoices {
    static let fonts: [(id: String, name: String)] = [
        ("", "Comic"),
        ("clean", "Clean"),
        ("narrow", "Narrow"),
        ("serif", "Serif"),
    ]
    static let sizes: [(value: Int, name: String)] = [
        (0, "Like the original"),
        (14, "Small"),
        (18, "Medium"),
        (24, "Large"),
    ]
    static let cases: [(id: String, name: String)] = [
        ("auto", "Like the original"),
        ("upper", "Always"),
        ("normal", "Never"),
    ]
    static let colors: [(id: String, name: String)] = [("page", "Match the page"), ("plain", "Black and white")]

    /// A stored size that is not one of the tiles (an older choice) counts as the nearest tile.
    static func size(_ stored: Int) -> Int {
        guard stored > 0 else { return 0 }
        return sizes.dropFirst().min { abs($0.value - stored) < abs($1.value - stored) }?.value ?? 0
    }

    @MainActor static func summary(_ prefs: TranslationPreferences) -> String {
        let font = fonts.first { $0.id == prefs.mangaFont }?.name ?? "Comic"
        let capitals = prefs.mangaTextCase == "upper" ? "capitals" : prefs.mangaTextCase == "normal" ? "lower case" : "like the original"
        let colors = prefs.mangaColors == "plain" ? "black and white" : "page colours"
        return "\(font) · \(capitals) · \(colors)"
    }

    @MainActor static func style(_ prefs: TranslationPreferences) -> MangaLetterStyle {
        MangaLetterStyle(
            font: prefs.mangaFont, textCase: prefs.mangaTextCase, maxSize: size(prefs.mangaSize), bold: true,
            colors: prefs.mangaColors
        )
    }
}

/// The sample balloon, original and lettered with the real lettering code.
enum MangaLetteringSample {
    static let original = "今日はいい天気ですね"
    static let translated = "Nice weather today, isn't it?"

    /// A pale pink balloon with dark red letters on a coloured page, 640x420.
    static func page() -> UIImage {
        let size = CGSize(width: 640, height: 420)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let c = ctx.cgContext
            UIColor(red: 0.30, green: 0.36, blue: 0.55, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.22, green: 0.28, blue: 0.46, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: 300, width: size.width, height: 120))
            let balloon = CGRect(x: 90, y: 60, width: 460, height: 300)
            UIColor(red: 0.99, green: 0.88, blue: 0.9, alpha: 1).setFill()
            UIColor(red: 0.45, green: 0.1, blue: 0.2, alpha: 1).setStroke()
            let path = UIBezierPath(ovalIn: balloon)
            path.lineWidth = 5
            path.fill()
            path.stroke()
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "HiraginoSans-W6", size: 34) ?? UIFont.boldSystemFont(ofSize: 34),
                .foregroundColor: UIColor(red: 0.6, green: 0.08, blue: 0.2, alpha: 1),
                .paragraphStyle: paragraph,
            ]
            NSAttributedString(string: original, attributes: attributes)
                .draw(in: CGRect(x: 130, y: 170, width: 380, height: 70))
        }
    }

    static func items() -> [MangaLettering.Item] {
        let w: CGFloat = 640, h: CGFloat = 420
        return [.init(
            rect: CGRect(x: 130 / w, y: 165 / h, width: 380 / w, height: 80 / h), text: translated,
            lines: [CGRect(x: 140 / w, y: 175 / h, width: 360 / w, height: 56 / h)]
        )]
    }
}

/// A small page with the sample balloon lettered in `style`.
struct MangaLetteringPreview: View {
    let style: MangaLetterStyle
    var showsOriginal = false
    @State private var image: UIImage?
    private static let base = MangaLetteringSample.page()

    var body: some View {
        Group {
            if showsOriginal {
                Image(uiImage: Self.base).resizable().scaledToFit()
            } else if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Color.clear.aspectRatio(640 / 420, contentMode: .fit)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .task(id: style) {
            let base = Self.base, items = MangaLetteringSample.items(), style = style
            image = await Task.detached(priority: .userInitiated) {
                MangaLettering.render(base, items: items, style: style)
            }.value
        }
        .accessibilityLabel(showsOriginal ? "Sample balloon, original" : "Sample balloon, lettered")
    }
}

/// Settings › Translation › Manga & comics.
struct MangaSettingsView: View {
    @Bindable var prefs: TranslationPreferences = .shared

    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: 10) {
                    VStack(spacing: 6) {
                        MangaLetteringPreview(style: MangaLetteringChoices.style(prefs), showsOriginal: true)
                        Text("Original").font(.caption).foregroundStyle(.secondary)
                    }
                    VStack(spacing: 6) {
                        MangaLetteringPreview(style: MangaLetteringChoices.style(prefs))
                        Text("Preview").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .listRowInsets(.init(top: 12, leading: 12, bottom: 12, trailing: 12))
            } footer: {
                Text("Updates as you change a setting.")
            }
            .themedRows()

            Section {
                HStack(spacing: 8) {
                    ForEach(MangaLetteringChoices.fonts, id: \.id) { f in
                        fontTile(f)
                    }
                }
                .listRowInsets(.init(top: 10, leading: 12, bottom: 10, trailing: 12))
                Picker("Size", selection: Binding(
                    get: { MangaLetteringChoices.size(prefs.mangaSize) },
                    set: { prefs.mangaSize = $0 }
                )) {
                    ForEach(MangaLetteringChoices.sizes, id: \.value) { Text($0.name).tag($0.value) }
                }
                Picker("Capitals", selection: $prefs.mangaTextCase) {
                    ForEach(MangaLetteringChoices.cases, id: \.id) { Text($0.name).tag($0.id) }
                }
                Picker("Colours", selection: $prefs.mangaColors) {
                    ForEach(MangaLetteringChoices.colors, id: \.id) { Text($0.name).tag($0.id) }
                }
            } header: {
                Text("Lettering")
            } footer: {
                Text(prefs.mangaColors == "plain"
                    ? "Black or white text by the balloon's brightness, no outline."
                    : "Text, outline and balloon from the page.")
            }
            .themedRows()

            Section("Reading") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Accuracy")
                    Picker("Accuracy", selection: $prefs.mangaOCR) {
                        Text("Best").tag("accurate")
                        Text("Faster").tag("fast")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                Toggle(isOn: Binding(
                    get: { prefs.mangaMinConfidence > 0 },
                    set: { prefs.mangaMinConfidence = $0 ? 0.5 : 0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Skip text it isn't sure about")
                        Text("Leaves sound effects and signs alone").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Toggle("Blur pages until translated", isOn: $prefs.mangaBlur)
                Stepper("Translate \(prefs.mangaAhead) pages ahead", value: $prefs.mangaAhead, in: 0 ... 5)
                Toggle("Show original", isOn: $prefs.mangaShowOriginal)
            }
            .themedRows()
        }
        .navigationTitle("Manga & comics")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func fontTile(_ f: (id: String, name: String)) -> some View {
        let selected = prefs.mangaFont == f
            .id || (f.id.isEmpty && !MangaLetteringChoices.fonts.contains { $0.id == prefs.mangaFont })
        return Button { prefs.mangaFont = f.id } label: {
            VStack(spacing: 4) {
                Text("Aa")
                    .font(Font(MangaLettering.font(.init(font: f.id), size: 24)))
                    .foregroundStyle(.primary)
                Text(f.name).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(f.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
