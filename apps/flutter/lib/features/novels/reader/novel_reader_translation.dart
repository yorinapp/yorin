/// Translating a chapter in the book reader (docs/translation-engine.md, Books). The reader is the shared web page;
/// its paragraphs are the `[data-b]` elements of `#nr-flow`. The host reads them, translates them with the shared
/// core (the paragraph in view and a few ahead first) and puts the result into the page: Original, Translated or
/// Side by side, without touching the bundled reader.
library;

import 'dart:async';
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../data/translation/book_translation.dart';
import '../../../data/translation/translation_engines.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../domain/translation/layout.dart';
import '../../../app/router.dart' show rootNavigatorKey;
import '../../../l10n/l10n.dart';
import '../../translation/translate_sheet.dart';
import '../../translation/translation_ui.dart';
import 'novel_reader_web.dart';

enum NovelTranslationStatus { idle, running, partial, done }

/// The page side, as scripts. `window.__yorinTr` keeps the originals and applies a mode to a set of paragraphs.
abstract final class NovelTranslationScripts {
  /// The paragraphs of the chapter: `[{i, tag, text, html}]`.
  static const blocks = r'''(function(){
var flows=document.querySelectorAll('.nr-flow');var flow=document.getElementById('nr-flow');
if(!flow)return '[]';
if(flows.length>1){var mid=window.innerHeight/2;
for(var f=0;f<flows.length;f++){var fr=flows[f].getBoundingClientRect();if(fr.top<=mid&&fr.bottom>mid){flow=flows[f];break;}}}
window.__yorinTr=window.__yorinTr||{mode:'translated'};window.__yorinTr.flow=flow;
var out=[];var els=flow.querySelectorAll('[data-b]');
for(var k=0;k<els.length;k++){var e=els[k];var t=e.tagName.toLowerCase();
if(t==='figure')t='img';
var html=e._yo!==undefined?e._yo:e.innerHTML;
var c=e.cloneNode(true);var brs=c.querySelectorAll('br');for(var j=0;j<brs.length;j++)brs[j].replaceWith('\n');
out.push({i:Number(e.dataset.b),tag:t,text:c.textContent||'',html:t==='img'||t==='hr'?'':html});}
return JSON.stringify(out);})()''';

  /// The index of the first paragraph on the page in view.
  static const position = r'''(function(){
var flow=(window.__yorinTr&&window.__yorinTr.flow)||document.getElementById('nr-flow');if(!flow)return '0';
var els=flow.querySelectorAll('[data-b]');
for(var k=0;k<els.length;k++){var r=els[k].getBoundingClientRect();
if(r.width>0&&r.right>0&&r.left<window.innerWidth&&r.bottom>0&&r.top<window.innerHeight)return String(els[k].dataset.b);}
return '0';})()''';

  static String apply(Map<int, String> items, String mode, {required bool rtl}) {
    final data = jsonEncode([for (final e in items.entries) [e.key, e.value]]);
    return '''(function(items,mode,rtl){
var flow=(window.__yorinTr&&window.__yorinTr.flow)||document.getElementById('nr-flow');if(!flow)return;
window.__yorinTr=window.__yorinTr||{mode:'translated'};
window.__yorinTr.mode=mode;window.__yorinTr.rtl=rtl;
function show(e){if(e._yt===undefined)return;
if(e._yo===undefined)e._yo=e.innerHTML;
var m=window.__yorinTr.mode;
if(m==='original'){e.innerHTML=e._yo;e.removeAttribute('data-y-dir');}
else if(m==='both'){e.removeAttribute('dir');e.innerHTML=(window.__yorinTr.rtl?'<span class="y-tr" dir="rtl" style="display:block">'+e._yt+'</span>':e._yt)+'<span style="display:block;opacity:.55;font-size:.88em;margin-top:.35em">'+e._yo+'</span>';}
else{e.innerHTML=e._yt;if(window.__yorinTr.rtl)e.setAttribute('dir','rtl');}}
for(var k=0;k<items.length;k++){var e=flow.querySelector('[data-b="'+items[k][0]+'"]');if(!e)continue;e._yt=items[k][1];show(e);}
var all=document.querySelectorAll('.nr-flow [data-b]');for(var j=0;j<all.length;j++)show(all[j]);
window.dispatchEvent(new Event('resize'));
})($data,${jsonEncode(mode)},${rtl ? 'true' : 'false'});''';
  }

