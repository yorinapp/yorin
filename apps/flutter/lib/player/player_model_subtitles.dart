part of 'player_model.dart';

/// Qualities, audio, sub/dub, subtitles and skip times for the active stream.
extension PlayerModelTracks on PlayerModel {
  // MARK: Sub / dub

  String get memoryKey => TitleTrackMemory.key(mediaId: session.mediaId, title: session.title);

  /// The kind playback aims for: a switch made in this player, else the title's remembered choice, else what the show
  /// page passed, else the default from Settings.
  StreamKind? get wantedKind =>
      kindOverride ?? trackMemory.kind(memoryKey) ?? session.preferredKind ?? settings.preferredKind;

  /// What is playing now, for the quick switch: the selected audio track of a stream with both, else the stream's
  /// kind, else the choice.
  StreamKind get currentKind {
    if (audioTracksOfferBoth && selectedAudioId != null) {
      final tracks = audioTracks;
      final index = audioOptions.indexWhere((o) => o.id == selectedAudioId);
      if (index >= 0) {
        final kind = SubDubChoice.kindOf(tracks[index]);
        if (kind != null) return kind;
      }
    }
    final active = activeStream;
    if (active != null && !SubDubChoice.isMultiAudio(active)) {
      final kind = SubDubChoice.effectiveKind(active);
      if (kind != StreamKind.unknown) return kind;
    }
    return wantedKind ?? StreamKind.unknown;
  }

  /// The title's choice changes here, for this player and every later one.
  void rememberKind(StreamKind kind) {
    kindOverride = kind;
    trackMemory.setKind(kind, memoryKey);
  }

  /// The streams for [target] in the wanted kind. When the source has none of that kind (or fails on it), the other
  /// kind plays and [notify] leaves a notice for the load: "Dub not available for this episode, playing Sub".
  Future<List<MediaStream>> resolveStreams(PlayerEpisode target, {bool notify = true}) async {
    final byKind = session.resolveKind;
    if (byKind == null) return session.resolve(target);
    final wanted = wantedKind;
    if (wanted != StreamKind.sub && wanted != StreamKind.dub) return byKind(target, wanted);
    Object? firstError;
    try {
      final list = await byKind(target, wanted);
      if (list.isNotEmpty) return list;
    } on Object catch (error) {
      firstError = error;
    }
    final other = wanted == StreamKind.dub ? StreamKind.sub : StreamKind.dub;
    List<MediaStream> list;
    try {
      list = await byKind(target, other);
    } on Object {
      list = const [];
    }
    if (list.isEmpty) {
      if (firstError != null) throw firstError;
      return const [];
    }
    if (notify) {
      kindNotice = '${SubDubChoice.title(wanted!)} not available for this episode, playing ${SubDubChoice.title(other)}';
    }
    return list;
  }

  /// Tells the viewer when the first stream isn't the kind they chose.
  void announceKindFallback(MediaStream playing) {
    final notice =
        kindNotice ??
        (session.kind == PlayerMediaKind.anime
            ? SubDubChoice.fallbackNotice(wanted: wantedKind, playing: playing)
            : null);
    kindNotice = null;
    if (notice != null) flash(notice);
  }

  // MARK: Audio tracks

  List<AudioTrack> get audioTracks => [
    for (var i = 0; i < audioOptions.length; i++)
      AudioTrack(id: i, language: audioOptions[i].language, name: audioOptions[i].name),
  ];

  /// The loaded anime stream has the original audio and a dub: the quick switch changes track, not stream.
  bool get audioTracksOfferBoth =>
      session.kind == PlayerMediaKind.anime && SubDubChoice.tracksOfferBoth(audioTracks);

  /// Dub languages in order: the viewer's subtitle languages (what they read is what they want to hear), then English.
  List<String> get dubLanguages => [
    ...settings.subtitleLanguages.where((l) => !MediaLanguage.matches(l, 'ja')),
    'en',
  ];

