// Copyright (C) 2026 Florian Loitsch.
import 'package:flutter/material.dart';

import 'data.dart';
import 'devices.dart';
import 'leaderboard.dart';
import 'merge_request.dart';
import 'practice.dart';
import 'profile_scores.dart';
import 'statistics.dart';
import 'sync.dart';
import 'sync_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.sync});
  final SyncService sync;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  PlayerData get player => widget.sync.player;
  Map<String, dynamic>? profile;
  bool loading = false;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    if (loading || !widget.sync.api.configured) return;
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final previous = player.nickname;
      final data = await widget.sync.api.playerDevice(
        player.player,
        profile: true,
      );
      if (!mounted) return;
      await player.useProfileName(data['name'] as String?, previous);
      if (mounted) setState(() => profile = data);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> editName() async {
    try {
      if (!await editNickname(context, player)) return;
      await widget.sync.sync();
      if (mounted) await refresh();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save your name. Try again.')),
        );
      }
    }
  }

  Future<void> open(Widget screen, {bool reload = false}) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted && reload) await refresh();
  }

  Widget heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 4),
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );

  Widget syncStatus(SyncService sync, int pending, int rejected) {
    final privateDaily = player.savedScores
        .where(PlayerData.dailyScoreAwaitsPublication)
        .length;
    final ready = player.scoresReadyToUpload.length;
    final needsName = pending - ready - privateDaily;
    final status = switch ((
      sync.api.configured,
      ready,
      sync.busy,
      sync.probablyOffline,
    )) {
      (false, _, _, _) => 'Online scores are unavailable in this build.',
      (_, > 0, true, _) => 'Uploading $ready saved scores…',
      (_, > 0, _, true) => '$ready waiting for a connection',
      (_, > 0, _, _) => '$ready waiting to upload automatically',
      _ when needsName > 0 => '$needsName waiting for a name',
      _ => 'No scores waiting to upload',
    };
    return ListTile(
      leading: const Icon(Icons.cloud_upload_outlined),
      title: Text(status),
      subtitle: Text(
        'Ranked daily scores upload automatically under a guest name if you haven’t picked a nickname.'
        '${privateDaily == 0 ? '' : '\nPublish older daily scores from My scores.'}'
        '${rejected == 0 ? '' : '\n$rejected could not be uploaded. See sync details.'}',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => open(SyncScreen(sync: sync)),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Profile'),
      actions: [
        if (widget.sync.api.configured)
          IconButton(
            tooltip: 'Refresh profile',
            onPressed: loading ? null : refresh,
            icon: const Icon(Icons.refresh),
          ),
      ],
    ),
    body: ListenableBuilder(
      listenable: widget.sync,
      builder: (context, _) {
        final sync = widget.sync;
        final localScores = player.allSavedScores;
        final pending = localScores
            .where((row) => row['status'] == 'pending')
            .length;
        final rejected = localScores
            .where((row) => row['status'] == 'rejected')
            .length;
        final devices = (profile?['devices'] as List?)
            ?.cast<Map<String, dynamic>>();
        final solved = player.attemptsHistory
            .where((board) => board.outcome == AttemptOutcome.solved)
            .length;
        final count = profile == null
            ? null
            : (profile!['runs'] as int) + (profile!['quizzes'] as int);
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                if (sync.pendingMergeReviews case final pendingReviews?)
                  ListTile(
                    leading: const Icon(Icons.notifications_outlined),
                    title: const Text('Merge review inbox'),
                    subtitle: Text(
                      pendingReviews == 1
                          ? '1 request waiting for review'
                          : '$pendingReviews requests waiting for review',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: sync.openReviewInbox,
                  ),
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(
                    player.nickname.isEmpty
                        ? 'Choose a leaderboard name'
                        : player.nickname,
                  ),
                  subtitle: const Text('Leaderboard name'),
                  trailing: TextButton(
                    onPressed: editName,
                    child: Text(
                      player.nickname.isEmpty ? 'Set name' : 'Edit name',
                    ),
                  ),
                ),
                syncStatus(sync, pending, rejected),
                if (loading) const LinearProgressIndicator(),
                if (failed)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(
                      'Could not refresh your online profile. You can still view scores and stats saved here.',
                    ),
                  ),
                heading('My scores and stats'),
                ListTile(
                  leading: const Icon(Icons.emoji_events_outlined),
                  title: const Text('My scores'),
                  subtitle: Text(
                    count == null
                        ? '${localScores.length} saved here'
                        : '$count uploaded across your devices',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => open(ProfileScoresScreen(sync: sync)),
                ),
                if (profile != null)
                  ListTile(
                    leading: const Icon(Icons.bar_chart),
                    title: Text('${profile!['solved']} sets solved'),
                    subtitle: const Text('Uploaded from all linked devices'),
                  ),
                ListTile(
                  leading: const Icon(Icons.insights_outlined),
                  title: const Text('Detailed statistics'),
                  subtitle: Text('$solved sets solved on this device'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => open(StatisticsScreen(player: player)),
                ),
                heading('Devices'),
                if (devices == null)
                  ListTile(
                    leading: const Icon(Icons.devices),
                    title: const Text('This device'),
                    subtitle: Text(
                      loading
                          ? 'Checking for linked devices…'
                          : 'Linked devices are unavailable right now.',
                    ),
                  ),
                for (final device in devices ?? <Map<String, dynamic>>[])
                  ListTile(
                    leading: const Icon(Icons.devices),
                    title: Text(device['label'] as String? ?? 'Unknown device'),
                    subtitle: Text(
                      device['current'] == 1
                          ? 'This device'
                          : device['lastSeen'] == null
                          ? 'Linked device'
                          : 'Last seen ${device['lastSeen'].toString().substring(0, 10)}',
                    ),
                  ),
                ListTile(
                  leading: const Icon(Icons.qr_code),
                  title: const Text('Link devices'),
                  subtitle: const Text(
                    'Use a code or scan a QR code when you have both devices.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: sync.api.configured
                      ? () => open(DevicesScreen(player: player), reload: true)
                      : null,
                ),
                ListTile(
                  leading: const Icon(Icons.merge_type),
                  title: const Text('Request account merge'),
                  subtitle: const Text(
                    'Ask for a review when you no longer have your other device.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: sync.api.configured
                      ? () => open(MergeRequestScreen(sync: sync), reload: true)
                      : null,
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
