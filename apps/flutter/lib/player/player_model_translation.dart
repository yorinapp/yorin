part of 'player_model.dart';

enum SubtitleTranslationStatus { idle, running, partial, done }

/// The state of "Translate…" in the subtitle menu: what is running, how far it got and why it stopped.
class SubtitleTranslationState {
  SubtitleTranslationStatus status = SubtitleTranslationStatus.idle;
  int runId = 0;

  /// The track being translated and the choice, kept so Retry runs the same job.
  SubtitleRef? source;
  String from = 'auto';
  String to = 'en';
  String mode = 'online';
  int translatedCues = 0;
  int totalCues = 0;

  /// Where the translated stretch ends when [status] is partial.
  int? upToMs;
  TranslationException? error;

  /// The translated track added to the player's custom tracks.
  SubtitleRef? output;
  String? latestFile;
  String? latestExtension;
  DateTime lastWrite = DateTime.fromMillisecondsSinceEpoch(0);

  bool get running => status == SubtitleTranslationStatus.running;
}

extension PlayerModelTranslation on PlayerModel {
  /// Whether "Translate…" can be offered.
  bool get canTranslateSubtitles => deps.translation != null;

  /// The track "Translate…" starts from: the shown one when it is a file, else the first listed text track.
  SubtitleRef? get translatableSubtitle {
    final shown = selectedSubtitle;
    if (shown != null && SubtitleSelection.embeddedId(shown) == null && shown != subtitleTranslation.output) return shown;
    for (final t in allSubtitleTracks) {
      if (SubtitleSelection.embeddedId(t) == null && t != subtitleTranslation.output) return t;
    }
    return null;
  }

  void cancelSubtitleTranslation() {
    final st = subtitleTranslation;
    st.runId++;
    st.status = SubtitleTranslationStatus.idle;
    st.output = null;
  }

  /// Translates [source] cue by cue and shows the result as a new track named "Language (translated)".
  Future<void> translateSubtitle(
    SubtitleRef source, {
    required String from,
    required String to,
    required String mode,
    bool fromPosition = true,
    int? startAtMs,
  }) async {
    final host = deps.translation;
    if (host == null) return;
    final st = subtitleTranslation;
    final run = ++st.runId;
    st
      ..status = SubtitleTranslationStatus.running
      ..source = source
      ..from = from
      ..to = to
      ..mode = mode
      ..error = null
      ..upToMs = null
      ..translatedCues = 0
      ..totalCues = 0;
    changed();
    try {
      final loaded = await _subtitleTextFor(source);
      if (st.runId != run) return;
      final engine = await host.engineFor(mode);
      if (st.runId != run) return;
      final startMs = startAtMs ?? (fromPosition ? currentResumePoint : 0);
      final outcome = await host.subtitles.translate(
        engine: engine,
        text: loaded.text,
        format: loaded.format,
        source: from,
        target: to,
        startMs: startMs,
        isCancelled: () => st.runId != run,
        onProgress: (p) => unawaited(_onTranslationProgress(run, p, loaded.extension, host)),
      );
      if (st.runId != run) return;
      st
        ..latestFile = outcome.file
        ..latestExtension = loaded.extension
        ..translatedCues = outcome.complete ? st.totalCues : st.translatedCues;
      await _publishTranslation(run, host, force: true);
      if (st.runId != run) return;
      if (outcome.complete) {
        st
          ..status = SubtitleTranslationStatus.done
          ..upToMs = null;
        flash(currentL10n().translationDoneMessage);
        unawaited(_saveTranslationWithDownload(outcome.file, loaded.extension, to, host));
      } else if (!outcome.cancelled) {
        st
          ..status = SubtitleTranslationStatus.partial
          ..error = outcome.error
          ..upToMs = outcome.upToMs;
      }
    } on TranslationException catch (e) {
      if (st.runId != run) return;
      st
        ..status = SubtitleTranslationStatus.partial
        ..error = e
        ..upToMs ??= startAtMs ?? 0;
    } on Object {
      if (st.runId != run) return;
      flash(currentL10n().mediaCouldNotLoadSubtitles(source.label));
      st.status = SubtitleTranslationStatus.idle;
    }
    changed();
  }

  /// Runs the same job again, from where it stopped; what was translated is in the cache.
  Future<void> retrySubtitleTranslation() {
    final st = subtitleTranslation;
    final source = st.source;
    if (source == null) return Future.value();
    return translateSubtitle(source, from: st.from, to: st.to, mode: st.mode, startAtMs: st.upToMs ?? currentResumePoint);
  }

  Future<({String text, TranslationFormat format, String extension})> _subtitleTextFor(SubtitleRef ref) async {
    final headers = isOwnSubtitle(ref) ? const <String, String>{} : streamHeaders;
    if (HlsSubtitles.isRendition(ref)) {
      final cues = await HlsSubtitles.load(ref.url, (url) => download(url, headers));
      if (cues.isEmpty) throw StateError('no cues');
      return (text: _cuesToSrt(cues), format: TranslationFormat.srt, extension: 'srt');
    }
    final text = SubtitleEncoding.decode(await download(ref.url, headers));
    final format = SubtitleParser.detectFormat(text);
    return switch (format) {
      SubtitleFormat.ass => (text: text, format: TranslationFormat.ass, extension: 'ass'),
      SubtitleFormat.vtt => (text: text, format: TranslationFormat.vtt, extension: 'vtt'),
      SubtitleFormat.srt => (text: text, format: TranslationFormat.srt, extension: 'srt'),
    };
  }

