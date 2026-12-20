// Copyright (C) 2026 Florian Loitsch.
import 'package:flutter/material.dart';

import 'data.dart';
import 'sync.dart';

class MergeRequestScreen extends StatefulWidget {
  const MergeRequestScreen({super.key, required this.sync});
  final SyncService sync;

  @override
  State<MergeRequestScreen> createState() => _MergeRequestScreenState();
}

class _MergeRequestScreenState extends State<MergeRequestScreen> {
  late final nickname = TextEditingController(
    text: widget.sync.player.nickname,
  );
  final note = TextEditingController();
  List<Map<String, dynamic>> accounts = [];
  List<Map<String, dynamic>> requests = [];
  Map<String, dynamic>? target;
  String? message;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    run(loadRequests);
  }

  @override
  void dispose() {
    nickname.dispose();
    note.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> call(
    String path, [
    Map<String, dynamic> fields = const {},
  ]) => widget.sync.api.request(
    path,
    body: {'player': widget.sync.player.player, ...fields},
  );

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await work();
    } on ApiException catch (error) {
      if (mounted) setState(() => message = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => message = 'Could not connect. Try again when online.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> loadRequests() async {
    final result = await call('/players/merge-requests');
    if (!mounted) return;
    setState(
      () =>
          requests = (result['requests'] as List).cast<Map<String, dynamic>>(),
    );
  }

  Future<void> search() => run(() async {
    setState(() {
      target = null;
      accounts = [];
    });
    final result = await call('/players/merge-candidates', {
      'name': nickname.text.trim(),
    });
    if (!mounted) return;
    setState(() {
      accounts = (result['accounts'] as List).cast<Map<String, dynamic>>();
      if (accounts.isEmpty) message = 'No other account found with that name.';
    });
  });

  Future<void> submit() => run(() async {
    await call('/players/merge-requests', {
      'target': target!['id'],
      'note': note.text,
    });
    if (!mounted) return;
    setState(() {
      target = null;
      accounts = [];
      message = 'Request sent for review.';
      note.clear();
    });
    await loadRequests();
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Request account merge'),
      actions: [
        IconButton(
          tooltip: 'Refresh requests',
          onPressed: busy ? null : () => run(loadRequests),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Find the other account by its leaderboard name. An administrator will review your request before combining scores and linked devices.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: nickname,
              enabled: !busy,
              maxLength: 24,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => search(),
              onChanged: (_) {
                if (accounts.isNotEmpty) {
                  setState(() {
                    accounts = [];
                    target = null;
                  });
                }
              },
              decoration: const InputDecoration(
                labelText: 'Other account’s leaderboard name',
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: busy ? null : search,
                child: const Text('Find accounts'),
              ),
            ),
            for (final account in accounts)
              ListTile(
                enabled: !busy,
                leading: Icon(
                  target == account
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                selected: target == account,
                title: Text(account['name'] as String),
                subtitle: Text(
                  [
                    account['device'] as String? ?? 'Device unknown',
                    if (account['lastSeen'] case final String seen)
                      'last seen ${seen.substring(0, 10)}',
                  ].join(' · '),
                ),
                onTap: () => setState(() => target = account),
              ),
            if (target != null) ...[
              TextField(
                controller: note,
                enabled: !busy,
                maxLength: 500,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Note for the administrator',
                  hintText: 'Which device was it? Include a detail that can help verify it’s yours.',
                ),
              ),
              FilledButton(
                onPressed: busy ? null : submit,
                child: const Text('Send merge request'),
              ),
            ],
            if (busy) const LinearProgressIndicator(),
            if (message != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Semantics(liveRegion: true, child: Text(message!)),
              ),
            if (requests.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Your requests',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              for (final request in requests)
                ListTile(
                  title: Text(request['name'] as String),
                  subtitle: Text(
                    request['createdAt'].toString().substring(0, 10),
                  ),
                  trailing: Text(switch (request['state']) {
                    'approved' => 'Approved',
                    'declined' => 'Declined',
                    _ => 'Pending review',
                  }),
                ),
            ],
          ],
        ),
      ),
    ),
  );
}