  /// The audio track the title's choice asks for, null to keep the stream's.
  String? kindAudioTrack(StreamKind? kind) {
    final index = SubDubChoice.audioTrack(audioTracks, kind: kind, dubLanguages: dubLanguages);
    return index == null || index >= audioOptions.length ? null : audioOptions[index].id;
  }

  void applyKindToAudio(StreamKind kind) {
    final id = kindAudioTrack(kind);
    if (id == null || id == selectedAudioId) return;
    selectAudio(id);
  }

  /// Sub turns the preferred subtitles on, dub turns them off (unless the title remembers a language).
  void applyKindToSubtitles(StreamKind kind) {
    subtitleUserChosen = false;
    final result = SubtitleSelection.pick(
      tracks: allSubtitleTracks,
      kind: kind,
      memory: trackMemory.choice(memoryKey),
      preferred: settings.subtitleLanguages,
    );
    switch (result.pick) {
      case PickTrack(:final ref):
        if (ref != selectedSubtitle) selectSubtitle(ref, user: false);
      case PickOff() || PickNone():
        if (selectedSubtitle != null) selectSubtitle(null, user: false);
    }
  }

  void selectAudio(String id) {
    final track = engine.state.tracks.where((t) => t.kind == PlayerTrackKind.audio && t.id == id).firstOrNull;
    if (track != null) unawaited(engine.selectTrack(track));
    selectedAudioId = id;
    changed();
  }

  /// The viewer's audio choice, remembered for the title.
  void chooseAudio(String id) {
    selectAudio(id);
    final option = audioOptions.where((o) => o.id == id).firstOrNull;
    if (option == null) return;
    trackMemory.update(memoryKey, (choice) {
      choice.audioName = option.name;
      choice.audioLang = option.language;
    });
  }

  // MARK: Qualities

  void loadTracks(MediaStream stream, int token) {
    if (stream.skips.isNotEmpty) skips = SkipLogic.sanitize(stream.skips, durationMs);
    hlsSubtitles = [];
    refreshSubtitleTracks();
    applyDefaultSubtitle();
    unawaited(loadTranslatedSidecars(stream));
    if (stream.container != StreamContainer.hls) {
      qualities = [];
      return;
    }
    unawaited(loadQualities(stream, token));
  }

  Future<void> loadQualities(MediaStream stream, int token) async {
    try {
      final data = await download(stream.url, stream.headers);
      if (token != loadToken) return;
      final playlist = HlsMasterParser.parse(utf8.decode(data, allowMalformed: true), baseUrl: stream.url);
      final renditions = HlsSubtitles.refs(playlist);
      if (renditions.isNotEmpty) {
        hlsSubtitles = renditions;
        final before = subtitleTracks;
        refreshSubtitleTracks();
        if (!listEquals(before, subtitleTracks) && selectedSubtitle == null && !subtitleUserChosen) {
          applyDefaultSubtitle();
        }
      }
      if (!playlist.isMaster || playlist.variants.length <= 1) {
        qualities = [];
        changed();
        return;
      }
      qualities = PlayerQuality.options(playlist);
      final preferred = settings.defaultQualityFor(cellular: lastCellular);
      final match = preferred == null ? null : closestQuality(preferred);
      if (match != null && quality.isAuto) {
        quality = match;
        // The engine picks its variant when the stream opens, and this one opened before its playlist was read:
        // open it again with the cap, where it stands (not for the best variant, which the cap would not change).
        final best = qualities.where((q) => !q.isAuto && q.height != null).firstOrNull;
        if (openedCap != match.bandwidth && match != best) unawaited(applyQuality(reload: true));
      }
      changed();
    } on Object {
      // No master playlist to read: the stream plays as it is.
    }
  }

