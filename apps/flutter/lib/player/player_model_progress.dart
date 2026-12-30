part of 'player_model.dart';

/// Resume, progress writes, watched, skip segments, up next, the sleep timer and the volume boost.
extension PlayerModelProgress on PlayerModel {
  /// The "Next episode" pill shows in the last 75 s.
  static const nextPillWindowMs = 75000;
  static const upNextSeconds = 5;

  // MARK: Ticks

  void tick(int position, int buffered) {
    clock.update(position: position, buffered: buffered);
    if (isPlaying) {
      final delta = position - lastTickMs;
      if (delta > 0 && delta < 3000) watchedSinceWriteMs += delta;
    }
    lastTickMs = position;
    final secondChanged = position ~/ 1000 != positionMs ~/ 1000;
    if (secondChanged) positionMs = position;
    evaluatePosition(position);
    prefetchIfNeeded(position);
    checkSleepTimer();
    persistProgress(force: false);
    if (secondChanged) changed();
  }

  /// Segments whose mode isn't Off.
  List<SkipSegment> get activeSkips => [
    for (final s in skips)
      if (settings.skipModeFor(s.type) != SkipMode.off) s,
  ];

  /// Skips, pills and the watched mark for [position].
  void evaluatePosition(int position) {
    final toggles = settings.skipToggles;
    final pending = !resumeVerified;
    final segments = activeSkips;
    final auto = SkipLogic.autoSkipAt(
      positionMs: position,
      segments: segments,
      toggles: toggles,
      firedStarts: firedSkipStarts,
      resumePending: pending,
    );
    if (auto != null) {
      firedSkipStarts.add(auto.startMs);
      unawaited(engine.seek(Duration(milliseconds: auto.endMs)));
      showSkipUndo(SkipUndo(type: auto.type, fromMs: position, segmentStartMs: auto.startMs));
      return;
    }
    final pill = SkipLogic.pillSegment(
      positionMs: position,
      segments: segments,
      toggles: toggles,
      firedStarts: firedSkipStarts,
      resumePending: pending,
    );
    final showNext =
        nextEpisode != null &&
        durationMs > 0 &&
        durationMs - position <= nextPillWindowMs &&
        upNextCountdown == null &&
        pill == null;
    if (pill != skipPill || showNext != showNextPill) {
      skipPill = pill;
      showNextPill = showNext;
      changed();
    }
    checkWatched(position);
  }

  /// Jumps past the pill's segment.
  void skipCurrentSegment() {
    final segment = skipPill;
    if (segment == null) return;
    firedSkipStarts.add(segment.startMs);
    skipPill = null;
    if (SkipLogic.isEnding(segment.type) && nextEpisode != null && segment.endMs >= durationMs - 5000) {
      // An ending that runs to the end: straight to the next episode.
      persistProgress(force: true);
      playNext();
      return;
    }
    seek(segment.endMs);
  }

  // MARK: Watched

  int? get endingStartMs {
    for (final s in skips) {
      if (SkipLogic.isEnding(s.type)) return s.startMs;
    }
    return null;
  }

  void checkWatched(int position) {
    if (watchedFired ||
        !WatchProgressPolicy.isWatched(
          positionMs: position,
          durationMs: durationMs,
          endingStartMs: endingStartMs,
          threshold: settings.watchedThreshold,
        )) {
      return;
    }
    watchedFired = true;
    final index = episodes.indexWhere((e) => e.id == episode.id);
    if (index >= 0) episodes[index] = episodes[index].copyWith(seen: true);
    episode = episode.copyWith(seen: true);
    persistProgress(force: true);
    session.callbacks.onWatched?.call(episode);
    changed();
  }

  // MARK: Progress