  /// Switches every translated paragraph to [mode] without new text.
  static String setMode(String mode, {required bool rtl}) => apply(const {}, mode, rtl: rtl);
}

/// The translation of the chapter on view.
class NovelReaderTranslation extends ChangeNotifier {
  NovelReaderTranslation({required this.host, required this.bridge});

  final NovelTranslationHost host;
  final NovelReaderBridge bridge;

  NovelTranslationStatus status = NovelTranslationStatus.idle;
  int translated = 0;
  int total = 0;
  int? upToBlock;
  TranslationException? error;
  String from = 'auto';
  String to = 'en';
  String mode = 'online';
  String _show = 'translated';
  int _run = 0;
  bool _sticky = false;
  bool _disposed = false;

  /// What is on the page: nothing, the translation, the original or both.
  String get shown => status == NovelTranslationStatus.idle ? 'original' : _show;

  /// The page's text is the translation, so the reading position no longer matches the book's text.
  bool get replacesText => status != NovelTranslationStatus.idle && _show != 'original';

  bool get running => status == NovelTranslationStatus.running;
  bool get hasTranslation => status != NovelTranslationStatus.idle;

  bool get _rtl => host.rtl(to);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> translateChapter({required String from, required String to, required String mode}) async {
    final run = ++_run;
    this
      ..from = from
      ..to = to
      ..mode = mode
      ..error = null
      ..upToBlock = null
      ..translated = 0
      ..total = 0
      ..status = NovelTranslationStatus.running;
    _show = host.show();
    _sticky = true;
    _notify();
    try {
      final raw = await bridge.evaluate(NovelTranslationScripts.blocks);
      if (run != _run) return;
      final list = raw == null ? const <Object?>[] : (jsonDecode(raw) as List<Object?>);
      final blocks = [
        for (final b in list.whereType<Map<String, dynamic>>())
          TranslationBookBlock((b['i'] as num).toInt(), b['tag'] as String, b['text'] as String, b['html'] as String),
      ];
      if (blocks.isEmpty) {
        status = NovelTranslationStatus.idle;
        _notify();
        return;
      }
      total = bookSegments(blocks).where((s) => s.segment != null).length;
      final position = int.tryParse(await bridge.evaluate(NovelTranslationScripts.position) ?? '') ?? 0;
      if (run != _run) return;
      final engine = await host.engineFor(mode);
      if (run != _run) return;
      final outcome = await host.books.translate(
        engine: engine,
        blocks: blocks,
        source: from,
        target: to,
        position: position,
        ahead: host.ahead(),
        isCancelled: () => run != _run,
        onBlocks: (done) {
          if (run != _run) return;
          translated += done.length;
          bridge.run(NovelTranslationScripts.apply(done, _show, rtl: _rtl));
          _notify();
        },
      );
      if (run != _run) return;
      if (outcome.complete) {
        status = NovelTranslationStatus.done;
      } else if (!outcome.cancelled) {
        status = NovelTranslationStatus.partial;
        error = outcome.error;
        upToBlock = outcome.upToBlock;
      }
    } on TranslationException catch (e) {
      if (run != _run) return;
      status = NovelTranslationStatus.partial;
      error = e;
      upToBlock = 0;
    } on Object {
      if (run != _run) return;
      status = NovelTranslationStatus.idle;
    }
    _notify();
  }

  Future<void> retry() => translateChapter(from: from, to: to, mode: mode);

  /// Stops a running translation; what is translated stays on the page.
  void stop() {
    if (!running) return;
    _run++;
    status = translated > 0 ? NovelTranslationStatus.partial : NovelTranslationStatus.idle;
    _notify();
  }

  void setShow(String value) {
    if (!hasTranslation) return;
    _show = value;
    host.setShow(value);
    bridge.run(NovelTranslationScripts.setMode(value, rtl: _rtl));
    _notify();
  }