  PlayerQuality? closestQuality(int height) {
    PlayerQuality? best;
    for (final q in qualities) {
      if (q.isAuto || q.height == null) continue;
      if (best == null || (q.height! - height).abs() < (best.height! - height).abs()) best = q;
    }
    return best;
  }

  void selectQuality(PlayerQuality choice) {
    quality = choice;
    flash(currentL10n().mediaQualityValue(choice.isAuto ? currentL10n().mediaQualityAuto : choice.label));
    unawaited(applyQuality(reload: true));
    changed();
  }

  /// mpv picks the HLS variant when the stream opens (`hls-bitrate`), so a quality change opens the stream again at the
  /// current position.
  Future<void> applyQuality({required bool reload}) async {
    final stream = activeStream;
    if (!reload || stream == null) return;
    final position = currentResumePoint;
    await load(stream, atMs: position);
  }

  /// Streams of the active kind with their own quality label, for sources that list one stream per quality instead of
  /// an adaptive playlist.
  List<MediaStream> get qualityStreams {
    final active = activeStream;
    if (active == null) return const [];
    final seen = <String>{};
    return [
      for (final s in streams)
        if (s.stream.kind == active.kind && s.stream.quality != null && seen.add(s.stream.quality!)) s.stream,
    ];
  }

  // MARK: Skip times

  /// AniSkip, when the title has a MAL id and the stream brought no skip times of its own.
  void fetchSkipTimesIfNeeded() {
    final malId = session.malId;
    if (skips.isNotEmpty || malId == null || durationMs <= 0) return;
    final number = episode.number.toInt();
    final duration = durationMs;
    final episodeId = episode.id;
    unawaited(() async {
      final lookup = deps.skipTimes ?? (mal, ep, ms) => _aniSkip.skipTimes(malId: mal, episode: ep, durationMs: ms);
      final segments = await lookup(malId, number, duration);
      if (episode.id != episodeId || skips.isNotEmpty) return;
      skips = SkipLogic.sanitize(segments, duration);
      changed();
    }());
  }

  AniSkipClient get _aniSkip => _sharedAniSkip ??= AniSkipClient(http: deps.http);

  // MARK: Subtitles

  /// Every track the viewer can pick: the stream's, the embedded ones, then OpenSubtitles results and the viewer's own
  /// files.
  List<SubtitleRef> get allSubtitleTracks => [
    ...subtitleTracks,
    ...onlineSubtitles.where((o) => !subtitleTracks.any((t) => t.url == o.url)),
    ...customSubtitles,
  ];

  /// Tracks that don't come from the stream's host (online providers, loaded files): fetched without its headers.
  bool isOwnSubtitle(SubtitleRef ref) => onlineSubtitles.contains(ref) || customSubtitles.contains(ref);

  /// The stream's own tracks plus the engine's embedded ones.
  void refreshSubtitleTracks() {
    // An HLS stream's WebVTT renditions are read from its playlist instead (mpv ends playback when one is selected).
    final hls = activeStream?.container == StreamContainer.hls;
    final embedded = [
      for (final t in engine.state.tracks)
        if (t.kind == PlayerTrackKind.subtitle &&
            t != PlayerTrack.off &&
            !_isExternalTrack(t) &&
            !(hls && t.codec?.toLowerCase() == 'webvtt'))
          SubtitleSelection.embeddedRef(id: t.id, name: t.label, lang: t.language),
    ];
    final own = activeStream?.subtitles ?? const <SubtitleRef>[];
    subtitleTracks = [...own, ...hlsSubtitles.where((r) => !own.any((o) => o.url == r.url)), ...embedded];
  }

  /// Tracks the engine added for files we gave it (our own `sub-add`) are listed from [customSubtitles], not here.
  bool _isExternalTrack(PlayerTrack track) => track.external || externalTrackIds.contains(track.id);

