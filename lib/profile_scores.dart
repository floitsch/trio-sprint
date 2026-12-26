// Copyright (C) 2026 Florian Loitsch.
import 'package:flutter/material.dart';

import 'daily.dart';
import 'data.dart';
import 'game.dart';
import 'quiz_leaderboard.dart';
import 'statistics.dart';
import 'sync.dart';

class ProfileScoresScreen extends StatefulWidget {
  const ProfileScoresScreen({super.key, required this.sync});
  final SyncService sync;

  @override
  State<ProfileScoresScreen> createState() => _ProfileScoresScreenState();
}

class _ProfileScoresScreenState extends State<ProfileScoresScreen> {
  bool quiz = false;
  bool loading = false;
  bool failed = false;
  bool publishing = false;
  int? next;
  final uploaded = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    if (widget.sync.api.configured) load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      failed = false;
    });
    final selected = quiz;
    try {
      final result = await widget.sync.api.request(
        '/players/scores',
        body: {
          'player': widget.sync.player.player,
          'game': quiz ? 'quiz' : 'sets',
          'before': ?next,
        },
      );
      if (!mounted || selected != quiz) return;
      setState(() {
        uploaded.addAll(
          (result['scores'] as List).cast<Map<String, dynamic>>(),
        );
        next = result['next'] as int?;
      });
    } catch (_) {
      if (mounted && selected == quiz) setState(() => failed = true);
    } finally {
      if (mounted && selected == quiz) setState(() => loading = false);
    }
  }

  Future<void> publish(String seed) async {
    setState(() => publishing = true);
    try {
      await widget.sync.player.publishSavedDailyScore(seed);
      await widget.sync.sync();
      if (mounted &&
          widget.sync.player.savedScore(seed)?['status'] == 'synced') {
        uploaded.clear();
        next = null;
        await load();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save your choice. Try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => publishing = false);
    }
  }

  Widget savedScoreTile(Map<String, dynamic> row) {
    if (PlayerData.dailyScoreAwaitsPublication(row)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          scoreTile(row, status: 'Private on this device'),
          TextButton(
            onPressed: loading || publishing
                ? null
                : () => publish(row['seed'] as String),
            child: const Text('Publish score'),
          ),
        ],
      );
    }
    return scoreTile(
      row,
      status: switch (row['status']) {
        'pending' => 'Waiting to upload',
        'rejected' => 'Could not upload',
        _ => null,
      },
    );
  }

  Widget scoreTile(Map<String, dynamic> row, {String? status}) {
    final mistakes = row['mistakes'];
    if (quiz) {
      final correct = row['correct'] as int;
      final hard = row['difficult'] == true || row['difficult'] == 1;
      return ListTile(
        title: Text(
          'Yes / No · ${quizDurationLabel(row['seconds'] as int)}${hard ? ' · Difficult' : ''}',
        ),
        subtitle: Text(
          '$correct correct · $mistakes wrong${status == null ? '' : ' · $status'}',
        ),
        trailing: Text('${correct - (mistakes as int)} points'),
      );
    }
    final seed = row['seed'] as String;
    final mode = RunMode.of(seed);
    final day = dailySeedDay(seed);
    final time = seconds(row['milliseconds'] as int);
    final sets = row['sets'] ?? (row['solutions'] as List).length;
    return ListTile(
      title: Text(
        day == null ? mode.label : 'Daily challenge · ${dayLabel(day)}',
      ),
      subtitle: Text([seed, '$mistakes mistakes', ?status].join(' · ')),
      trailing: Text(mode.timed ? '$sets sets · $time' : time),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('My scores'),
      actions: [
        if (widget.sync.api.configured)
          IconButton(
            tooltip: 'Refresh my scores',
            onPressed: loading || publishing
                ? null
                : () {
                    uploaded.clear();
                    next = null;
                    load();
                  },
            icon: const Icon(Icons.refresh),
          ),
      ],
    ),
    body: ListenableBuilder(
      listenable: widget.sync,
      builder: (context, _) {
        final api = widget.sync.api;
        final player = widget.sync.player;
        final local = (quiz ? player.savedQuizScores : player.savedScores)
            .where(
              (row) => failed || !api.configured || row['status'] != 'synced',
            );
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Find sets')),
                    ButtonSegment(value: true, label: Text('Yes / No')),
                  ],
                  selected: {quiz},
                  onSelectionChanged: loading || publishing
                      ? null
                      : (values) {
                          setState(() {
                            quiz = values.single;
                            uploaded.clear();
                            next = null;
                          });
                          if (api.configured) load();
                        },
                ),
                if (local.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.only(top: 16),
                    child: Text('Saved on this device'),
                  ),
                  for (final row in local) savedScoreTile(row),
                ],
                if (uploaded.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.only(top: 16),
                    child: Text('Uploaded scores'),
                  ),
                  for (final row in uploaded) scoreTile(row),
                ],
                if (loading) const LinearProgressIndicator(),
                if (failed)
                  TextButton(
                    onPressed: load,
                    child: const Text(
                      'Could not load online scores. Try again',
                    ),
                  )
                else if (next != null && !loading && !publishing)
                  TextButton(
                    onPressed: load,
                    child: const Text('Show more scores'),
                  ),
                if (!loading && !failed && local.isEmpty && uploaded.isEmpty)
                  const ListTile(title: Text('No scores in this mode yet.')),
              ],
            ),
          ),
        );
      },
    ),
  );
}
