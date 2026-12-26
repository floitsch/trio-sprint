import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'card_view.dart';
import 'card_board.dart';
import 'game.dart';
import 'data.dart';
import 'devices.dart';
import 'profile.dart';
import 'statistics.dart';
import 'sync.dart';
import 'leaderboard.dart';
import 'training.dart';
import 'race.dart';
import 'install.dart';
import 'update.dart';
import 'practice.dart';
import 'run_history.dart';
import 'run_timeline.dart';
import 'set_quiz.dart';
import 'daily.dart';
import 'quiz_leaderboard.dart';
import 'quiz_seed.dart';
import 'run_session.dart';
import 'run_scores.dart';
import 'run_ui.dart';

void main() => runApp(const TrioSprintApp());

class TrioSprintApp extends StatelessWidget {
  const TrioSprintApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Trio Sprint',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: 'SetSans',
      scaffoldBackgroundColor: paper,
      colorScheme: ColorScheme.fromSeed(seedColor: accent, surface: paper),
      textTheme: ThemeData.light().textTheme.apply(
        fontFamily: 'SetSans',
        bodyColor: ink,
        displayColor: ink,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: ink,
          foregroundColor: Colors.white,
          minimumSize: const Size(180, 56),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
      ),
    ),
    home: const GameScreen(),
  );
}

class GameScreen extends StatefulWidget {
  const GameScreen({super.key, this.stopwatch, this.launchUri});
  final Stopwatch? stopwatch;
  final Uri? launchUri;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  SetGame game = SetGame();
  PlayerData? player;
  late final Future<void> loading;
  Map<String, String> get launchParameters =>
      (widget.launchUri ?? Uri.base).queryParameters;
  String? pendingSeed;
  String? completedDailySeed;
  bool starting = false;
  int runGeneration = 0;
  bool eligible = false;
  bool privateDailyRun = false;
  bool attemptStorageFailed = false;
  SyncService? syncService;
  Map<String, dynamic>? get currentSavedScore =>
      player?.savedScore(game.seed ?? '');
  bool get submitted => currentSavedScore?['status'] == 'synced';
  void syncChanged() {
    if (mounted) setState(() {});
  }

  final submission = RunScoreSubmission();
  bool get submitting => submission.busy;
  final solutions = <List<int>>[];
  final setTimes = <Duration>[];
  final runBoards = <PracticeBoard>[];
  final boardClock = BoardClock();
  int boardMistakes = 0;
  RunMode mode = RunMode.sprint;
  bool quizMode = false;
  bool chaseBest = false;
  Duration? chaseTarget;
  Duration? get chaseLimit => chaseTarget == null
      ? null
      : Duration(microseconds: (chaseTarget!.inMicroseconds * 6 + 4) ~/ 5);

  void reachRunLimit() {
    if (phase != RunPhase.playing || starting) return;
    if (game.mode.timed) {
      endTimedRun();
    } else if (chaseTarget != null) {
      unawaited(start());
    }
  }

  void stopChase() => cancelRun();

  void cancelRun({AttemptOutcome outcome = AttemptOutcome.interrupted}) {
    runGeneration++;
    starting = false;
    stopClocks();
    rememberBoard(outcome: outcome);
    rememberRun(completed: false);
    boardClock.stop();
    chaseTarget = null;
    session.reset();
  }

  Future<void> continueChase(Future<void> saved, int generation) async {
    await saved;
    if (!mounted ||
        generation != runGeneration ||
        chaseTarget == null ||
        phase != RunPhase.countdown) {
      return;
    }
    if (currentSavedScore == null) {
      chaseTarget = null;
      session.finish();
      return;
    }
    await start();
  }

  int quizSeconds = 30;
  bool quizDifficult = false;