  /// Picks the start track for the stream; keeps the current track across stream switches (same label and language)
  /// and leaves a track the viewer chose alone.
  void applyDefaultSubtitle() {
    final current = selectedSubtitle;
    if (current != null) {
      final same = allSubtitleTracks.where((t) => t.label == current.label && t.lang == current.lang).firstOrNull;
      if (same != null) {
        if (same != current || cues == null || !_embeddedShowing(same)) selectSubtitle(same, user: false);
        return;
      }
    }
    if (subtitleUserChosen) return;
    final memory = trackMemory.choice(memoryKey);
    final result = SubtitleSelection.pick(
      tracks: allSubtitleTracks,
      kind: currentKind,
      memory: memory,
      preferred: settings.subtitleLanguages,
    );
    switch (result.pick) {
      case PickTrack(:final ref):
        selectSubtitle(ref, user: false);
      case PickOff() || PickNone():
        selectSubtitle(null, user: false);
    }
    if (result.wantsOnline && settings.onlineSubtitlesAuto && onlineState == OnlineSubtitlesState.idle) {
      unawaited(loadOnlineSubtitles(auto: true));
    }
  }

  /// An embedded ref whose engine track is listed but not the selected one (a new item opened with `sid=no`).
  bool _embeddedShowing(SubtitleRef ref) {
    final id = SubtitleSelection.embeddedId(ref);
    if (id == null) return true;
    final state = engine.state;
    if (!state.tracks.any((t) => t.kind == PlayerTrackKind.subtitle && t.id == id)) return true;
    return state.subtitleId == id;
  }

  /// Audio renditions or embedded subtitles became known.
  void tracksChanged() {
    final state = engine.state;
    audioOptions = [
      for (final t in state.tracks)
        if (t.kind == PlayerTrackKind.audio) PlayerAudioOption(id: t.id, name: t.label, language: t.language),
    ];
    selectedAudioId = state.audioId != null && audioOptions.any((o) => o.id == state.audioId)
        ? state.audioId
        : (audioOptions.isEmpty ? null : audioOptions.first.id);
    if (!audioApplied && audioOptions.isNotEmpty) {
      audioApplied = true;
      final memory = trackMemory.choice(memoryKey);
      final remembered = memory?.audioName != null || memory?.audioLang != null;
      // An anime stream with the original audio and a dub starts on the track of the title's Sub / Dub choice (a track
      // the viewer picked for the title still wins).
      final byKind = audioTracksOfferBoth && !remembered;
      final id = byKind
          ? kindAudioTrack(wantedKind)
          : SubtitleSelection.pickAudio(
              audioOptions,
              memory: memory,
              preference: switch (settings.audioPreference) {
                AudioPreference.original => AudioWant.original,
                AudioPreference.sub => AudioWant.sub,
                AudioPreference.dub => AudioWant.dub,
              },
              preferred: settings.subtitleLanguages,
            );
      if (id != null && id != selectedAudioId) selectAudio(id);
      if (audioTracksOfferBoth && !subtitleUserChosen) applyKindToSubtitles(currentKind);
    }
    final before = subtitleTracks;
    refreshSubtitleTracks();
    // New tracks: pick one if none is selected, and show the selected embedded track again after the engine opened a
    // new item (each open starts with no track).
    if (!listEquals(before, subtitleTracks)) {
      final current = selectedSubtitle;
      if (current == null || !_embeddedShowing(current)) applyDefaultSubtitle();
    }
    changed();
  }

  /// The viewer's subtitle choice (null = off), remembered for the title.
  void chooseSubtitle(SubtitleRef? ref) => selectSubtitle(ref, user: true);

