import Foundation
import Observation
import SwiftUI
import TranslationCore
import TranslationRuntime

/// The reader page's side of book translation. The web reader draws the chapter's blocks (`.nr-b[data-b]`); this
/// script reads them, swaps in translated inline HTML (kept per block, re-applied if the reader redraws) and shows
/// the original, the translation or both. Nothing in the shared reader changes.
enum NovelTranslationScript {
    static let install = #"""
    (function(){
      if (window.__yTr) return 'ok';
      var T = {map:{}, mode:'translated', busy:false, timer:null};
      function flow(){ return document.getElementById('nr-flow'); }
      function blocks(){ var f = flow(); return f ? Array.prototype.slice.call(f.querySelectorAll('.nr-b[data-b]')) : []; }
      function esc(s){ return s; }
      function render(el){
        var i = el.getAttribute('data-b'), tr = T.map[i];
        if (el.__orig === undefined) el.__orig = el.innerHTML;
        var want = (tr === undefined || T.mode === 'original') ? 'o' : (T.mode === 'both' ? 'b' : 't');
        var key = want + (tr === undefined ? '' : tr.length);
        if (el.__key === key) return false;
        el.__key = key;
        if (want === 'o') el.innerHTML = el.__orig;
        else if (want === 't') el.innerHTML = tr;
        else el.innerHTML = tr + '<span style="display:block;opacity:.55;font-size:.88em;margin-top:.35em">' + el.__orig + '</span>';
        return true;
      }
      function apply(){
        var changed = false;
        T.busy = true;
        blocks().forEach(function(el){ if (render(el)) changed = true; });
        if (T.obs) T.obs.takeRecords();
        T.busy = false;
        if (changed) { clearTimeout(T.timer); T.timer = setTimeout(function(){ window.dispatchEvent(new Event('resize')); }, 60); }
      }
      var f = flow();
      T.obs = new MutationObserver(function(){ if (!T.busy) apply(); });
      if (f) T.obs.observe(f, {childList:true, subtree:true});
      window.__yTr = {
        collect: function(){
          return JSON.stringify(blocks().filter(function(e){ return ['IMG','HR','FIGURE'].indexOf(e.tagName) < 0; }).map(function(e){
            var html = e.__orig !== undefined ? e.__orig : e.innerHTML;
            var d = document.createElement('div'); d.innerHTML = html;
            return {index: +e.getAttribute('data-b'), tag: e.tagName.toLowerCase(), text: d.textContent || '', html: html};
          }));
        },
        set: function(json){ var o = JSON.parse(json); for (var k in o) T.map[k] = o[k]; apply(); return 'ok'; },
        mode: function(m){ T.mode = m; apply(); return 'ok'; },
        clear: function(){ T.map = {}; apply(); return 'ok'; }
      };
      return 'ok';
    })()
    """#
}

@MainActor
@Observable
final class NovelTranslationController {
    enum State: Equatable {
        case off
        case running
        case done
        case partial(upTo: Int?, message: String)
    }

    var state: State = .off
    var done = 0
    var total = 0
    /// `translated`, `original` or `both` (the contract's `translation.books.show`).
    var show = "translated"

    @ObservationIgnored weak var bridge: NovelReaderBridge?
    @ObservationIgnored private var blocks: [TranslationBookBlock] = []
    @ObservationIgnored private var segments: [Int: TranslationSegment] = [:]
    @ObservationIgnored private var finished: Set<Int> = []
    @ObservationIgnored private var position = 0
    @ObservationIgnored private var task: Task<Void, Never>?

    var isActive: Bool {
        state != .off
    }

    /// "Translate chapter": read the blocks from the page and start from the one on screen.
    func start() {
        show = TranslationPreferences.shared.booksShow
        state = .running
        task?.cancel()
        task = Task { [weak self] in
            guard let self else { return }
            guard await load() else {
                state = .partial(upTo: nil, message: "The chapter isn't on screen yet.")
                return
            }
            await pump()
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        state = .off
        done = 0
        total = 0
        finished = []
        Task { _ = try? await bridge?.eval("window.__yTr && window.__yTr.clear()") }
    }

    func retry() {
        state = .running
        task?.cancel()
        task = Task { [weak self] in await self?.pump() }
    }

    func setShow(_ mode: String) {
        show = mode
        Task { _ = try? await bridge?.eval("window.__yTr && window.__yTr.mode('\(mode)')") }
    }

    /// A new chapter opened while translation is on: it translates too.
    func chapterOpened() {
        guard isActive else { return }
        task?.cancel()
        finished = []
        blocks = []
        segments = [:]
        done = 0
        state = .running
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self, !Task.isCancelled else { return }
            if await load() {
                _ = try? await bridge?.eval("window.__yTr.mode('\(show)')")
                await pump()
            } else {
                state = .partial(upTo: nil, message: "The chapter isn't on screen yet.")
            }
        }
    }

    /// The reader's position moved: the next round of work starts a few paragraphs ahead of it.
    func positionChanged(block: Int) {
        position = block
    }

    // MARK: Work

    private func load() async -> Bool {
        _ = try? await bridge?.eval(NovelTranslationScript.install)
        guard let json = try? await bridge?.eval("window.__yTr.collect()") as? String,
              let data = json.data(using: .utf8),
              let items = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]], !items.isEmpty
        else { return false }
        blocks = items.compactMap { o in
            guard let i = (o["index"] as? NSNumber)?.intValue, let tag = o["tag"] as? String,
                  let text = o["text"] as? String, let html = o["html"] as? String else { return nil }
            return TranslationBookBlock(index: i, tag: tag, text: text, html: html)
        }
        segments = [:]
        for (index, segment) in TranslationBooks.segments(blocks) {
            if let segment {
                segments[index] = segment
            }
        }
        total = segments.count
        return true
    }

    private func pump() async {
        let prefs = TranslationPreferences.shared
        let translator: Translator
        switch TranslationService.shared.translator(prefs) {
        case let .success(t): translator = t
        case let .failure(e):
            state = .partial(upTo: nil, message: TranslationService.sentence(e))
            task = nil
            return
        }
        let from = prefs.source
        let to = prefs.target
        while !Task.isCancelled {
            var window = TranslationBooks.aheadWindow(blocks, position: position, done: finished, k: prefs.booksAhead)
            if window.isEmpty {
                // The window is done: the rest of the chapter follows in order, a screenful at a time.
                let rest = blocks.map(\.index).filter { segments[$0] != nil && !finished.contains($0) }
                window = Array(rest.prefix(12))
            }
            if window.isEmpty {
                break
            }
            let texts = window.map { segments[$0]?.text ?? "" }
            let outcome = await translator.translate(texts: texts, source: from, target: to, kind: .book)
            if Task.isCancelled {
                return
            }
            var patch: [String: String] = [:]
            for (k, index) in window.enumerated() {
                guard let t = outcome.texts[k], let segment = segments[index] else { continue }
                patch["\(index)"] = TranslationSegments.restore(segment, translated: t, format: .html)
                finished.insert(index)
            }
            done = finished.count
            if !patch.isEmpty, let data = try? JSONSerialization.data(withJSONObject: patch),
               let text = String(data: data, encoding: .utf8),
               let literal = try? JSONSerialization.data(withJSONObject: text, options: .fragmentsAllowed),
               let quoted = String(data: literal, encoding: .utf8) {
                _ = try? await bridge?.eval("window.__yTr.mode('\(show)'); window.__yTr.set(\(quoted))")
            }
            if let failure = outcome.failure {
                let first = blocks.map(\.index).first { segments[$0] != nil && !finished.contains($0) }
                state = .partial(upTo: first.map { $0 + 1 }, message: TranslationService.sentence(failure))
                task = nil
                return
            }
        }
        if !Task.isCancelled {
            state = .done
            task = nil
        }
    }
}

/// Translate chapter: the languages and engine, then Start.
struct NovelTranslateSheet: View {
    let model: NovelReaderModel
    @Environment(\.dismiss) private var dismiss
    @Bindable private var prefs = TranslationPreferences.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TranslationOptionsCard(prefs: prefs)
                    Text("Show").font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                    Picker("Show", selection: $prefs.booksShow) {
                        Text("Original").tag("original")
                        Text("Translated").tag("translated")
                        Text("Side by side").tag("both")
                    }
                    .pickerStyle(.segmented)
                    Text(
                        "Translates the paragraphs you are reading and \(prefs.booksAhead) ahead, then the rest of the chapter."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                    Button {
                        model.translation.start()
                        dismiss()
                    } label: {
                        Text("Translate chapter")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(Color.accentColor, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("translate.start")
                }
                .padding(16)
            }
            .navigationTitle("Translate chapter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .appleTranslationHost()
        .presentationDetents([.medium, .large])
    }
}

/// A line over the page while a chapter translates, and the partial banner with Retry.
struct NovelTranslationBanner: View {
    let model: NovelReaderModel

    var body: some View {
        let t = model.translation
        switch t.state {
        case .off:
            EmptyView()
        case .running:
            pill {
                ProgressView().controlSize(.small)
                Text("Translating the next paragraphs…").font(.footnote)
            }
        case .done:
            EmptyView()
        case let .partial(upTo, message):
            pill {
                VStack(alignment: .leading, spacing: 2) {
                    Text(upTo.map { "Translated up to paragraph \($0)" } ?? "Not translated")
                        .font(.footnote.weight(.semibold))
                    Text(message).font(.caption).opacity(0.8).lineLimit(2)
                }
                Button("Retry") { t.retry() }.font(.footnote.weight(.semibold))
                Button("Stop") { t.stop() }.font(.footnote)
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
            .padding(.bottom, 8)
    }
}
