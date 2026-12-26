import 'package:flutter/material.dart';

import 'data.dart';
import 'daily.dart';
import 'quiz_leaderboard.dart';
import 'devices.dart';
import 'game.dart';
import 'run_ui.dart';
import 'sync.dart';

/// Asks for a nickname and stores it. Returns false if cancelled.
Future<bool> editNickname(BuildContext context, PlayerData player) async {
  final controller = TextEditingController(text: player.nickname);
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Your nickname'),
      content: TextField(
        controller: controller,
        maxLength: 24,
        autofocus: true,
        decoration: const InputDecoration(
          hintText: 'What should your friends see?',
          helperText: 'Shown next to your leaderboard scores.',
          helperMaxLines: 2,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (controller.text.trim().isNotEmpty) {
              Navigator.pop(context, controller.text.trim());
            }
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
  if (name == null) return false;
  await player.setNickname(name);
  return true;
}

typedef LeaderboardRun = ({String seed, bool? rankedDaily});

/// The leaderboard pops with the run the player chose.
class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({
    super.key,
    required this.player,
    this.seed,
    this.mode = RunMode.sprint,
    this.api,
    this.sync,
    this.quizSeconds = 30,
    this.quizDifficult = false,
  });
  final PlayerData? player;
  final String? seed;
  final OnlineApi? api;
  final SyncService? sync;
  final int quizSeconds;
  final bool quizDifficult;

  /// The mode to show without a seed. A seed implies its own mode.
  final RunMode mode;
  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  late bool unique = widget.player?.unique ?? true;
  late String? seed = widget.seed;
  late RunMode mode = seed == null ? widget.mode : RunMode.of(seed!);
  late final OnlineApi api = widget.api ?? widget.sync?.api ?? OnlineApi();
  bool showTotalSets = false;
  Future<List<SetTotalScore>>? totals;
  Future<List<Score>>? scores;
  late int leaderboardRevision;

  @override
  void initState() {
    super.initState();
    leaderboardRevision = widget.sync?.leaderboardRevision ?? 0;
    widget.sync?.addListener(refreshAfterSync);
  }

  @override
  void didUpdateWidget(LeaderboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sync == widget.sync) return;
    oldWidget.sync?.removeListener(refreshAfterSync);
    leaderboardRevision = widget.sync?.leaderboardRevision ?? 0;
    widget.sync?.addListener(refreshAfterSync);
    scores = null;
    totals = null;
  }

  @override
  void dispose() {
    widget.sync?.removeListener(refreshAfterSync);
    super.dispose();
  }

  void refreshAfterSync() {
    final revision = widget.sync!.leaderboardRevision;
    if (revision == leaderboardRevision) return;
    leaderboardRevision = revision;
    refresh();
  }

  Future<List<Score>> load() =>
      api.scores(unique: unique, mode: mode, seed: seed);
  void refresh() => setState(() {
    if (showTotalSets) {
      totals = null;
    } else {
      scores = null;
    }
  });

  Widget scoreList<T>(
    Future<List<T>> future,
    Widget Function(T row, int index) buildRow, {
    required String emptyText,
  }) => RunScoreList<T>(
    key: ValueKey(showTotalSets ? 'total-sets' : seed ?? mode.prefix),
    future: future,
    buildRow: buildRow,
    emptyText: emptyText,
  );

  DateTime? get dailyDay => dailySeedDay(seed);

  void playToday({required bool ranked}) {
    final today = todayDailySeed();
    if (seed == today) {
      Navigator.pop<LeaderboardRun>(context, (
        seed: today,
        rankedDaily: ranked,
      ));
    } else {
      seed = today;
      refresh();
    }
  }

  double dailyDrag = 0;

  void moveDailyDay(int offset) {
    final day = dailyDay;
    if (day == null) return;
    final next = day.add(Duration(days: offset));
    final nextSeed = dailySeed(next);
    if (next.year < 1 || nextSeed.compareTo(todayDailySeed()) > 0) return;
    seed = nextSeed;
    refresh();
  }

  Future<void> chooseDailyDay(DateTime initial) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final initialDate = DateTime(initial.year, initial.month, initial.day);
    final selected = await showDatePicker(
      context: context,
      initialDate: initialDate.isAfter(today) ? today : initialDate,
      currentDate: today,
      firstDate: DateTime(1),
      lastDate: today,
      helpText: 'Daily high scores',
    );
    if (!mounted || selected == null) return;
    seed = dailySeed(selected);
    refresh();
  }

  Future<void> showQuizScores() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => QuizLeaderboardScreen(
          player: widget.player,
          seconds: widget.quizSeconds,
          difficult: widget.quizDifficult,
          api: api,
        ),
      ),
    );
    if (!mounted) return;
    unique = widget.player?.unique ?? unique;
    refresh();
  }

  Future<void> chooseSeed() async {
    final result = await enterRunSeed(
      context,
      initial: seed ?? '',
      title: 'Scores for a seed',
      action: 'Show',
    );
    if (!mounted || result == null) return;
    final parsed = normalizeSeed(result);
    if (parsed == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a seed such as s2-1234abcd.')),
      );
      return;
    }
    seed = parsed;
    mode = RunMode.of(parsed);
    refresh();
  }

  Future<void> seedActions(String rowSeed) async {
    final played = await widget.player
        ?.hasAttempted(rowSeed)
        .catchError((Object _) => false);
    if (!mounted) return;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.play_arrow_rounded),
              title: Text('Play $rowSeed'),
              subtitle: Text(
                played == true
                    ? 'You already played this seed here. This run is practice.'
                    : 'Your first run of a seed can enter the high scores.',
              ),
              onTap: () => Navigator.pop(context, 'play'),
            ),
            ListTile(
              leading: const Icon(Icons.link_rounded),
              title: const Text('Copy seed link'),
              onTap: () => Navigator.pop(context, 'copy'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'play') {
      Navigator.pop<LeaderboardRun>(context, (
        seed: rowSeed,
        rankedDaily: null,
      ));
    } else if (action == 'copy') {
      await copyRunSeedLink(context, rowSeed);
    }
  }

  Widget centeredScoreBody({required Widget child}) => Center(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: dailyDay == null ? null : (_) => dailyDrag = 0,
      onHorizontalDragUpdate: dailyDay == null
          ? null
          : (details) => dailyDrag += details.delta.dx,
      onHorizontalDragEnd: dailyDay == null
          ? null
          : (_) {
              if (dailyDrag.abs() >= 40) {
                moveDailyDay(dailyDrag < 0 ? -1 : 1);
              }
            },
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(dailyDay == null ? 'High scores' : 'Daily challenge'),
      actions: [
        if (widget.player != null)
          IconButton(
            tooltip: 'Link devices',
            icon: const Icon(Icons.devices),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => DevicesScreen(player: widget.player!),
                ),
              );
              if (mounted) refresh();
            },
          ),
        IconButton(
          onPressed: refresh,
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh scores',
        ),
      ],
    ),
    body: centeredScoreBody(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * .65,
                ),
                child: SingleChildScrollView(
                  primary: false,
                  child: Column(
                    children: [
                      if (widget.player case final player?)
                        ListTile(
                          leading: const Icon(Icons.badge_outlined),
                          title: Text(
                            player.nickname.isEmpty
                                ? 'No name yet'
                                : 'Playing as ${player.nickname}',
                          ),
                          trailing: TextButton(
                            onPressed: () async {
                              if (await editNickname(context, player) &&
                                  mounted) {
                                refresh();
                              }
                            },
                            child: Text(
                              player.nickname.isEmpty ? 'Set name' : 'Change',
                            ),
                          ),
                        ),
                      if (dailyDay == null) ...[
                        Wrap(
                          alignment: WrapAlignment.center,
                          children: [
                            TextButton(
                              onPressed: () {
                                seed = todayDailySeed();
                                mode = RunMode.sprint;
                                showTotalSets = false;
                                refresh();
                              },
                              child: const Text('Daily challenge'),
                            ),
                            TextButton(
                              onPressed: showQuizScores,
                              child: const Text('Yes / No scores'),
                            ),
                          ],
                        ),
                        SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: [
                            for (final mode in RunMode.values)
                              ButtonSegment(
                                value: mode.prefix,
                                label: Text(mode.shortLabel),
                              ),
                            const ButtonSegment(
                              value: 'total-sets',
                              label: Text('Total sets'),
                            ),
                          ],
                          selected: {
                            showTotalSets ? 'total-sets' : mode.prefix,
                          },
                          onSelectionChanged: (selection) {
                            showTotalSets = selection.single == 'total-sets';
                            if (!showTotalSets) {
                              mode = RunMode.values.firstWhere(
                                (m) => m.prefix == selection.single,
                              );
                              if (seed != null && RunMode.of(seed!) != mode) {
                                seed = null;
                              }
                            }
                            refresh();
                          },
                        ),
                        if (!showTotalSets)
                          SwitchListTile(
                            title: const Text('Only each player’s best'),
                            subtitle: const Text(
                              'Hide additional runs from the same player, including linked devices.',
                            ),
                            value: unique,
                            onChanged: (value) {
                              unique = value;
                              widget.player?.setUnique(value);
                              refresh();
                            },
                          ),
                      ] else if (dailyDay case final day?) ...[
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            IconButton(
                              tooltip: 'Previous day',
                              onPressed: day == DateTime.utc(1)
                                  ? null
                                  : () => moveDailyDay(-1),
                              icon: const Icon(Icons.chevron_left),
                            ),
                            TextButton.icon(
                              onPressed: () => chooseDailyDay(day),
                              icon: const Icon(
                                Icons.calendar_today_outlined,
                                size: 18,
                              ),
                              label: Text(dayLabel(day)),
                            ),
                            IconButton(
                              tooltip: 'Next day',
                              onPressed: seed == todayDailySeed()
                                  ? null
                                  : () => moveDailyDay(1),
                              icon: const Icon(Icons.chevron_right),
                            ),
                            TextButton(
                              onPressed: () {
                                seed = null;
                                refresh();
                              },
                              child: const Text('All modes'),
                            ),
                          ],
                        ),
                        const Text(
                          'Five sets · First attempt ranked · Resets at local midnight',
                          textAlign: TextAlign.center,
                        ),
                        if (seed == todayDailySeed()) ...[
                          const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Text(
                              dailyPublicationNotice,
                              textAlign: TextAlign.center,
                            ),
                          ),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              FilledButton(
                                onPressed: () => playToday(ranked: true),
                                child: const Text('Play today’s challenge'),
                              ),
                              TextButton(
                                onPressed: () => playToday(ranked: false),
                                child: const Text('Play privately'),
                              ),
                            ],
                          ),
                        ] else
                          TextButton(
                            onPressed: () {
                              seed = todayDailySeed();
                              refresh();
                            },
                            child: const Text('Back to today'),
                          ),
                      ],
                      if (showTotalSets)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'Total solved sets · top 100 players\n'
                            'Counts uploaded solves from all modes, including Training, hints and replays. '
                            'Solves in unfinished runs count. Linked devices share one total. '
                            'Set a nickname to appear.',
                            textAlign: TextAlign.center,
                          ),
                        )
                      else if (dailyDay == null)
                        Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              seed ??
                                  (mode.timed
                                      ? 'Current seeds · most sets, top 100 runs'
                                      : 'Current seeds · fastest 100 runs'),
                            ),
                            TextButton(
                              onPressed: chooseSeed,
                              child: const Text('Choose seed'),
                            ),
                            if (seed != null)
                              TextButton(
                                onPressed: () {
                                  seed = null;
                                  refresh();
                                },
                                child: const Text('All seeds'),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: showTotalSets
                    ? scoreList<SetTotalScore>(
                        totals ??= api.totalSets(),
                        (row, index) => ListTile(
                          leading: Text('${index + 1}'),
                          title: Text(row.name),
                          subtitle: row.device == null
                              ? null
                              : Text(row.device!),
                          trailing: Text(
                            '${row.sets} ${row.sets == 1 ? 'set' : 'sets'}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 20,
                            ),
                          ),
                        ),
                        emptyText:
                            'No solved sets yet. Solve a set and sync to join!',
                      )
                    : scoreList<Score>(scores ??= load(), (row, index) {
                        final time = formatTime(
                          Duration(milliseconds: row.milliseconds),
                        );
                        final timed = RunMode.of(row.seed).timed;
                        return ListTile(
                          leading: Text('${index + 1}'),
                          title: Text(row.name),
                          subtitle: Text(
                            [
                              ?row.device,
                              row.seed,
                              if (timed) 'last set at $time',
                              '${row.mistakes} mistakes',
                            ].join(' · '),
                          ),
                          trailing: Text(
                            timed
                                ? '${row.sets} ${row.sets == 1 ? 'set' : 'sets'}'
                                : time,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 20,
                            ),
                          ),
                          onTap: () => seedActions(row.seed),
                        );
                      }, emptyText: 'No scores yet. Set the first time!'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