  /// Shows [ref]: embedded tracks through the engine, styled ASS/SSA through the engine too (libass keeps the styling),
  /// the rest downloaded with the stream's headers (some subtitle hosts refuse requests without them) and parsed for
  /// our overlay. null turns subtitles off.
  void selectSubtitle(SubtitleRef? ref, {bool user = true}) {
    selectedSubtitle = ref;
    cues = null;
    legible.reset();
    subtitleOnEngine = false;
    if (user) {
      subtitleUserChosen = true;
      trackMemory.update(memoryKey, (choice) {
        choice.subtitleOff = ref == null;
        choice.subtitleLang = ref?.lang ?? (ref == null ? choice.subtitleLang : null);
        choice.subtitleLabel = ref?.label;
      });
    }
    if (ref == null) {
      unawaited(engine.selectTrack(PlayerTrack.off));
      showSubtitlesOnEngine(false);
      changed();
      return;
    }
    final embedded = SubtitleSelection.embeddedId(ref);
    if (embedded != null) {
      // As iOS `MPVEngine.selectSubtitleOption`: styled and picture tracks are drawn by the engine, plain text comes
      // back as `sub-text` lines for the overlay (the viewer's style, delay and sync).
      final track = engine.state.tracks
          .where((t) => t.kind == PlayerTrackKind.subtitle && t.id == embedded)
          .firstOrNull;
      cues = CueIndex(const []);
      if (track != null) unawaited(engine.selectTrack(track));
      showSubtitlesOnEngine(track?.drawnByEngine ?? false);
      changed();
      return;
    }
    // The overlay (or a file handed to the engine) draws it: the engine's own embedded track stays off.
    unawaited(engine.selectTrack(PlayerTrack.off));
    final styled = isStyledSubtitle(ref);
    showSubtitlesOnEngine(false);
    subtitleOnEngine = styled;
    changed();
    final headers = isOwnSubtitle(ref) ? const <String, String>{} : streamHeaders;
    unawaited(() async {
      try {
        if (HlsSubtitles.isRendition(ref)) {
          final list = await HlsSubtitles.load(ref.url, (url) => download(url, headers));
          if (selectedSubtitle != ref) return;
          cues = CueIndex(list);
          if (list.isEmpty) flash(currentL10n().mediaSubtitlesNoLines(ref.label));
          changed();
          return;
        }
        final data = await download(ref.url, headers);
        if (selectedSubtitle != ref) return;
        // A styled file keeps its look on the engine, also when only its contents say it is ASS/SSA (hosts that serve
        // `.ass` without the extension).
        if (styled || SubtitleParser.detectFormat(SubtitleEncoding.decode(data)) == SubtitleFormat.ass) {
          subtitleOnEngine = true;
          await showOnEngine(data, ref);
          return;
        }
        final document = SubtitleParser.parseBytes(data);
        cues = CueIndex(document.cues);
        if (document.cues.isEmpty) flash(currentL10n().mediaSubtitlesNoLines(ref.label));
        changed();
      } on Object {
        if (selectedSubtitle != ref) return;
        flash(currentL10n().mediaCouldNotLoadSubtitles(ref.label));
      }
    }());
  }

  /// ASS/SSA tracks keep their styling when the engine draws them.
  bool isStyledSubtitle(SubtitleRef ref) {
    final format = (ref.format ?? '').toLowerCase();
    if (format == 'ass' || format == 'ssa') return true;
    final path = (Uri.tryParse(ref.url)?.path ?? ref.url).toLowerCase();
    return path.endsWith('.ass') || path.endsWith('.ssa');
  }

  /// Hands a downloaded ASS/SSA file to the engine; the overlay stays empty.
  Future<void> showOnEngine(List<int> data, SubtitleRef ref) async {
    final name = 'sub-${ref.url.hashCode.abs()}.ass';
    final write =
        deps.writeTemp ??
        (String name, List<int> bytes) async {
          final folder = Directory('${Directory.systemTemp.path}/yorin-subtitles');
          await folder.create(recursive: true);
          final file = File('${folder.path}/$name');
          await file.writeAsBytes(bytes, flush: true);
          return file.path;
        };
    final path = await write(name, data);
    if (selectedSubtitle != ref) return;
    cues = CueIndex(const []);
    final before = {for (final t in engine.state.tracks) t.id};
    await engine.addSubtitle(PlayerSubtitle(url: path, title: ref.label, language: ref.lang, selected: true));
    if (selectedSubtitle != ref) return;
    showSubtitlesOnEngine(true);
    // The track mpv adds for it is ours: it is not listed as an embedded one.
    externalTrackIds.addAll([
      for (final t in engine.state.tracks)
        if (t.kind == PlayerTrackKind.subtitle && !before.contains(t.id)) t.id,
    ]);
    changed();
  }

