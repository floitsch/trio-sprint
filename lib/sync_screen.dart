// Copyright (C) 2026 Florian Loitsch.
import 'package:flutter/material.dart';

import 'data.dart';
import 'leaderboard.dart';
import 'sync.dart';

class SyncScreen extends StatelessWidget {
  const SyncScreen({super.key, required this.sync});
  final SyncService sync;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Offline & sync')),
    body: ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final player = sync.player;
        final privateDaily = player.savedScores
            .where(PlayerData.dailyScoreAwaitsPublication)
            .length;
        final pending = player.pendingScores - privateDaily;
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            ListTile(
              leading: Icon(
                sync.offlineReady ? Icons.offline_pin : Icons.downloading,
              ),
              title: Text(
                sync.offlineReady
                    ? 'Ready for offline play'
                    : 'Offline download not ready yet',
              ),
              subtitle: Text(
                sync.offlineReady
                    ? 'Solo runs, training and statistics work in airplane mode.'
                    : 'Keep the app open online until it has downloaded. Then check again before travelling.',
              ),
            ),
            const Text(
              'Every board attempt and eligible score is saved on this device first. Uploads retry when you return to the app and every 30 seconds while it is open. Multiplayer and live leaderboards need a connection.',
            ),
            const SizedBox(height: 16),
            ListTile(
              title: const Text('Scores waiting to upload'),
              trailing: Text('$pending'),
            ),
            if (privateDaily > 0)
              const Text(
                'Publish older daily scores from Profile → My scores.',
              ),
            ListTile(
              title: const Text('Board attempts waiting to upload'),
              trailing: Text('${player.pendingAttempts}'),
            ),
            if (player.nicknameNeedsSync)
              const ListTile(title: Text('Nickname update waiting to upload')),
            if (player.nickname.isEmpty) ...[
              const Text(
                'Ranked daily scores can upload under a guest name. Add a nickname to publish other scores and appear in Total sets.',
              ),
              TextButton(
                onPressed: () async {
                  if (await editNickname(context, player)) await sync.sync();
                },
                child: const Text('Set nickname'),
              ),
            ],
            if (!sync.api.configured)
              const Text(
                'This build has no sync server configured. Everything stays saved locally.',
              ),
            if (sync.probablyOffline)
              const Text(
                'You may be offline. Everything is saved on this device and will sync automatically when you reconnect.',
              )
            else if (sync.error != null)
              const Text('Uploads are waiting. Retrying automatically.'),
            if (pending == 0 &&
                player.pendingAttempts == 0 &&
                !player.nicknameNeedsSync)
              const Text('Nothing waiting to upload.'),
            if (sync.busy) const Text('Syncing…'),
            for (final score in player.allSavedScores.where(
              (s) => s['status'] == 'rejected',
            ))
              ListTile(
                title: Text(
                  'Score not accepted: ${score['seed'] ?? 'Yes / No race'}',
                ),
                subtitle: Text(
                  '${score['error']}\nThe original score is still saved on this device.',
                ),
              ),
            const SizedBox(height: 16),
            const Text(
              'Board history is uploaded separately from public high scores. Device linking still combines leaderboard identity; this screen does not download another device’s statistics.',
            ),
          ],
        );
      },
    ),
  );
}
