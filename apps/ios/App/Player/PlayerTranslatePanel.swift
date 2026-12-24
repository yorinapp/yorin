import MediaCore
import SwiftUI
import TranslationCore
import TranslationRuntime

/// Subtitles → Translate…: pick the track, the languages and the engine, then start. The same sheet shows the
/// progress and the partial-translation banner with Retry.
struct PlayerTranslatePanel: View {
    let model: PlayerModel
    @Bindable private var prefs = TranslationPreferences.shared
    @State private var sourceURL: String?
    @State private var fromPosition = true
    @State private var lineCount: (cues: Int, chars: Int)?

    private var tracks: [SubtitleRef] {
        model.translatableSubtitles
    }

    private var chosen: SubtitleRef? {
        tracks.first { $0.url == sourceURL } ?? model.selectedSubtitle
            .flatMap { s in tracks.first { $0 == s } } ?? tracks.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let run = model.subtitleTranslation {
                PlayerTranslationStatus(model: model, run: run)
            }
            if tracks.isEmpty {
                Text(
                    "There's no subtitle file to translate yet. Search online or load a file first. Subtitles inside the video can't be translated."
                )
                .font(.subheadline).foregroundStyle(.secondary)
                .padding(12)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                Text("Subtitle").font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                Menu {
                    Picker("Subtitle", selection: Binding { chosen?.url ?? "" } set: { sourceURL = $0 }) {
                        ForEach(tracks, id: \.url) { Text($0.label).tag($0.url) }
                    }
                } label: {
                    HStack {
                        Text(chosen?.label ?? "").lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                TranslationOptionsCard(prefs: prefs)
                Toggle("Start at the current position", isOn: $fromPosition)
                    .font(.subheadline)
                if let lineCount {
                    Text("About \(lineCount.cues) lines, \(lineCount.chars.formatted()) characters."
                        + (prefs.mode == .key ? " Billed by your provider." : ""))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button {
                    if let chosen {
                        model.startSubtitleTranslation(source: chosen, fromPosition: fromPosition)
                    }
                } label: {
                    Text(model.subtitleTranslation?.isRunning == true ? "Translating…" : "Translate subtitles")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(model.subtitleTranslation?.isRunning == true || chosen == nil)
                .accessibilityIdentifier("translate.start")
            }
        }
        .padding(.top, 8)
        .task(id: chosen?.url) {
            await count()
            #if DEBUG
                // Simulator check: `-uitest-translate-start` starts the translation without a tap.
                if ProcessInfo.processInfo.arguments.contains("-uitest-translate-start"), let chosen,
                   model.subtitleTranslation == nil {
                    model.startSubtitleTranslation(source: chosen, fromPosition: false)
                }
            #endif
        }
        .appleTranslationHost()
    }

    private func count() async {
        guard let chosen, let url = URL(string: chosen.url) else { lineCount = nil; return }
        let headers = model.isOwnSubtitle(chosen) ? [:] : model.activeStream?.headers ?? [:]
        guard let data = url.isFileURL ? try? Data(contentsOf: url) : try? await model.fetch(url, headers)
        else { lineCount = nil; return }
        let text = SubtitleEncoding.decode(data)
        let format: TranslationFormat = switch SubtitleParser.parse(text: text).format {
        case .srt: .srt
        case .vtt: .vtt
        case .ass: .ass
        }
        let job = SubtitleTranslationJob(text: text, format: format)
        lineCount = (job.cueCount, job.segments.reduce(0) { $0 + TranslationText.length($1.text) })
    }
}

/// Progress, "Translated up to 12:40" with Retry, and the other engines to try when it failed.
struct PlayerTranslationStatus: View {
    let model: PlayerModel
    let run: SubtitleTranslationRun
    @Bindable private var prefs = TranslationPreferences.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch run.phase {
            case .running:
                HStack(spacing: 10) {
                    ProgressView()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Translating \(run.sourceLabel)").font(.subheadline.weight(.semibold))
                        Text("\(run.done) of \(run.total) lines").font(.footnote).foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer()
                    Button("Cancel") { model.cancelSubtitleTranslation() }.font(.subheadline.weight(.semibold))
                }
            case .done:
                Label("Translated \(run.total) lines", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
            case let .partial(upTo, message):
                Label(
                    upTo.map { "Translated up to \($0)" } ?? "Not translated",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
                Text(message).font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Button("Retry") { model.retrySubtitleTranslation() }.font(.subheadline.weight(.semibold))
                    ForEach(otherModes, id: \.self) { mode in
                        Button("Use \(mode.title)") {
                            prefs.mode = mode
                            model.retrySubtitleTranslation()
                        }
                        .font(.subheadline)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var otherModes: [TranslationPreferences.Mode] {
        TranslationPreferences.Mode.allCases.filter { $0 != prefs.mode }
    }
}