  /// C on the keyboard: off, or back to the remembered / preferred track.
  void toggleSubtitles() {
    if (selectedSubtitle != null) {
      chooseSubtitle(null);
      flash(currentL10n().mediaSubtitlesOff);
      return;
    }
    final memory = trackMemory.choice(memoryKey);
    final languages = SubtitleSelection.onlineLanguages(memory: memory, preferred: settings.subtitleLanguages);
    SubtitleRef? pick;
    for (final l in languages) {
      pick = SubtitleSelection.best(allSubtitleTracks, l);
      if (pick != null) break;
    }
    pick ??= allSubtitleTracks.firstOrNull;
    if (pick == null) {
      flash(currentL10n().mediaNoSubtitles);
      return;
    }
    chooseSubtitle(pick);
    flash(currentL10n().mediaSubtitlesValue(pick.label));
  }

  void setSubtitleDelay(int ms) {
    subtitleDelayMs = ms.clamp(-30000, 30000);
    syncEngineSubtitleTiming();
    changed();
  }

  /// A new item is open: the engine forgot its external track, and engine changes move a track between the engine and
  /// the overlay. Timing goes to the engine again too.
  void engineSubtitleReady() {
    syncEngineSubtitleTiming();
    final ref = selectedSubtitle;
    if (ref == null || SubtitleSelection.embeddedId(ref) != null) return;
    if (subtitleOnEngine) selectSubtitle(ref, user: false);
  }

  /// Engine-drawn subtitles show with the delay and speed; text for the overlay is taken untimed (the overlay applies
  /// them to its cues), as iOS `MPVEngine.applySubtitleTiming`.
  void syncEngineSubtitleTiming() {
    final drawn = subtitleOnEngine;
    unawaited(engine.setSubtitleTiming(delayMs: drawn ? subtitleDelayMs : 0, skew: drawn ? subtitleSkew : 1));
  }

  /// Whether the engine draws the selected track itself (iOS `MPVEngine.showOnEngine`).
  void showSubtitlesOnEngine(bool drawn) {
    subtitleOnEngine = drawn;
    unawaited(engine.setSubtitleVisible(drawn));
    syncEngineSubtitleTiming();
  }

  /// A line of a plain embedded track as the engine shows it (iOS `PlayerModel.receiveLegible`).
  void receiveLegible(String text, {required int atMs}) {
    final selected = selectedSubtitle;
    if (selected == null || SubtitleSelection.embeddedId(selected) == null || subtitleOnEngine) return;
    legible.receive(text.isEmpty ? const [] : text.split('\n'), atMs: atMs);
    cues = CueIndex(legible.cues);
    changed();
  }

  // MARK: OpenSubtitles

  /// Season and episode for the series URL; movies send neither.
  ({int? season, int? episode}) get onlineEpisodeRef {
    if (session.kind == PlayerMediaKind.movie) return (season: null, episode: null);
    return (season: episode.season ?? 1, episode: episode.number.toInt());
  }