  /// Writes position, duration, watch time and the seen mark: every 10 s while playing, and at once on pause, seek,
  /// background, episode change, the watched threshold and close. Incognito writes nothing.
  void persistProgress({required bool force}) {
    final position = streamStarted ? enginePositionMs : 0;
    if (!streamStarted || (position <= 0 && !force)) return;
    final elapsed = deps.now().difference(lastGoodAt).inMilliseconds;
    if (!WatchProgressPolicy.shouldPersist(
      positionMs: position,
      lastGoodMs: lastGoodMs,
      elapsedMs: elapsed,
      durationMs: durationMs,
      userSeeked: userSeeked,
    )) {
      return;
    }
    if (throttle.decide(deps.now(), force: force) is! WriteNow) return;
    lastGoodMs = position;
    lastGoodAt = deps.now();
    userSeeked = false;
    final progress = MediaProgress(
      positionMs: position,
      durationMs: durationMs,
      watchedMs: watchedSinceWriteMs,
      markSeen: watchedFired,
    );
    watchedSinceWriteMs = 0;
    writeProgress(progress, episode);
  }

  void writeProgress(MediaProgress progress, PlayerEpisode target) {
    final index = episodes.indexWhere((e) => e.id == target.id);
    if (index >= 0) {
      episodes[index] = episodes[index].copyWith(positionMs: progress.positionMs, durationMs: progress.durationMs);
    }
    session.callbacks.onProgress?.call(target, progress);
    final store = session.store;
    if (session.incognito || store == null) return;
    final previous = lastWrite;
    lastWrite = () async {
      await previous;
      try {
        await store.saveProgress(target.id, progress);
      } on Object {
        // A failed write is retried by the next one.
      }
    }();
  }

  /// Waits for queued progress writes (tests, and closing).
  Future<void> flushWrites() => lastWrite;

  void resetProgressState() {
    throttle = ProgressWriteThrottle(interval: const Duration(seconds: 10));
    watchedFired = false;
    lastGoodMs = 0;
    lastGoodAt = deps.now();
    userSeeked = false;
    watchedSinceWriteMs = 0;
    lastTickMs = 0;
    resumedAtMs = null;
    resumeVerified = true;
  }

  // MARK: Resume

  int resumePosition(PlayerEpisode target) {
    if (settings.resume != ResumeBehavior.automatic) return 0;
    return WatchProgressPolicy.resumePosition(
      savedMs: target.positionMs,
      durationMs: target.durationMs,
      threshold: settings.watchedThreshold,
    );
  }

  /// Some streams ignore the first seek (it lands before the stream can seek); once playing, the position is checked
  /// and the seek repeated once if it is more than 3 s off.
  void verifyResume() {
    if (resumeVerified) return;
    resumeVerified = true;
    final target = pendingStartMs;
    if ((enginePositionMs - target).abs() > 3000) {
      unawaited(engine.seek(Duration(milliseconds: target)));
    }
    // A resumed position counts as a user seek for the jump guard.
    userSeeked = true;
    lastGoodMs = target;
    lastTickMs = target;
    if (announceResume) {
      announceResume = false;
      showResumePill(target);
    }
  }

  void showResumePill(int position) {
    resumedAtMs = position;
    resumePillTimer?.cancel();
    changed();
    if (!autoTimers) return;
    resumePillTimer = Timer(const Duration(seconds: 6), () {
      resumedAtMs = null;
      changed();
    });
  }

  void startOver() {
    resumedAtMs = null;
    resumePillTimer?.cancel();
    seek(0);
  }

  // MARK: Up next

  void episodeEnded() {
    persistProgress(force: true);
    checkWatched(durationMs);
    isPlaying = false;
    showNextPill = false;
    if (sleepTimerStopsAtEnd() || nextEpisode == null || !settings.autoplay) {
      phase = PlayerPhase.ended;
      showControls();
      changed();
      return;
    }
    phase = PlayerPhase.ended;
    upNextCountdown = upNextSeconds;
    upNextTimer?.cancel();
    changed();
    if (!autoTimers) return;
    upNextTimer = Timer.periodic(const Duration(seconds: 1), (_) => tickUpNext());
  }