  Future<void> _onTranslationProgress(int run, SubtitleProgress p, String extension, PlayerTranslationHost host) async {
    final st = subtitleTranslation;
    if (st.runId != run) return;
    st
      ..latestFile = p.file
      ..latestExtension = extension
      ..translatedCues = p.translatedCues
      ..totalCues = p.totalCues
      ..upToMs = p.upToMs;
    final start = st.upToMs;
    // The first minutes are ready: show the track, then keep refreshing it as the rest fills in.
    final ready = start == null || st.output != null || p.translatedCues * 4 >= p.totalCues || p.translatedCues >= 30;
    if (ready) await _publishTranslation(run, host);
    changed();
  }

  /// Writes the latest file, adds the track on first use, and reloads it when it is the one showing.
  Future<void> _publishTranslation(int run, PlayerTranslationHost host, {bool force = false}) async {
    final st = subtitleTranslation;
    final text = st.latestFile;
    final ext = st.latestExtension ?? 'srt';
    if (text == null || st.runId != run) return;
    final now = DateTime.now();
    if (!force && now.difference(st.lastWrite) < const Duration(seconds: 4)) return;
    st.lastWrite = now;
    final dir = await host.directory();
    await dir.create(recursive: true);
    final source = st.source;
    final name = '${((source?.url ?? '').hashCode ^ st.to.hashCode ^ st.mode.hashCode).abs()}.${st.to}.$ext';
    final file = File('${dir.path}/$name');
    await file.writeAsString(text, flush: true);
    if (st.runId != run) return;
    final languageName = translationLanguage(st.to)?.name ?? st.to;
    var ref = st.output;
    final isNew = ref == null;
    ref ??= SubtitleRef(
      url: file.uri.toString(),
      label: currentL10n().translationTrackName(languageName),
      lang: st.to,
      format: ext,
    );
    if (isNew) {
      st.output = ref;
      customSubtitles = [...customSubtitles, ref];
    }
    final styled = isStyledSubtitle(ref);
    final showing = selectedSubtitle == ref;
    if (isNew && host.selectWhenReady()) {
      chooseSubtitle(ref);
    } else if (showing && (!styled || force)) {
      selectSubtitle(ref, user: false);
    } else {
      changed();
    }
  }

  /// A downloaded video keeps the translated track beside it, so it plays offline.
  Future<void> _saveTranslationWithDownload(String text, String extension, String to, PlayerTranslationHost host) async {
    if (!host.saveWithDownloads()) return;
    final local = session.localCopy?.call(episode.id) ?? (activeStream != null && isLocalStream(activeStream!) ? activeStream : null);
    if (local == null) return;
    try {
      final path = local.url.startsWith('file:') ? Uri.parse(local.url).toFilePath() : local.url;
      final dot = path.lastIndexOf('.');
      final base = dot > path.lastIndexOf('/') ? path.substring(0, dot) : path;
      await File('$base.$to.translated.$extension').writeAsString(text, flush: true);
      flash(currentL10n().translationSubtitleSaved);
    } on Object {
      // A read-only folder just means the translation isn't kept; the cache still has it.
    }
  }

  /// Tracks saved beside a downloaded video by [_saveTranslationWithDownload], listed as custom tracks.
  Future<void> loadTranslatedSidecars(MediaStream stream) async {
    if (!isLocalStream(stream)) return;
    try {
      final path = stream.url.startsWith('file:') ? Uri.parse(stream.url).toFilePath() : stream.url;
      final dot = path.lastIndexOf('.');
      final base = dot > path.lastIndexOf('/') ? path.substring(0, dot) : path;
      final folder = File(path).parent;
      final prefix = base.substring(base.lastIndexOf('/') + 1);
      final found = <SubtitleRef>[];
      await for (final f in folder.list()) {
        final name = f.path.substring(f.path.lastIndexOf('/') + 1);
        final m = RegExp('^${RegExp.escape(prefix)}\\.([A-Za-z-]+)\\.translated\\.(srt|vtt|ass)\$').firstMatch(name);
        if (f is! File || m == null) continue;
        final to = m.group(1)!;
        found.add(SubtitleRef(
          url: f.uri.toString(),
          label: currentL10n().translationTrackName(translationLanguage(to)?.name ?? to),
          lang: to,
          format: m.group(2),
        ));
      }
      if (found.isEmpty) return;
      customSubtitles = [...customSubtitles.where((c) => !found.any((f) => f.url == c.url)), ...found];
      changed();
    } on Object {
      // No folder to read: nothing to list.
    }
  }
}

String _cuesToSrt(List<SubtitleCue> cues) {
  String stamp(int ms) {
    String two(int n) => n.toString().padLeft(2, '0');
    final h = ms ~/ 3600000, m = (ms % 3600000) ~/ 60000, s = (ms % 60000) ~/ 1000, f = ms % 1000;
    return '${two(h)}:${two(m)}:${two(s)},${f.toString().padLeft(3, '0')}';
  }

  final out = StringBuffer();
  for (var i = 0; i < cues.length; i++) {
    out
      ..writeln(i + 1)
      ..writeln('${stamp(cues[i].startMs)} --> ${stamp(cues[i].endMs)}')
      ..writeln(cues[i].text)
      ..writeln();
  }
  return out.toString();
}