  /// Asks OpenSubtitles once per episode. [auto] also switches to the best result in a wanted language when the viewer
  /// hasn't picked a track.
  Future<void> loadOnlineSubtitles({bool auto = false}) async {
    if (onlineState != OnlineSubtitlesState.idle && onlineState != OnlineSubtitlesState.unavailable) return;
    final episodeId = episode.id;
    onlineState = OnlineSubtitlesState.loading;
    changed();
    var imdb = session.imdbId;
    if (imdb == null && session.externalIds != null) {
      try {
        imdb = (await session.externalIds!())['imdb'];
      } on Object {
        imdb = null;
      }
    }
    if (episode.id != episodeId) return;
    var extra = const <SubtitleRef>[];
    try {
      extra = await session.extraSubtitles?.call(episode) ?? const [];
    } on Object {
      extra = const [];
    }
    if (episode.id != episodeId) return;
    final hasImdb = imdb != null && imdb.isNotEmpty;
    if (!hasImdb && extra.isEmpty) {
      onlineState = OnlineSubtitlesState.unavailable;
      changed();
      return;
    }
    final ref = onlineEpisodeRef;
    final hints = hasImdb && deps.onlineSubtitleSearch == null ? await subtitleFileHints() : null;
    if (episode.id != episodeId) return;
    final search =
        deps.onlineSubtitleSearch ??
        (String id, int? season, int? ep) =>
            OpenSubtitlesAddon(deps.http).subtitles(imdbId: id, season: season, episode: ep, hints: hints);
    List<SubtitleRef> results;
    try {
      results = hasImdb ? await search(imdb, ref.season, ref.episode) : const [];
    } on Object {
      results = const [];
    }
    if (episode.id != episodeId) return;
    results = [...results, ...extra.where((e) => !results.any((r) => r.url == e.url))];
    final languages = SubtitleSelection.onlineLanguages(
      memory: trackMemory.choice(memoryKey),
      preferred: settings.subtitleLanguages,
    );
    onlineSubtitles = sortedOnlineSubtitles(results, languages);
    onlineState = OnlineSubtitlesState.loaded;
    changed();
    if (!auto || subtitleUserChosen) return;
    final current = selectedSubtitle;
    final hasWanted = current != null && languages.any((l) => SubtitleSelection.matches(current, l));
    final best = SubtitleSelection.bestOnline(onlineSubtitles, languages);
    if (!hasWanted && best != null) {
      selectSubtitle(best, user: false);
      flash(currentL10n().mediaSubtitlesValueOpenSubtitles(best.label));
    }
  }

  /// The active stream's file hints for subtitle add-ons: the add-on's file name, else the URL's; the size; the
  /// OpenSubtitles hash the add-on gave (debrid add-ons send it), else one read from a downloaded file (first and last
  /// 64 KiB). Best effort: a read that fails leaves the hash out. A remote file isn't read for it: the HTTP client
  /// would take the whole body from a host that ignores Range.
  Future<SubtitleFileHints?> subtitleFileHints() async {
    final stream = activeStream;
    if (stream == null) return null;
    final filename = stream.filename ?? SubtitleFileHints.filenameFromUrl(stream.url);
    var size = stream.sizeBytes;
    var hash = stream.videoHash;
    if (hash == null) {
      try {
        final uri = Uri.tryParse(stream.url);
        if (uri != null && (uri.scheme == 'file' || isLocalStream(stream))) {
          final file = File(uri.scheme == 'file' ? uri.toFilePath() : stream.url);
          size ??= await file.length();
          final length = size;
          if (length >= OpenSubtitlesHash.chunk) {
            final raf = await file.open();
            try {
              final head = await raf.read(OpenSubtitlesHash.chunk);
              await raf.setPosition(length - OpenSubtitlesHash.chunk);
              final tail = await raf.read(OpenSubtitlesHash.chunk);
              hash = OpenSubtitlesHash.compute(size: length, head: head, tail: tail);
            } finally {
              await raf.close();
            }
          }
        }
      } on Object {
        hash = null;
      }
    }
    final hints = SubtitleFileHints(filename: filename, videoSize: size, videoHash: hash);
    return hints.isEmpty ? null : hints;
  }