  /// One second of the "Up next in 5" card; at zero the next episode starts.
  void tickUpNext() {
    final left = upNextCountdown;
    if (left == null) return;
    if (left <= 1) {
      upNextCountdown = null;
      upNextTimer?.cancel();
      changed();
      playNext();
    } else {
      upNextCountdown = left - 1;
      changed();
    }
  }

  void cancelUpNext() {
    upNextTimer?.cancel();
    upNextTimer = null;
    if (upNextCountdown != null) {
      upNextCountdown = null;
      changed();
    }
  }

  void playUpNextNow() {
    cancelUpNext();
    playNext();
  }

  // MARK: Sleep timer

  void setSleepTimer(SleepTimer? timer) {
    sleepTimerTick?.cancel();
    sleepTimer = timer;
    if (timer == null) {
      flash(currentL10n().mediaSleepTimerOff);
      return;
    }
    flash(currentL10n().mediaSleepTimerValue(timer.label(deps.now())));
    if (timer.mode != SleepMode.minutes || !autoTimers) return;
    sleepTimerTick = Timer.periodic(const Duration(seconds: 1), (_) {
      checkSleepTimer();
      if (sleepTimer == null) sleepTimerTick?.cancel();
    });
  }

  /// Pauses once the minutes run out.
  void checkSleepTimer() {
    final timer = sleepTimer;
    if (timer == null || !timer.isDue(deps.now())) return;
    sleepTimer = null;
    sleepTimerTick?.cancel();
    pause();
    flash(currentL10n().mediaSleepTimerPaused);
  }

  /// At an episode's end: true when the timer stops playback here (no up next).
  bool sleepTimerStopsAtEnd() {
    final timer = sleepTimer;
    if (timer == null) return false;
    final stop = timer.episodeEnded();
    if (stop) {
      sleepTimer = null;
      flash(currentL10n().mediaSleepTimerStopped);
    }
    return stop;
  }

  // MARK: Auto-skip Undo

  void showSkipUndo(SkipUndo undo) {
    skipUndo = undo;
    skipUndoTimer?.cancel();
    changed();
    if (!autoTimers) return;
    skipUndoTimer = Timer(const Duration(seconds: 5), () {
      skipUndo = null;
      changed();
    });
  }

  /// Back to where the skip jumped from; the segment stays marked, so it isn't skipped again.
  void undoSkip() {
    final undo = skipUndo;
    if (undo == null) return;
    skipUndo = null;
    skipUndoTimer?.cancel();
    seek(undo.fromMs);
  }

  // MARK: Volume boost

  bool get canBoostVolume => settings.volumeBoost && engine.supportsVolumeBoost;

  void setVolumeBoost(double value) {
    volumeBoost = canBoostVolume ? value.clamp(1.0, 2.0) : 1;
    unawaited(engine.setVolume(100 * volumeBoost));
    changed();
  }

  /// Up/down on a keyboard: system volume first, then the boost above it.
  Future<void> nudgeVolume(double delta) async {
    final system = await platform.levels.volume();
    final level = system + (volumeBoost - 1);
    final upper = canBoostVolume ? 2.0 : 1.0;
    final target = (level + delta).clamp(0.0, upper);
    await platform.levels.setVolume(target < 1 ? target : 1);
    setVolumeBoost(target > 1 ? target : 1);
    flash(currentL10n().mediaVolumePercent((target * 100).round()));
  }

  /// N: the next episode.
  void keyNext() {
    if (nextEpisode == null) {
      flash(currentL10n().mediaNoNextEpisode);
      return;
    }
    playUpNextNow();
  }

  /// S: the skip pill's segment, else 85 s ahead.
  void keySkip() {
    if (skipPill != null) {
      skipCurrentSegment();
    } else {
      seekBy(85000);
      flash(currentL10n().mediaPlus85s);
    }
  }
}