  /// A chapter was opened: the page is new, so nothing is translated yet. A reader who translated a chapter gets the
  /// next one translated too (from the cache when it was done before).
  void chapterOpened() {
    _run++;
    final again = _sticky;
    status = NovelTranslationStatus.idle;
    translated = 0;
    total = 0;
    error = null;
    upToBlock = null;
    _notify();
    if (again) {
      final run = _run;
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (!_disposed && run == _run && status == NovelTranslationStatus.idle) {
          unawaited(translateChapter(from: from, to: to, mode: mode));
        }
      });
    }
  }

  /// Stops and forgets: "Show original" for good.
  void clear() {
    _run++;
    _sticky = false;
    bridge.run(NovelTranslationScripts.setMode('original', rtl: false));
    status = NovelTranslationStatus.idle;
    translated = 0;
    _notify();
  }

  Future<void> openSheet(BuildContext context) async {
    // The More menu closes (and the bars with it) before this runs: the context of the menu row is gone by then, so
    // the sheet opens from the app's navigator.
    final host = rootNavigatorKey.currentState?.overlay?.context ?? context;
    final choice = await showTranslateSheet(host, title: host.l10n.translationTranslateChapter);
    if (choice == null) return;
    await translateChapter(from: choice.source, to: choice.target, mode: choice.mode);
  }

  /// The More menu's rows.
  List<YorinMenuEntry> menuEntries(BuildContext context, L10n l10n) {
    if (!hasTranslation) {
      return [YorinMenuAction(label: l10n.translationTranslateChapter, icon: CupertinoIcons.globe, onTap: () => openSheet(context))];
    }
    return [
      if (running) YorinMenuAction(label: l10n.translationStopTranslating, icon: CupertinoIcons.stop_circle, onTap: stop),
      for (final (value, label, icon) in [
        ('translated', l10n.translationBooksTranslated, CupertinoIcons.globe),
        ('original', l10n.translationBooksOriginal, CupertinoIcons.doc_text),
        ('both', l10n.translationBooksBoth, CupertinoIcons.rectangle_grid_1x2),
      ])
        YorinMenuAction(label: label, icon: icon, selected: _show == value, onTap: () => setShow(value)),
      YorinMenuAction(label: l10n.translationTranslateChapter, icon: CupertinoIcons.arrow_2_circlepath, onTap: () => openSheet(context)),
      YorinMenuAction(label: l10n.translationShowOriginalRow, icon: CupertinoIcons.xmark_circle, onTap: clear),
    ];
  }

  @override
  void dispose() {
    _disposed = true;
    _run++;
    host.release();
    super.dispose();
  }
}

/// "Translating… 12 of 80" or "Translated up to paragraph 14", with Retry and Try another way.
class NovelTranslationBanner extends StatelessWidget {
  const NovelTranslationBanner({super.key, required this.translation});

  final NovelReaderTranslation translation;

  @override
  Widget build(BuildContext context) {
    final t = translation;
    if (t.status != NovelTranslationStatus.running && t.status != NovelTranslationStatus.partial) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final partial = t.status == NovelTranslationStatus.partial;
    final text = partial
        ? [
            l10n.translationUpToParagraph((t.upToBlock ?? 0) + 1),
            if (t.error != null) translationErrorText(l10n, t.error!),
          ].join('\n')
        : '${l10n.translationTranslating} ${l10n.translationProgress(t.translated, t.total)}';
    const white = Color(0xFFFFFFFF);
    Widget action(String title, VoidCallback onTap) => CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      minimumSize: const Size(0, 30),
      color: white.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(100),
      onPressed: onTap,
      child: Text(title, style: const TextStyle(color: white, fontSize: 14)),
    );
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xE6202024), borderRadius: BorderRadius.circular(14)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            spacing: 10,
            children: [
              if (partial)
                const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 16, color: CupertinoColors.systemYellow)
              else
                const CupertinoActivityIndicator(color: white),
              Expanded(child: Text(text, style: const TextStyle(color: white, fontSize: 14, decoration: TextDecoration.none, fontWeight: FontWeight.w400))),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              if (partial) action(l10n.commonRetry, t.retry) else action(l10n.translationStopTranslating, t.stop),
              if (partial) action(l10n.translationTryAnother, () => t.openSheet(context)),
            ],
          ),
        ],
      ),
    );
  }
}