  Future<void> startQuiz() async {
    await loading;
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SetQuizScreen(
          player: player,
          sync: syncService,
          seconds: quizSeconds,
          difficult: quizDifficult,
          autoStart: true,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  bool updateReady = false;
  // When the last set of a timed run was found.
  Duration lastSet = Duration.zero;
  String? runId;

  void rememberRun({required bool completed}) {
    final id = runId;
    if (id == null) return;
    runId = null;
    player
        ?.recordRun(
          RunRecord(
            id: id,
            seed: game.seed!,
            source: eligible ? game.seed!.split('-').first : 'replay',
            completed: completed,
            sets: game.streak,
            mistakes: game.mistakes,
            milliseconds: game.mode.timed
                ? lastSet.inMilliseconds
                : watch.elapsedMilliseconds,
            recordedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        )
        .catchError((Object error) {
          /* History must not interrupt a sprint. */
        });
  }

  void rememberBoard({
    AttemptOutcome outcome = AttemptOutcome.solved,
    List<int> solution = const [],
  }) {
    if (!boardClock.active) return;
    boardClock.stop();
    player
        ?.recordPractice(
          PracticeBoard(
            cards: game.board.map((card) => card.id).toList(),
            milliseconds: outcome == AttemptOutcome.timedOut
                ? boardClock.milliseconds.clamp(
                    0,
                    (game.mode.limit! - lastSet).inMilliseconds,
                  )
                : boardClock.milliseconds,
            mistakes: boardMistakes,
            outcome: outcome,
            source: eligible ? game.seed!.split('-').first : 'replay',
            seed: game.seed,
            solutionCards: solution,
            recordedAt: DateTime.now().millisecondsSinceEpoch,
            runId: runId,
          ),
          localOnly: privateDailyRun,
        )
        .catchError((Object error) {
          /* History must not interrupt a sprint. */
        });
  }

  @override
  void initState() {
    super.initState();
    session.addListener(syncChanged);
    submission.addListener(syncChanged);
    pendingSeed = normalizeSeed(launchParameters['seed'] ?? '');
    if (pendingSeed != null) mode = RunMode.of(pendingSeed!);
    loading = loadPlayer();
    onUpdateReady(() {
      if (mounted) setState(() => updateReady = true);
    });
  }

  Future<void> loadPlayer() async {
    try {
      final loaded = await PlayerData.load();
      if (!mounted) return;
      final today = todayDailySeed();
      setState(() {
        player = loaded;
        if (loaded.runHistory.any(
          (run) => run.seed == today && run.completed,
        )) {
          completedDailySeed = today;
        }
        if (loaded.best != null) best = Duration(milliseconds: loaded.best!);
        if (pendingSeed == null || dailySeedDay(pendingSeed) != null) {
          mode = loaded.mode;
        }
      });
      syncService = SyncService(loaded)
        ..addListener(syncChanged)
        ..start();
      final link = normalizeDeviceCode(launchParameters['link'] ?? '');
      final room = launchParameters['room'];
      final quiz = QuizSeed.parse(
        launchParameters['quiz'] ?? launchParameters['seed'] ?? '',
      );
      if (link != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => DevicesScreen(player: loaded, initialCode: link),
            ),
          );
        });
      } else if (quiz != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SetQuizScreen(
                  player: loaded,
                  sync: syncService,
                  seed: quiz.value,
                ),
              ),
            );
          }
        });
      } else if (room != null && RegExp(r'^[A-Z0-9]{6}$').hasMatch(room)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) openRace(room: room);
        });
      }
    } catch (_) {
      if (mounted) {
        message(
          'Device storage is unavailable. You can play, but scores cannot be submitted.',
        );
      }
    }
  }

  void message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> copySeed(String seed) => copyRunSeedLink(context, seed);

  String get paceSquares {
    final total = setTimes.fold(0, (sum, time) => sum + time.inMicroseconds);
    final average = total / setTimes.length;
    return setTimes.map((split) {
      if (split.inMicroseconds < average * .8) return '🟩';
      if (split.inMicroseconds > average * 1.2) return '🟥';
      return '🟨';
    }).join();
  }

  Future<void> shareResult() async {
    final seed = game.seed!;
    final day = dailySeedDay(seed);
    final title = day == null
        ? '🃏 Trio Sprint · ${game.mode.label}'
        : '📅 Trio Sprint Daily · ${dayLabel(day)}';
    final elapsed = watch.elapsed;
    final time = '${formatTime(elapsed)}${elapsed.inMinutes == 0 ? ' s' : ''}';
    final mistakes =
        '${game.mistakes} ${game.mistakes == 1 ? 'mistake' : 'mistakes'}';
    final scorecard = [
      '$title${privateDailyRun ? ' · Private' : (eligible ? '' : ' · Practice')}',
      if (game.mode.timed) ...[
        '🎯 ${setCount(game.streak)} · $mistakes',
        if (game.streak > 0) '⏱️ Last set at ${formatTime(lastSet)}',
      ] else ...[
        '⏱️ $time · $mistakes',
        paceSquares,
        '🟩 Fast · 🟨 Medium · 🟥 Slow (relative to this run)',
      ],
      '',
      shareLink('seed', seed),
    ].join('\n');
    try {
      await Clipboard.setData(ClipboardData(text: scorecard));
      if (mounted) message('Result copied. Paste it anywhere to share.');
    } catch (_) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Share result'),
          content: SelectableText(scorecard),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> enterSeed() async {
    final result = await enterRunSeed(context, initial: pendingSeed ?? '');
    if (!mounted || result == null) return;
    final quiz = QuizSeed.parse(result);
    if (quiz != null) {
      await loading;
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SetQuizScreen(
            player: player,
            sync: syncService,
            seed: quiz.value,
          ),
        ),
      );
      return;
    }
    final seed = normalizeSeed(result);
    if (seed == null) {
      message('Enter a seed such as s2-1234abcd.');
      return;
    }
    await start(seed: seed);
  }

  Future<bool> askName() async {
    if (player == null) {
      message('Device storage is needed for online play.');
      return false;
    }
    if (player!.nickname.isNotEmpty) return true;
    return await editNickname(context, player!) && mounted;
  }

  Future<void> openLeaderboard({String? seed}) async {
    await loading;
    if (!mounted) return;
    final chosen = await Navigator.push<LeaderboardRun>(
      context,
      MaterialPageRoute(
        builder: (_) => LeaderboardScreen(
          player: player,
          sync: syncService,
          seed: seed,
          mode: mode,
          quizSeconds: quizSeconds,
          quizDifficult: quizDifficult,
        ),
      ),
    );
    if (chosen != null && mounted) {
      await start(seed: chosen.seed, rankedDaily: chosen.rankedDaily);
    }
  }

  Future<void> openRace({String? room}) async {
    if (!OnlineApi().configured) {
      message('Online play is not configured yet.');
      return;
    }
    if (!await askName() || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RaceScreen(player: player!, room: room),
      ),
    );
  }

  /// Persist first, even without a connection or nickname. Network requests
  /// belong to the outbox and never block the next run.
  Future<void> submitScore({bool automatic = false}) async {
    if (!canSubmit || submitted || submitting || player == null) return;
    final seed = game.seed!;
    final milliseconds = game.mode.timed
        ? lastSet.inMilliseconds
        : watch.elapsedMilliseconds;
    final mistakes = game.mistakes;
    final solved = solutions.map((trio) => List<int>.from(trio)).toList();
    final saved = await submission.save(() async {
      await player!.queueScore(
        seed: seed,
        milliseconds: milliseconds,
        mistakes: mistakes,
        solutions: solved,
        publishDaily: dailyRun,
      );
      if (!automatic && player!.nickname.isEmpty && mounted) await askName();
      unawaited(syncService?.sync() ?? Future.value());
    });
    if (!saved && mounted) {
      message('Could not save this score. Please retry: ${submission.error}');
    }
  }

  /// Asks whether a seed that did not originate here is new to the player.
  /// Returns null if they would rather not run it.
  Future<bool?> confirmFirstAttempt(String seed) => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('First time on this seed?'),
      content: Text(
        'Only your first run of $seed, on any device, can enter the high scores. Have you played it before?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Played before'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('First time'),
        ),
      ],
    ),
  );

  Future<bool?> chooseDailyPublication() => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Daily challenge'),
      content: const Text(dailyPublicationNotice),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Play privately'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Play ranked'),
        ),
      ],
    ),
  );

  late final session = RunSession(stopwatch: widget.stopwatch);
  Stopwatch get watch => session.watch;
  ValueNotifier<Duration> get elapsed => session.elapsed;
  RunPhase get phase => session.phase;
  int get countdown => session.countdown;
  bool get resultsInputLocked => session.resultsLocked;
  Duration? best;
  TimedScore? timedBest;
  bool newBest = false;

  /// Timed runs without a set have nothing to enter into the high scores.
  bool get canSubmit => eligible && (!game.mode.timed || game.streak > 0);

  void stopClocks() => session.stop();

  String feedback = 'Find a set. Find your rhythm.';

  bool get dailyRun => dailySeedDay(game.seed) != null;

  Future<void> start({String? seed, bool? rankedDaily}) async {
    if (starting || submitting) return;
    starting = true;
    final generation = ++runGeneration;
    rememberBoard(outcome: AttemptOutcome.restarted);
    rememberRun(completed: false);
    boardClock.stop();
    boardMistakes = 0;
    stopClocks();
    await loading;
    if (!mounted || generation != runGeneration) return;
    final chosenSeed = seed ?? pendingSeed ?? newSeed(mode);
    final today = todayDailySeed();
    final daily = dailySeedDay(chosenSeed) != null;
    if (daily && chosenSeed.compareTo(today) > 0) {
      setState(() {
        starting = false;
        pendingSeed = null;
      });
      message('This daily challenge has not opened yet.');
      return;
    }
    // A seed generated right here cannot have been run anywhere else. Others
    // (typed, linked or from the high scores) might have been, so ask, unless
    // this device already knows it is a replay.
    final generatedHere = seed == null && pendingSeed == null;
    var firstTime = daily ? chosenSeed == today : generatedHere;
    final confirmDaily = daily && firstTime && rankedDaily == null;
    if ((confirmDaily || !daily && !firstTime) && player != null) {
      var known = false;
      try {
        known = await player!.hasAttempted(chosenSeed);
      } catch (_) {
        // Claiming below still fails closed if storage is unusable.
      }
      if (!mounted || generation != runGeneration) return;
      if (!known) {
        final answer = await (confirmDaily
            ? chooseDailyPublication()
            : confirmFirstAttempt(chosenSeed));
        if (!mounted || generation != runGeneration) return;
        if (answer == null) {
          starting = false;
          return;
        }
        if (confirmDaily) {
          rankedDaily = answer;
        } else {
          firstTime = answer;
        }
      }
    }
    pendingSeed = null;
    var firstAttempt = false;
    attemptStorageFailed = player == null;
    try {
      // Claim even when not first: the seed is now attempted on this device.
      final claimed = await player?.claimSeed(chosenSeed) ?? false;
      firstAttempt = claimed && firstTime;
    } catch (error, stack) {
      attemptStorageFailed = true;
      debugPrint('Could not save seed attempt: $error\n$stack');
      if (mounted) {
        message('Could not remember this attempt. This run is practice only.');
      }
    }
    if (!mounted || generation != runGeneration) return;
    starting = false;
    privateDailyRun = daily && rankedDaily == false;
    eligible = firstAttempt && !privateDailyRun;
    solutions.clear();
    setTimes.clear();
    runBoards.clear();
    lastSet = Duration.zero;
    stopClocks();
    setState(() {
      game = SetGame(seed: chosenSeed);
      runId = randomId();
      if (!daily) mode = game.mode;
      final previousBest = daily ? null : player?.bestForSeed(chosenSeed);
      best = previousBest == null ? null : Duration(milliseconds: previousBest);
      timedBest = mode.timed ? player?.timedBest(mode) : null;
      chaseTarget =
          chaseBest &&
              eligible &&
              generatedHere &&
              chosenSeed.startsWith('s2-') &&
              mode == RunMode.sprint &&
              best != null &&
              best! > Duration.zero
          ? best
          : null;
      feedback = 'Pick three cards that make a set.';
    });
    session.start(
      limit: game.mode.limit ?? chaseLimit,
      onPlaying: boardClock.start,
      onLimit: reachRunLimit,
      canExpire: () =>
          chaseTarget == null ||
          !{
            AppLifecycleState.inactive,
            AppLifecycleState.paused,
            AppLifecycleState.hidden,
            AppLifecycleState.detached,
          }.contains(WidgetsBinding.instance.lifecycleState),
    );
  }

  Future<void> abandon() async {
    var outcome = AttemptOutcome.interrupted;
    if (phase == RunPhase.playing) {
      final generation = runGeneration;
      final choice = await confirmAbandonRun(context, keepSlowBoards: true);
      if (!mounted ||
          choice == null ||
          generation != runGeneration ||
          phase != RunPhase.playing) {
        return;
      }
      outcome = choice == AbandonReason.tooSlow
          ? AttemptOutcome.restarted
          : AttemptOutcome.interrupted;
    }
    cancelRun(outcome: outcome);
  }

  void endTimedRun() {
    if (phase != RunPhase.playing || !game.mode.timed) return;
    stopClocks();
    rememberBoard(outcome: AttemptOutcome.timedOut);
    rememberRun(completed: true);
    boardClock.stop();
    final score = TimedScore(game.streak, lastSet.inMilliseconds);
    setState(() {
      newBest = canSubmit && score.beats(timedBest);
      if (newBest) {
        timedBest = score;
        player?.saveTimedBest(game.mode, score);
      }
      game.selected.clear();
    });
    session.finish(lockInput: true, shownElapsed: game.mode.limit);
    HapticFeedback.mediumImpact();
    unawaited(submitScore(automatic: true));
  }

  void pick(SetCard card) {
    if (phase != RunPhase.playing || starting) return;
    if (session.checkLimit()) return;
    setState(() {
      final attempt = [...game.selected, card.id];
      if (attempt.length == 3 && isSet(attempt.map(SetCard.new).toList())) {
        runBoards.add(
          PracticeBoard(
            cards: game.board.map((card) => card.id).toList(),
            solutionCards: attempt,
          ),
        );
        rememberBoard(solution: attempt);
      }
      final result = game.pick(card.id);
      if (result == PickResult.correct || result == PickResult.finished) {
        if (result == PickResult.finished) stopClocks();
        final completedAt = watch.elapsed;
        setTimes.add(completedAt - lastSet);
        lastSet = completedAt;
        solutions.add(attempt);
      }
      switch (result) {
        case PickResult.wrong:
          boardMistakes++;
          feedback = 'Not a set. Keep going!';
          HapticFeedback.lightImpact();
        case PickResult.correct:
          boardMistakes = 0;
          boardClock.start();
          feedback = game.mode.timed
              ? '${game.streak} found. Keep going!'
              : '${game.streak} down. ${5 - game.streak} to go.';
          HapticFeedback.selectionClick();
        case PickResult.finished:
          rememberRun(completed: true);
          if (game.seed == todayDailySeed()) completedDailySeed = game.seed;
          newBest =
              !dailyRun && eligible && (best == null || watch.elapsed < best!);
          if (newBest) best = watch.elapsed;
          if (eligible && !dailyRun) {
            player?.saveBest(watch.elapsedMilliseconds, seed: game.seed!);
          }
          final again = chaseTarget != null && !newBest;
          if (newBest) chaseTarget = null;
          if (again) {
            session.waitForRetry();
          } else {
            session.finish();
          }
          HapticFeedback.mediumImpact();
          final saved = submitScore(automatic: true);
          if (again) {
            unawaited(continueChase(saved, runGeneration));
          } else {
            unawaited(saved);
          }
        case PickResult.selected:
        case PickResult.deselected:
          feedback = game.selected.isEmpty
              ? 'Pick three cards that make a set.'
              : '${game.selected.length} of 3 selected';
      }
    });
  }

  @override
  void dispose() {
    session.removeListener(syncChanged);
    session.dispose();
    submission.removeListener(syncChanged);
    submission.dispose();
    boardClock.dispose();
    syncService?.removeListener(syncChanged);
    syncService?.dispose();
    super.dispose();
  }

  void showRules() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Same. Or all different.',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 16),
              const Text(
                'Choose three cards. For EACH of the four features, the cards must be all the same or all different.',
                style: TextStyle(fontSize: 17, height: 1.5),
              ),
              const SizedBox(height: 16),
              const Text(
                'NUMBER   ·   SHAPE   ·   COLOR   ·   FILL',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                height: 124,
                child: Row(
                  children: [
                    for (final id in [0, 1, 2])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: CardView(card: SetCard(id)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'A set: different numbers, same shape, color and fill.',
                style: TextStyle(height: 1.5),
              ),
              const SizedBox(height: 20),
              const Text(
                'Get five sets in a row as fast as you can. A wrong trio counts as a mistake; the clock keeps running.',
                style: TextStyle(fontSize: 16, height: 1.5),
              ),
              const SizedBox(height: 12),
              const Text(
                'Or race the clock: find as many sets as you can in one or three minutes. Ties go to whoever found their last set first.',
                style: TextStyle(fontSize: 16, height: 1.5),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Got it'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool get inRun => session.active;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: AbsorbPointer(
      absorbing: resultsInputLocked,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: phase == RunPhase.ready ? 22 : 12,
              ),
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: phase == RunPhase.ready ? 12 : 2,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'trio',
                                  style: TextStyle(
                                    fontSize: phase == RunPhase.ready ? 38 : 24,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -2,
                                  ),
                                ),
                                Text(
                                  '.',
                                  style: TextStyle(
                                    fontSize: phase == RunPhase.ready ? 38 : 24,
                                    fontWeight: FontWeight.w900,
                                    color: accent,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                const Text(
                                  'SPRINT',
                                  style: TextStyle(
                                    fontSize: 11,
                                    letterSpacing: 3,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (phase == RunPhase.ready)
                          TextButton.icon(
                            onPressed: syncService == null
                                ? null
                                : () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          ProfileScreen(sync: syncService!),
                                    ),
                                  ),
                            icon: Badge.count(
                              count: syncService?.pendingMergeReviews ?? 0,
                              isLabelVisible:
                                  (syncService?.pendingMergeReviews ?? 0) > 0,
                              child: const Icon(Icons.person_outline),
                            ),
                            label: const Text('Profile'),
                          ),
                        if (inRun) ...[
                          TextButton(
                            onPressed: chaseTarget == null
                                ? abandon
                                : stopChase,
                            child: Text(
                              chaseTarget == null ? 'Abandon' : 'Stop',
                            ),
                          ),
                          if (!dailyRun)
                            IconButton(
                              tooltip: 'Restart run',
                              onPressed: start,
                              icon: const Icon(Icons.refresh_rounded),
                            ),
                        ] else
                          resultControl(
                            IconButton(
                              tooltip: 'How to play',
                              onPressed: showRules,
                              icon: const Icon(Icons.help_outline_rounded),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: switch (phase) {
                      RunPhase.ready => switch (dailySeedDay(pendingSeed)) {
                        final day? => dailyLanding(day),
                        null => landing(),
                      },
                      RunPhase.countdown => countdownView(),
                      RunPhase.playing => playing(),
                      RunPhase.finished => results(),
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget centeredPage(List<Widget> children) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: children,
        ),
      ),
    ),
  );

  Widget dailyLanding(DateTime day) {
    final seed = dailySeed(day);
    final today = todayDailySeed();
    final isToday = seed == today;
    final isFuture = seed.compareTo(today) > 0;
    return centeredPage([
      if (updateReady) updateNotice(),
      Text('Daily challenge', style: Theme.of(context).textTheme.headlineLarge),
      const SizedBox(height: 8),
      Text('${dayLabel(day)} · Five sets'),
      const SizedBox(height: 16),
      Text(
        isFuture
            ? 'This challenge has not opened yet.'
            : isToday
            ? dailyPublicationNotice
            : 'This challenge has ended. You can still play it as practice.',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 16),
      if (!isFuture)
        FilledButton(
          onPressed: () =>
              start(seed: seed, rankedDaily: isToday ? true : null),
          child: Text(isToday ? 'Play today’s challenge' : 'Play as practice'),
        ),
      if (isToday)
        TextButton(
          onPressed: () => start(seed: seed, rankedDaily: false),
          child: const Text('Play privately'),
        ),
      if (!isFuture)
        TextButton(
          onPressed: () => openLeaderboard(seed: seed),
          child: const Text('Daily high scores'),
        ),
      TextButton(
        onPressed: () => setState(() => pendingSeed = null),
        child: const Text('Back to start'),
      ),
    ]);
  }

  Widget updateNotice() => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text('A new version is ready.'),
        TextButton(onPressed: reloadApp, child: const Text('Reload')),
      ],
    ),
  );

  Widget landing() => centeredPage([
    // Only offered before play so a reload cannot interrupt a run.
    if (updateReady) updateNotice(),
    if (completedDailySeed != todayDailySeed()) ...[
      FilledButton.tonalIcon(
        onPressed: () => openLeaderboard(seed: todayDailySeed()),
        icon: const Icon(Icons.calendar_today_outlined),
        label: const Text('Today’s daily challenge'),
      ),
    ] else
      const Text(
        'A LITTLE PATTERN. A LITTLE PACE.',
        style: TextStyle(
          color: accent,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.8,
        ),
      ),
    const SizedBox(height: 22),
    // Scale down rather than wrap the longer headlines on narrow phones.
    FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        quizMode
            ? 'Three cards.\nYes or no.'
            : mode.timed
            ? '${mode.label}.\nEvery set counts.'
            : 'Five sets.\nOne good run.',
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 46,
          height: 1.08,
          letterSpacing: -2,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
    const SizedBox(height: 24),
    Text(
      quizMode
          ? 'Decide if the trio is a set.\nCorrect +1 · wrong −1.'
          : mode.timed
          ? 'Find as many sets as you can\nbefore the clock runs out.'
          : 'Find five sets in a row.\nSee how fast your eyes can go.',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 17, height: 1.5, color: Color(0xFF68717B)),
    ),
    const SizedBox(height: 28),
    ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 350),
      child: SizedBox(
        height: 124,
        child: Row(
          children: [
            for (final id in [0, 40, 80])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Transform.rotate(
                    angle: (id - 40) * .0015,
                    child: CardView(card: SetCard(id)),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
    const SizedBox(height: 24),
    SegmentedButton<String>(
      style: const ButtonStyle(
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
      ),
      showSelectedIcon: false,
      segments: [
        for (final mode in RunMode.values)
          ButtonSegment(value: mode.prefix, label: Text(mode.shortLabel)),
        const ButtonSegment(value: 'quiz', label: Text('Yes / No')),
      ],
      selected: {quizMode ? 'quiz' : mode.prefix},
      onSelectionChanged: (selection) {
        setState(() {
          quizMode = selection.single == 'quiz';
          if (!quizMode) {
            mode = RunMode.values.firstWhere(
              (m) => m.prefix == selection.single,
            );
            if (pendingSeed != null && RunMode.of(pendingSeed!) != mode) {
              pendingSeed = null;
            }
          }
        });
        if (!quizMode) player?.setMode(mode).catchError((Object _) {});
      },
    ),
    if (quizMode) ...[
      const SizedBox(height: 12),
      SegmentedButton<int>(
        segments: [
          for (final seconds in [30, 60, 180])
            ButtonSegment(
              value: seconds,
              label: Text(quizDurationLabel(seconds)),
            ),
        ],
        selected: {quizSeconds},
        onSelectionChanged: (value) =>
            setState(() => quizSeconds = value.single),
      ),
      SizedBox(
        width: 350,
        child: CheckboxListTile(
          title: const Text('Difficult only'),
          subtitle: const Text('At most one property all the same.'),
          value: quizDifficult,
          onChanged: (value) => setState(() => quizDifficult = value!),
        ),
      ),
      if (player?.quizBest(quizSeconds, quizDifficult) case final best?)
        Text('Personal best: $best'),
    ],
    const SizedBox(height: 12),
    Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          onPressed: quizMode ? startQuiz : start,
          iconAlignment: IconAlignment.end,
          icon: const Icon(Icons.arrow_forward_rounded),
          label: const Text('Start run'),
        ),
        if (!quizMode &&
            mode == RunMode.sprint &&
            pendingSeed == null &&
            (player?.best ?? 0) > 0)
          Tooltip(
            message: 'Keep restarting after 1.2× your best until you beat it.',
            child: FilterChip(
              label: const Text('Beat my best'),
              selected: chaseBest,
              onSelected: (value) => setState(() => chaseBest = value),
            ),
          ),
      ],
    ),
    if (!quizMode &&
        mode == RunMode.sprint &&
        chaseBest &&
        pendingSeed == null &&
        (player?.best ?? 0) > 0)
      Padding(
        padding: const EdgeInsets.all(8),
        child: Text(
          'Beat ${formatTime(Duration(milliseconds: player!.best!))} · auto-reset at ${formatTime(Duration(microseconds: player!.best! * 1200))}',
          textAlign: TextAlign.center,
        ),
      ),
    if (pendingSeed != null)
      Padding(
        padding: const EdgeInsets.all(8),
        child: Text('Seed: $pendingSeed', textAlign: TextAlign.center),
      ),
    const SizedBox(height: 10),
    Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      children: [
        TextButton(onPressed: enterSeed, child: const Text('Run a seed')),
        if (!quizMode)
          TextButton(
            onPressed: () async {
              final seed = pendingSeed ?? newSeed(mode);
              setState(() => pendingSeed = seed);
              await copySeed(seed);
            },
            child: const Text('Share a seed'),
          ),
        TextButton(
          onPressed: () => openLeaderboard(seed: todayDailySeed()),
          child: const Text('Daily challenge'),
        ),
        TextButton(
          onPressed: openLeaderboard,
          child: const Text('High scores'),
        ),
        TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => TrainingScreen(player: player)),
          ),
          child: const Text('Training'),
        ),
        TextButton(onPressed: () => openRace(), child: const Text('1 vs 1')),
        TextButton(
          onPressed: () => showInstall(context),
          child: const Text('Install app'),
        ),
      ],
    ),
    TextButton(onPressed: showRules, child: const Text('How to play')),
    const SizedBox(height: 16),
    const Text(
      'Unofficial game. Not affiliated with PlayMonster or the SET® card game.',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 11, color: Color(0xFF68717B)),
    ),
    const SizedBox(height: 24),
  ]);

  Widget countdownView() => Center(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'EYES READY',
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 3,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            '$countdown',
            key: const ValueKey('countdown'),
            style: const TextStyle(
              fontSize: 144,
              height: 1.4,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
          Text(
            game.mode.timed
                ? '${game.mode.label}. Every set counts.'
                : dailyRun
                ? 'Daily challenge · Five sets'
                : chaseTarget != null
                ? 'Beat ${formatTime(chaseTarget!)}. You’ve got this.'
                : 'Five sets. You’ve got this.',
            style: const TextStyle(fontSize: 17),
          ),
        ],
      ),
    ),
  );

  Widget playing() => LayoutBuilder(
    builder: (context, constraints) {
      final status = runStatus();
      final board = Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: CardBoard(
          cards: game.board.map((card) => card.id).toList(),
          selected: game.selected,
          onTap: pick,
        ),
      );
      if (constraints.maxWidth > 500 &&
          constraints.maxWidth > constraints.maxHeight * 1.5) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 176, child: status),
            const SizedBox(width: 16),
            Expanded(child: board),
          ],
        );
      }
      return Column(
        children: [
          status,
          Expanded(child: board),
        ],
      );
    },
  );

  /// The time left in a timed run, or null for a sprint.
  Duration? remaining(Duration elapsed) {
    final limit = game.mode.limit;
    if (limit == null) return null;
    return elapsed >= limit ? Duration.zero : limit - elapsed;
  }

  Widget runStatus() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  Text(
                    game.mode.timed ? '${game.streak}' : '${game.streak} / 5',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text('sets', style: TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: ValueListenableBuilder<Duration>(
                valueListenable: elapsed,
                builder: (context, value, child) => Text(
                  formatTime(remaining(value) ?? value),
                  key: const ValueKey('timer'),
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            [
              if (dailyRun) 'Daily challenge',
              if (dailyRun) dayLabel(dailySeedDay(game.seed)!),
              if (privateDailyRun)
                'Private run'
              else if (eligible)
                'First attempt'
              else if (attemptStorageFailed)
                'Practice only · storage unavailable'
              else
                'Practice replay',
              if (!dailyRun) game.seed,
            ].join(' · '),
            style: const TextStyle(fontSize: 11, color: Color(0xFF68717B)),
          ),
        ),
      ),
      if (chaseTarget != null)
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            'Beat ${formatTime(chaseTarget!)} · auto-reset at ${formatTime(chaseLimit!)}',
            style: const TextStyle(fontSize: 11, color: accent),
          ),
        ),
      if (game.seed!.startsWith('s1-'))
        const Text(
          'Legacy seed · new board after each set',
          style: TextStyle(fontSize: 11),
        ),
      if (game.mode.timed)
        ValueListenableBuilder<Duration>(
          valueListenable: elapsed,
          builder: (context, value, child) => ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value:
                  remaining(value)!.inMilliseconds /
                  game.mode.limit!.inMilliseconds,
              minHeight: 4,
              color: accent,
              backgroundColor: const Color(0xFFDEDED5),
            ),
          ),
        )
      else
        Row(
          children: List.generate(
            5,
            (i) => Expanded(
              child: Container(
                margin: EdgeInsets.only(right: i == 4 ? 0 : 6),
                height: 4,
                decoration: BoxDecoration(
                  color: i < game.streak ? accent : const Color(0xFFDEDED5),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
        ),
      SizedBox(
        height: 32,
        child: Center(
          child: Semantics(
            liveRegion: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                feedback,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget resultControl(Widget child) => Visibility(
    visible: !resultsInputLocked,
    maintainSize: true,
    maintainState: true,
    maintainAnimation: true,
    child: child,
  );

  Widget results() => Column(
    children: [
      Expanded(child: centeredPage(resultDetails())),
      const SizedBox(height: 4),
      resultControl(
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(132, 48),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                textStyle: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              onPressed: submitting
                  ? null
                  : dailyRun
                  ? () => start(seed: game.seed, rankedDaily: !privateDailyRun)
                  : start,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(dailyRun ? 'Replay daily (practice)' : 'Play again'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: submitting ? null : session.reset,
              child: const Text('Back to start'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
    ],
  );

  List<Widget> resultDetails() => [
    FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        children: [
          Icon(
            game.mode.timed ? Icons.timer_outlined : Icons.check_rounded,
            size: 26,
            color: const Color(0xFF377548),
          ),
          const SizedBox(width: 8),
          Text(
            game.mode.timed ? 'Time’s up.' : 'Five in a row.',
            style: const TextStyle(
              fontSize: 28,
              height: 1.2,
              letterSpacing: -1,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    ),
    FittedBox(
      child: Text(
        game.mode.timed ? '${game.streak}' : formatTime(watch.elapsed),
        key: const ValueKey('result-time'),
        style: const TextStyle(
          fontSize: 56,
          height: 1.1,
          letterSpacing: -3,
          fontWeight: FontWeight.w700,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    ),
    Text(
      game.mode.timed
          ? '${game.streak == 1 ? 'SET' : 'SETS'} IN ${game.mode.label.toUpperCase()}'
          : 'YOUR TIME',
      style: const TextStyle(
        fontSize: 11,
        letterSpacing: 2,
        fontWeight: FontWeight.w700,
      ),
    ),
    const SizedBox(height: 4),
    Text(
      dailyRun
          ? 'Daily challenge · ${dayLabel(dailySeedDay(game.seed)!)}'
                '${privateDailyRun ? ' · Private' : (eligible ? '' : ' · Practice')}'
          : !eligible
          ? 'Practice run'
          : newBest
          ? 'Your best run.'
          : !game.mode.timed
          ? 'Personal best  ${formatTime(best!)}'
          : timedBest == null
          ? 'No personal best yet.'
          : 'Personal best  ${setCount(timedBest!.sets)}',
      style: const TextStyle(
        color: accent,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
    ),
    const SizedBox(height: 4),
    Text(
      game.mode.timed
          ? [
              if (game.streak > 0) 'Last set at ${formatTime(lastSet)}.',
              game.mistakes == 0
                  ? 'No mistakes.'
                  : '${game.mistakes} ${game.mistakes == 1 ? 'mistake' : 'mistakes'}.',
            ].join(' ')
          : game.mistakes == 0
          ? 'Clean run. Every set counted.'
          : '${game.mistakes} ${game.mistakes == 1 ? 'mistake' : 'mistakes'}. You got there.',
      style: const TextStyle(color: Color(0xFF68717B)),
    ),
    const SizedBox(height: 4),
    resultControl(
      RunTimeline(
        setTimes: setTimes,
        boards: runBoards,
        unfinishedBoard: game.mode.timed
            ? PracticeBoard(cards: game.board.map((card) => card.id).toList())
            : null,
        unfinished: game.mode.timed ? game.mode.limit! - lastSet : null,
      ),
    ),
    const SizedBox(height: 4),
    Tooltip(
      message: 'Copy seed link',
      child: InkWell(
        onTap: resultsInputLocked ? null : () => copySeed(game.seed!),
        child: Text('Seed: ${game.seed}'),
      ),
    ),
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        privateDailyRun
            ? 'Your time and boards stay on this device.'
            : !eligible
            ? attemptStorageFailed
                  ? 'Practice only. Device storage is unavailable, so this run cannot enter the leaderboard.'
                  : 'Practice replay. Only your first attempt can enter the leaderboard.'
            : !canSubmit
            ? 'Find at least one set to enter the high scores.'
            : submitting
            ? 'Saving your score…'
            : currentSavedScore != null
            ? runScoreSyncStatus(
                saved: currentSavedScore!,
                player: player!,
                sync: syncService,
              )
            : 'First attempt. It can enter the high scores.',
        textAlign: TextAlign.center,
      ),
    ),
    resultControl(
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        children: [
          if (game.mode.timed)
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => BoardReviewScreen(
                    title: 'Last unsolved board',
                    board: PracticeBoard(
                      cards: game.board.map((c) => c.id).toList(),
                    ),
                  ),
                ),
              ),
              child: const Text('Review last unsolved board'),
            ),
          if (canSubmit && dailyRun && player?.nickname.isEmpty == true)
            TextButton(onPressed: askName, child: const Text('Set nickname')),
          if (canSubmit && dailyRun && submission.error != null && !submitting)
            OutlinedButton(
              onPressed: () => submitScore(automatic: true),
              child: const Text('Retry saving score'),
            ),
          if (!dailyRun &&
              canSubmit &&
              !submitted &&
              !submitting &&
              player?.nickname.isEmpty != false &&
              currentSavedScore?['status'] != 'rejected')
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: submitScore,
              child: const Text('Submit high score'),
            ),
        ],
      ),
    ),
    resultControl(
      TextButtonTheme(
        data: TextButtonThemeData(
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 3),
            textStyle: Theme.of(context).textTheme.labelLarge
                ?.copyWith(fontSize: 12),
          ),
        ),
        child: Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton(
              onPressed: shareResult,
              child: const Text('Share result'),
            ),
            if (!dailyRun)
              TextButton(
                onPressed: submitting ? null : () => start(seed: game.seed),
                child: const Text('Replay seed (practice)'),
              ),
            TextButton(
              onPressed: () => openLeaderboard(seed: game.seed),
              child: Text(dailyRun ? 'Daily high scores' : 'Seed high scores'),
            ),
          ],
        ),
      ),
    ),
  ];
}

String setCount(int sets) => '$sets ${sets == 1 ? 'set' : 'sets'}';