  /// OpenSubtitles results in the subtitle languages (all of them with "Show all languages").
  List<SubtitleRef> get shownOnlineSubtitles => SubtitleLanguages.filter(
    onlineSubtitles,
    languages: settings.subtitleLanguages,
    showAll: showAllSubtitleLanguages,
  );

  // MARK: Loaded files

  /// Reads a picked file (a zip gives its first subtitle), keeps a copy in the temporary folder and shows it as
  /// "Custom" plus the file name at once.
  Future<void> loadSubtitleFile(String name, List<int> bytes) async {
    try {
      var data = bytes;
      var fileName = name;
      if (SubtitleFiles.fileExtension(name) == 'zip') {
        final archive = ZipDecoder().decodeBytes(bytes);
        final entry = SubtitleFiles.entryInZip([for (final f in archive.files) f.name]);
        if (entry == null) {
          flash(currentL10n().mediaNoSubtitleFileIn(name));
          return;
        }
        data = archive.files.firstWhere((f) => f.name == entry).readBytes() ?? const [];
        fileName = entry.split('/').last;
      }
      if (!SubtitleFiles.isSupported(fileName) || SubtitleFiles.fileExtension(fileName) == 'zip') {
        flash(currentL10n().mediaNotSubtitleFile(fileName));
        return;
      }
      final folder = Directory('${Directory.systemTemp.path}/yorin-custom-subtitles');
      await folder.create(recursive: true);
      final copy = File('${folder.path}/${DateTime.now().microsecondsSinceEpoch}-$fileName');
      await copy.writeAsBytes(data, flush: true);
      final ref = SubtitleRef(
        url: copy.uri.toString(),
        label: SubtitleFiles.label(fileName),
        lang: SubtitleFiles.language(fileName),
        format: SubtitleFiles.format(fileName),
      );
      customSubtitles = [...customSubtitles, ref];
      chooseSubtitle(ref);
      flash(currentL10n().mediaSubtitlesValue(fileName));
    } on Object {
      flash(currentL10n().mediaCouldNotOpen(name));
    }
  }

  /// "Load file..." from the panel: the platform's picker, then [loadSubtitleFile].
  Future<void> pickSubtitleFile() async {
    final file = await platform.files.pickSubtitleFile();
    if (file == null) {
      flash(currentL10n().mediaPickingFilesUnavailable);
      return;
    }
    await loadSubtitleFile(file.name, file.bytes);
  }

  // MARK: Two-tap sync

  void markSync(SyncMark mark) {
    HapticFeedback.selectionClick();
    final result = syncSession.mark(mark, atMs: enginePositionMs, delayMs: subtitleDelayMs, skew: subtitleSkew);
    if (result == null) {
      changed();
      return;
    }
    subtitleDelayMs = result.delayMs;
    subtitleSkew = result.skew;
    syncEngineSubtitleTiming();
    final sign = result.delayMs >= 0 ? '+' : '−';
    final offset = '$sign${(result.delayMs.abs() / 1000).toStringAsFixed(1)}';
    flash((result.skew - 1).abs() > 0.0005
        ? currentL10n().mediaSubtitlesSyncedSpeed(offset, result.skew.toStringAsFixed(3))
        : currentL10n().mediaSubtitlesSynced(offset));
  }

  void resetSync() {
    syncSession.reset();
    subtitleSkew = 1;
    subtitleDelayMs = 0;
    syncEngineSubtitleTiming();
    changed();
  }

  /// Per episode: the online list, the viewer's pick and the sync points start over; delay and skew stay, since a
  /// title's subtitles tend to be off the same way.
  void resetSubtitleState() {
    onlineSubtitles = [];
    onlineState = OnlineSubtitlesState.idle;
    cancelSubtitleTranslation();
    customSubtitles = [];
    subtitleUserChosen = false;
    audioApplied = false;
    externalTrackIds.clear();
    syncSession.reset();
  }
}

AniSkipClient? _sharedAniSkip;
