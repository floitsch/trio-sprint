// Copyright (C) 2026 Florian Loitsch.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trio_sprint/data.dart';
import 'package:trio_sprint/game.dart';
import 'package:trio_sprint/leaderboard.dart';
import 'package:trio_sprint/practice.dart';
import 'package:trio_sprint/profile.dart';
import 'package:trio_sprint/profile_scores.dart';
import 'package:trio_sprint/sync.dart';
import 'package:trio_sprint/sync_screen.dart';

class FakeApi extends OnlineApi {
  static const guestName = 'Guest Otter 0042';
  bool offline = false;
  bool loseResponse = false;
  final uploadedScores = <String, Map<String, dynamic>>{};
  final attempts = <String, Map<String, dynamic>>{};
  final uploadedQuizScores = <String, Map<String, dynamic>>{};
  final names = <String, String>{};
  final rejected = <String>{};
  final calls = <String>[];
  Completer<void>? gate;
  String? gatePath;
  @override
  bool get configured => true;
  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    calls.add(path);
    if (offline) throw Exception('No connection');
    if (gate != null && (gatePath == null || gatePath == path)) {
      await gate!.future;
    }
    if (path == '/scores' && body == null) {
      return {
        'scores': [
          for (final score in uploadedScores.values)
            if (query?['seed'] == score['seed'])
              {
                ...score,
                'name':
                    names[score['player']] ??
                    (score['name'] == '' ? guestName : score['name']),
                'sets': (score['solutions'] as List).length,
              },
        ],
      };
    }
    if (path == '/scores') {
      if (rejected.contains(body!['seed'])) {
        throw const ApiException(409, 'Seed already submitted');
      }
      uploadedScores.putIfAbsent(body['seed'] as String, () => body);
    } else if (path == '/quiz-scores') {
      if (rejected.contains(body!['id'])) {
        throw const ApiException(409, 'Race already submitted');
      }
      uploadedQuizScores.putIfAbsent(body['id'] as String, () => body);
    } else if (path == '/attempts') {
      for (final attempt in body!['attempts'] as List) {
        attempts.putIfAbsent(
          '${body['player']}/${attempt['id']}',
          () => attempt as Map<String, dynamic>,
        );
      }
    } else if (path == '/players/name') {
      names[body!['player'] as String] = body['name'] as String;
    } else if (path == '/players/device') {
      return {'name': names[body!['player']]};
    } else if (path == '/players/profile') {
      return {
        'name': names[body!['player']],
        'devices': [
          {'label': 'This browser', 'current': 1},
          {'label': 'Android app', 'current': 0},
        ],
        'runs': uploadedScores.length,
        'quizzes': uploadedQuizScores.length,
        'solved': attempts.length,
      };
    } else if (path == '/players/scores') {
      return {'scores': uploadedScores.values.toList(), 'next': null};
    } else {
      throw StateError('Unexpected request: $path');
    }
    if (loseResponse) throw TimeoutException('Response lost after saving');
    return {
      'ok': true,
      if (path == '/scores' && body['name'] == '') 'guestName': guestName,
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> saveRun(
    PlayerData player,
    String seed, {
    bool publishDaily = false,
  }) async {
    final game = SetGame(seed: seed);
    final solutions = <List<int>>[];
    for (var i = 0; i < 5; i++) {
      final solution = findSet(game.board)!;
      solutions.add(solution.map((c) => c.id).toList());
      await player.recordPractice(
        PracticeBoard(
          cards: game.board.map((c) => c.id).toList(),
          milliseconds: 2000,
          source: 's2',
          seed: seed,
          solutionCards: solutions.last,
        ),
      );
      for (final card in solution) {
        game.pick(card.id);
      }
    }
    await player.queueScore(
      seed: seed,
      milliseconds: 10000,
      mistakes: 0,
      solutions: solutions,
      publishDaily: publishDaily,
    );
  }

  testWidgets(
    'a ranked daily publishes as a guest and the open board refreshes on upload and rename',
    (tester) async {
      const seed = 'd1-20240229';
      final player = await PlayerData.load();
      final api = FakeApi()..offline = true;
      final sync = SyncService(player, api: api);
      await saveRun(player, seed, publishDaily: true);
      await sync.sync();
      expect(api.uploadedScores, isEmpty);
      expect(player.savedScore(seed)?['status'], 'pending');
      api.offline = false;
      await tester.pumpWidget(
        MaterialApp(
          home: LeaderboardScreen(player: player, sync: sync, seed: seed),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No scores yet. Set the first time!'), findsOneWidget);

      await sync.sync();
      await tester.pumpAndSettle();
      expect(find.text(FakeApi.guestName), findsOneWidget);
      expect(player.savedScore(seed)?['guestName'], FakeApi.guestName);
      expect(player.nickname, isEmpty);
      expect(api.uploadedScores[seed]?['name'], '');
      expect(
        api.uploadedScores[seed]?.containsKey('dailyPublication'),
        isFalse,
      );

      await player.setNickname('Swift Otter');
      await sync.sync();
      await tester.pumpAndSettle();
      expect(find.text(FakeApi.guestName), findsNothing);
      expect(find.text('Swift Otter'), findsOneWidget);
      expect(api.uploadedScores.keys, [seed]);
      await tester.pumpWidget(const SizedBox());
      sync.dispose();
    },
  );

  testWidgets(
    'older unnamed daily scores publish only when selected in My scores',
    (tester) async {
      const selected = 'd1-20240228';
      const other = 'd1-20240229';
      final player = await PlayerData.load();
      final api = FakeApi();
      final sync = SyncService(player, api: api);
      await saveRun(player, selected);
      await saveRun(player, other);
      await player.setNickname('Swift Otter');
      await sync.sync();
      expect(api.uploadedScores, isEmpty);

      await tester.pumpWidget(
        MaterialApp(home: ProfileScoresScreen(sync: sync)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Publish score'), findsNWidgets(2));
      await tester.tap(find.text('Publish score').first);
      await tester.pumpAndSettle();
      expect(api.uploadedScores.keys, [selected]);
      expect(api.uploadedScores[selected]?['name'], 'Swift Otter');
      expect(find.text('Publish score'), findsOneWidget);
      expect(player.savedScore(other)?['status'], 'pending');
      await tester.pumpWidget(const SizedBox());
      sync.dispose();
    },
  );

  test('recognition scores and personal bests survive reopen, wait for a nickname and retry lost acknowledgements', () async {
    final player = await PlayerData.load();
    Future<void> queue(
      String id,
      int seconds,
      bool difficult,
      int correct,
      int mistakes,
    ) => player.queueQuizScore(
      id: id,
      seconds: seconds,
      difficult: difficult,
      correct: correct,
      mistakes: mistakes,
      answers: [
        [0, 40, 80, true],
      ],
    );
    await queue('a' * 48, 30, false, 4, 2);
    await queue('b' * 48, 60, false, 10, 0);
    await queue('c' * 48, 30, true, 20, 0);
    expect(player.quizBest(30, false), 2);
    expect(player.quizBest(60, false), 10);
    expect(player.quizBest(30, true), 20);
    expect(player.quizBest(180, false), isNull);
    expect(player.savedScores, isEmpty);
    final restored = await PlayerData.load();
    expect(restored.quizBest(30, false), 2);
    final api = FakeApi();
    final sync = SyncService(restored, api: api);
    await sync.sync();
    expect(api.uploadedQuizScores, isEmpty);
    expect(restored.pendingScores, 3);
    await restored.setNickname('Quiz player');
    api.loseResponse = true;
    await sync.sync();
    expect(restored.pendingScores, 3);
    expect(api.uploadedQuizScores, hasLength(1));
    sync.dispose();
    final reloaded = await PlayerData.load();
    api.loseResponse = false;
    final retry = SyncService(reloaded, api: api);
    await retry.sync();
    expect(reloaded.pendingScores, 0);
    expect(api.uploadedQuizScores, hasLength(3));
    expect(
      api.uploadedQuizScores.values.every(
        (s) => s['name'] == 'Quiz player' && !s.containsKey('game'),
      ),
      isTrue,
    );
    retry.dispose();
  });

  test('a rejected recognition score does not block later scores', () async {
    final player = await PlayerData.load();
    await player.setNickname('Quiz');
    for (final id in ['a', 'b']) {
      await player.queueQuizScore(
        id: id * 48,
        seconds: 30,
        difficult: false,
        correct: 1,
        mistakes: 0,
        answers: [
          [0, 40, 80, true],
        ],
      );
    }
    final api = FakeApi()..rejected.add('a' * 48);
    final sync = SyncService(player, api: api);
    await sync.sync();
    expect(player.pendingScores, 0);
    expect(player.rejectedScores, 1);
    expect(api.uploadedQuizScores.keys, ['b' * 48]);
    sync.dispose();
  });

  test(
    'offline runs survive reopen and upload once with their original nickname',
    () async {
      final player = await PlayerData.load();
      await player.setNickname('Before flight');
      await saveRun(player, 's2-1234abcd');
      final api = FakeApi()..offline = true;
      final first = SyncService(player, api: api);
      await first.sync();
      expect(player.pendingScores, 1);
      expect(player.pendingAttempts, 5);
      expect(first.error, contains('Saved on this device'));
      expect(first.probablyOffline, isTrue);
      first.dispose();

      final restored = await PlayerData.load();
      await restored.setNickname('After flight');
      final second = SyncService(restored, api: api);
      api.offline = false;
      await second.sync();
      expect(restored.pendingScores, 0);
      expect(restored.pendingAttempts, 0);
      expect(second.probablyOffline, isFalse);
      expect(api.uploadedScores.values.single['name'], 'Before flight');
      expect(api.attempts.length, 5);
      expect(restored.attemptsHistory.length, 5);
      final requests = api.calls.length;
      await second.sync();
      expect(api.calls.length, requests);
      second.dispose();
    },
  );

  test('lost acknowledgements retry idempotently after restart', () async {
    final player = await PlayerData.load();
    await player.setNickname('Pilot');
    await saveRun(player, 's2-1234abcd');
    final api = FakeApi()..loseResponse = true;
    final first = SyncService(player, api: api);
    await first.sync();
    expect(api.uploadedScores.length, 1);
    expect(player.pendingScores, 1);
    first.dispose();
    api.loseResponse = false;
    final restored = await PlayerData.load();
    final second = SyncService(restored, api: api);
    await second.sync();
    expect(api.uploadedScores.length, 1);
    expect(restored.pendingScores, 0);
    expect(restored.pendingAttempts, 0);
    second.dispose();
  });

  test('training-only players sync nicknames offline and rename without uploading history again', () async {
    final player = await PlayerData.load();
    final cards = SetGame(seed: 's2-1234abcd').board;
    await player.recordPractice(
      PracticeBoard(
        cards: cards.map((c) => c.id).toList(),
        source: 'training',
        solutionCards: findSet(cards)!.map((c) => c.id).toList(),
      ),
    );
    final api = FakeApi();
    final sync = SyncService(player, api: api);
    await sync.sync();
    expect(api.names, isEmpty);
    expect(player.pendingAttempts, 0);
    await player.setNickname('Training player');
    api.offline = true;
    await sync.sync();
    expect(player.nicknameNeedsSync, isTrue);
    sync.dispose();
    final restored = await PlayerData.load();
    final resumed = SyncService(restored, api: api);
    api.offline = false;
    await resumed.sync();
    expect(api.names[restored.player], 'Training player');
    expect(api.uploadedScores, isEmpty);
    expect(restored.nicknameNeedsSync, isFalse);
    final attempts = api.calls.where((path) => path == '/attempts').length;
    await restored.setNickname('New name');
    await resumed.sync();
    expect(api.names[restored.player], 'New name');
    expect(api.calls.where((path) => path == '/attempts'), hasLength(attempts));
    resumed.dispose();
  });

  test('unnamed scores wait while board history syncs; conflicts do not block later runs', () async {
    final player = await PlayerData.load();
    await saveRun(player, 's2-1234abcd');
    await saveRun(player, 's2-abcdef12');
    final api = FakeApi();
    final sync = SyncService(player, api: api);
    await sync.sync();
    expect(api.uploadedScores, isEmpty);
    expect(api.attempts.length, 10);
    expect(player.pendingScores, 2);
    await player.setNickname('Traveller');
    api.rejected.add('s2-1234abcd');
    await sync.sync();
    expect(player.pendingScores, 0);
    expect(player.rejectedScores, 1);
    expect(
      player.savedScore('s2-1234abcd')!['error'],
      'Seed already submitted',
    );
    expect(api.uploadedScores.keys, ['s2-abcdef12']);
    // A later replay can never replace the saved first attempt.
    await player.queueScore(
      seed: 's2-abcdef12',
      milliseconds: 10,
      mistakes: 0,
      solutions: [],
    );
    expect(player.savedScore('s2-abcdef12')!['milliseconds'], 10000);
    sync.dispose();
  });

  test('concurrent sync requests and new records during an upload do not lose data', () async {
    final player = await PlayerData.load();
    await player.setNickname('Traveller');
    await saveRun(player, 's2-1234abcd');
    final api = FakeApi()
      ..gate = Completer<void>()
      ..gatePath = '/attempts';
    final sync = SyncService(player, api: api);
    final first = sync.sync();
    final second = sync.sync();
    await Future<void>.delayed(Duration.zero);
    await saveRun(player, 's2-abcdef12');
    api.gate!.complete();
    await Future.wait([first, second]);
    expect(api.attempts.length, 10);
    expect(player.pendingAttempts, 0);
    expect(player.pendingScores, 0);
    expect(api.uploadedScores.keys, ['s2-1234abcd', 's2-abcdef12']);
    expect(api.calls.where((path) => path == '/attempts').length, 2);
    sync.dispose();
  });

  testWidgets(
    'offline status clears after automatic sync without a retry button',
    (tester) async {
      final player = await PlayerData.load();
      await player.setNickname('Traveller');
      await saveRun(player, 's2-1234abcd');
      final api = FakeApi()..offline = true;
      final sync = SyncService(player, api: api);
      await sync.sync();
      await tester.pumpWidget(MaterialApp(home: SyncScreen(sync: sync)));
      expect(find.textContaining('You may be offline.'), findsOneWidget);
      expect(find.textContaining('Sync now'), findsNothing);
      api.offline = false;
      await sync.sync();
      await tester.pump();
      expect(find.textContaining('You may be offline.'), findsNothing);
      expect(find.text('Nothing waiting to upload.'), findsOneWidget);
      expect(player.pendingScores, 0);
      await tester.pumpWidget(const SizedBox());
      sync.dispose();
    },
  );

  testWidgets('a profile name unlocks automatic upload from a saved score', (
    tester,
  ) async {
    final player = await PlayerData.load();
    await saveRun(player, 's2-1234abcd');
    final api = FakeApi();
    final sync = SyncService(player, api: api);
    await tester.pumpWidget(MaterialApp(home: ProfileScreen(sync: sync)));
    await tester.pumpAndSettle();
    expect(find.text('1 waiting for a name'), findsOneWidget);
    expect(find.textContaining('upload automatically'), findsOneWidget);
    await tester.tap(find.text('Set name'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Traveller');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Traveller'), findsOneWidget);
    expect(find.text('No scores waiting to upload'), findsOneWidget);
    expect(find.text('1 uploaded across your devices'), findsOneWidget);
    expect(api.uploadedScores['s2-1234abcd']?['name'], 'Traveller');
    await tester.pumpWidget(const SizedBox());
    sync.dispose();
  });

  test(
    'history uploads retain interruptions, skips and training constraints',
    () async {
      final player = await PlayerData.load();
      final exercise = TrainingExercise(differences: 2, completePair: true);
      for (final outcome in AttemptOutcome.values) {
        await player.recordPractice(
          PracticeBoard(
            cards: exercise.board.map((c) => c.id).toList(),
            anchors: exercise.solution.take(2).map((c) => c.id).toList(),
            differences: 2,
            milliseconds: 120000,
            source: 'training',
            outcome: outcome,
          ),
        );
      }
      final api = FakeApi()..loseResponse = true;
      final sync = SyncService(player, api: api);
      await sync.sync();
      expect(player.pendingAttempts, 5);
      api.loseResponse = false;
      await sync.sync();
      expect(api.attempts.length, 5);
      expect(
        api.attempts.values.map((a) => (a['board'] as Map)['outcome']).toSet(),
        AttemptOutcome.values.map((o) => o.name).toSet(),
      );
      expect(player.pendingAttempts, 0);
      sync.dispose();
    },
  );
}
