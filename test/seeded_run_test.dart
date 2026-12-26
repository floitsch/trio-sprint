import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:trio_sprint/card_view.dart';
import 'package:trio_sprint/daily.dart';
import 'package:trio_sprint/data.dart';
import 'package:trio_sprint/game.dart';
import 'package:trio_sprint/main.dart';

import 'support/controlled_stopwatch.dart';

class FailingAttemptStore extends InMemorySharedPreferencesStore {
  FailingAttemptStore() : super.withData({'flutter.player': 'test-player'});

  bool fail = true;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (fail && key.startsWith('flutter.attempt:')) return false;
    return super.setValue(valueType, key, value);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'daily runs enter only the daily board and replays are practice',
    (tester) async {
      SharedPreferences.setMockInitialValues({'best-s2': 99000, 'mode': '1m'});
      await tester.pumpWidget(const TrioSprintApp());
      await tester.pumpAndSettle();
      expect(
        find.text('Today’s daily challenge').hitTestable(),
        findsOneWidget,
      );
      final watch = ControlledStopwatch();
      final seed = todayDailySeed();
      expect(seed, dailySeed(DateTime.now()));
      final day = dayLabel(dailySeedDay(seed)!);
      await tester.pumpWidget(
        MaterialApp(
          home: GameScreen(
            stopwatch: watch,
            launchUri: Uri.parse(shareLink('seed', seed)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Daily challenge'), findsOneWidget);
      expect(find.text('$day · Five sets'), findsOneWidget);
      await tester.tap(find.text('Play today’s challenge'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(
        find.text('Daily challenge · $day · First attempt'),
        findsOneWidget,
      );
      expect(find.byTooltip('Restart run'), findsNothing);
      final opening = tester
          .widgetList<CardView>(find.byType(CardView))
          .map((view) => view.card)
          .toList();
      final third = opening
          .skip(2)
          .firstWhere((card) => !isSet([opening[0], opening[1], card]));
      for (final card in [opening[0], opening[1], third]) {
        await tester.tap(find.byKey(ValueKey('card-${card.id}')));
        await tester.pump();
      }
      for (final split in [2, 4, 6, 4, 4]) {
        watch.value += Duration(seconds: split);
        final cards = tester
            .widgetList<CardView>(find.byType(CardView))
            .map((v) => v.card)
            .toList();
        for (final card in findSet(cards)!) {
          await tester.tap(find.byKey(ValueKey('card-${card.id}')));
          await tester.pump();
        }
      }
      final player = await PlayerData.load();
      expect(player.savedScore(seed)?['dailyPublication'], isTrue);
      expect(player.best, 99000);
      expect(player.mode, RunMode.oneMinute);
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.ensureVisible(find.text('Share result'));
      await tester.tap(find.text('Share result'));
      await tester.pump();
      final lines = copied!.split('\n');
      expect(lines, [
        '📅 Trio Sprint Daily · $day',
        '⏱️ 20.00 s · 1 mistake',
        '🟩🟨🟥🟨🟨',
        '🟩 Fast · 🟨 Medium · 🟥 Slow (relative to this run)',
        '',
        shareLink('seed', seed),
      ]);
      await tester.tap(find.text('Replay daily (practice)'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(
        find.text('Daily challenge · $day · Practice replay'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const TrioSprintApp());
      await tester.pumpAndSettle();
      expect(find.text('Today’s daily challenge'), findsNothing);
      expect(find.text('Daily challenge'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a private daily keeps its run and boards local', (tester) async {
    final seed = todayDailySeed();
    await tester.pumpWidget(
      MaterialApp(
        home: GameScreen(launchUri: Uri.parse(shareLink('seed', seed))),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play privately'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('Private run'), findsOneWidget);

    for (var round = 0; round < 5; round++) {
      final cards = tester
          .widgetList<CardView>(find.byType(CardView))
          .map((view) => view.card)
          .toList();
      for (final card in findSet(cards)!) {
        await tester.tap(find.byKey(ValueKey('card-${card.id}')));
        await tester.pump();
      }
    }
    expect(
      find.text('Your time and boards stay on this device.'),
      findsOneWidget,
    );
    final player = await PlayerData.load();
    expect(player.savedScore(seed), isNull);
    expect(player.pendingAttempts, 0);
    expect(player.attemptsHistory, hasLength(5));
    expect(player.runHistory.single.completed, isTrue);
    expect(await player.claimSeed(seed), isFalse);

    await tester.pump(const Duration(seconds: 2));
    await tester.ensureVisible(find.text('Replay daily (practice)'));
    await tester.tap(find.text('Replay daily (practice)'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('Private run'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an archived daily link opens its own date as practice', (
    tester,
  ) async {
    const seed = 'd1-20240229';
    await tester.pumpWidget(
      MaterialApp(
        home: GameScreen(launchUri: Uri.parse(shareLink('seed', seed))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Daily challenge'), findsOneWidget);
    expect(find.text('2024-02-29 · Five sets'), findsOneWidget);
    expect(find.text('Play today’s challenge'), findsNothing);
    await tester.tap(find.text('Play as practice'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(
      find.text('Daily challenge · 2024-02-29 · Practice replay'),
      findsOneWidget,
    );
    final cards = tester.widgetList<CardView>(find.byType(CardView));
    expect(
      cards.map((view) => view.card.id),
      SetGame(seed: seed).board.map((card) => card.id),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'failed attempt storage is not labeled a replay and can recover',
    (tester) async {
      final store = FailingAttemptStore();
      SharedPreferencesStorePlatform.instance = store;
      await tester.pumpWidget(const TrioSprintApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start run'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(
        find.textContaining('Practice only · storage unavailable'),
        findsOneWidget,
      );
      expect(find.textContaining('Practice replay'), findsNothing);
      for (var round = 0; round < 5; round++) {
        final cards = tester
            .widgetList<CardView>(find.byType(CardView))
            .map((v) => v.card)
            .toList();
        for (final card in findSet(cards)!) {
          await tester.tap(find.byKey(ValueKey('card-${card.id}')));
          await tester.pump();
        }
      }
      expect(
        find.text(
          'Practice only. Device storage is unavailable, so this run cannot enter the leaderboard.',
        ),
        findsOneWidget,
      );
      final player = await PlayerData.load();
      expect(player.savedScores, isEmpty);
      store.fail = false;
      await tester.pump(const Duration(seconds: 2));
      await tester.ensureVisible(find.text('Replay seed (practice)'));
      await tester.tap(find.text('Replay seed (practice)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('First time'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(find.textContaining('First attempt · '), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test('sprint and daily runs match server fixtures and ignore tap order', () {
    final fixtures =
        jsonDecode(File('test/run_fixtures.json').readAsStringSync()) as List;
    for (final fixture in fixtures) {
      final game = SetGame(seed: fixture['seed'] as String);
      for (var pass = 0; pass < 2; pass++) {
        for (var round = 0; round < 5; round++) {
          expect(game.board.map((c) => c.id), fixture['boards'][round]);
          final solution = (fixture['solutions'][round] as List).cast<int>();
          for (final id in pass == 0 ? solution : solution.reversed) {
            game.pick(id);
          }
          expect(game.streak, round + 1);
        }
        expect(game.finished, isTrue);
        game.restart();
      }
    }
  });

  test('500 s2 runs preserve nine cards and reproduce the full path', () {
    for (var seed = 0; seed < 500; seed++) {
      final value = 's2-${seed.toRadixString(16).padLeft(8, '0')}';
      final game = SetGame(seed: value);
      final replay = SetGame(seed: value);
      for (var round = 0; round < 5; round++) {
        final before = game.board.map((c) => c.id).toList();
        final solution = findSet(
          seed.isEven ? game.board : game.board.reversed.toList(),
        )!;
        for (final card in solution) {
          game.pick(card.id);
        }
        for (final card in solution.reversed) {
          replay.pick(card.id);
        }
        expect(game.board.map((c) => c.id), replay.board.map((c) => c.id));
        expect(game.board.map((c) => c.id).toSet().length, 12);
        final removed = solution.map((c) => c.id).toSet();
        for (var i = 0; i < 12; i++) {
          if (!removed.contains(before[i]) || round == 4) {
            expect(game.board[i].id, before[i]);
          }
        }
        expect(findSet(game.board), isNotNull);
      }
    }
  });

  test('different set choices may branch a seeded run', () {
    final first = SetGame(seed: 's2-00000000');
    final second = SetGame(seed: 's2-00000000');
    final a = findSet(first.board)!;
    final b = findSet(second.board.reversed.toList())!;
    expect(a.map((c) => c.id).toSet(), isNot(b.map((c) => c.id).toSet()));
    for (final c in a) {
      first.pick(c.id);
    }
    for (final c in b) {
      second.pick(c.id);
    }
    expect(first.board.map((c) => c.id), isNot(second.board.map((c) => c.id)));
  });

  test('new and legacy runs have separate personal bests', () async {
    SharedPreferences.setMockInitialValues({'best': 1000});
    final player = await PlayerData.load();
    expect(player.best, isNull);
    await player.saveBest(10000, seed: 's2-1234abcd');
    expect(player.best, 10000);
    expect(player.bestForSeed('s1-1234abcd'), 1000);
    await player.saveBest(500, seed: 's1-1234abcd');
    expect(player.best, 10000);
    expect(player.bestForSeed('s1-1234abcd'), 500);
  });

  testWidgets(
    'restart uses a fresh seed while replay keeps the completed seed',
    (tester) async {
      await tester.pumpWidget(const TrioSprintApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start run'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      String shownSeed() => tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data ?? '')
          .singleWhere((text) => text.startsWith('First attempt · '))
          .split(' · ')
          .last;
      final original = shownSeed();
      await tester.tap(find.byTooltip('Restart run'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      final fresh = shownSeed();
      expect(fresh, isNot(original));
      for (var round = 0; round < 5; round++) {
        final cards = tester
            .widgetList<CardView>(find.byType(CardView))
            .map((view) => view.card)
            .toList();
        for (final card in findSet(cards)!) {
          await tester.tap(find.byKey(ValueKey('card-${card.id}')));
          await tester.pump();
        }
      }
      // Random seeds are new by construction; without a nickname (or API)
      // nothing uploads automatically, so the button remains.
      expect(find.text('First time on this seed?'), findsNothing);
      expect(
        find.text(
          'Saved on this device. Add a nickname to publish your score.',
        ),
        findsOneWidget,
      );
      expect(find.text('Submit high score'), findsOneWidget);
      final player = await PlayerData.load();
      expect(player.runHistory, hasLength(2));
      final completed = player.runHistory.where((r) => r.completed).single;
      expect(completed.seed, fresh);
      expect(completed.sets, 5);
      expect(completed.milliseconds, player.best);
      expect(
        player.runHistory.where((r) => !r.completed).single.seed,
        original,
      );
      await tester.ensureVisible(find.text('Replay seed (practice)'));
      await tester.tap(find.text('Replay seed (practice)'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Practice replay · $fresh'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final duringCountdown in [true, false]) {
    testWidgets(
      'abandon cancels the run and preserves first-attempt status; countdown=$duringCountdown',
      (tester) async {
        await tester.pumpWidget(const TrioSprintApp());
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Run a seed'));
        await tester.tap(find.text('Run a seed'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 's2-1234abcd');
        await tester.tap(find.text('Run seed'));
        await tester.pumpAndSettle();
        expect(find.text('First time on this seed?'), findsOneWidget);
        await tester.tap(find.text('First time'));
        await tester.pump();
        await tester.pump();
        expect(find.text('2'), findsOneWidget);
        if (!duringCountdown) {
          await tester.pump(const Duration(seconds: 2));
          final board = tester
              .widgetList<CardView>(find.byType(CardView))
              .map((v) => v.card)
              .toList();
          final wrong = [
            board[0],
            board[1],
            board.skip(2).firstWhere((c) => !isSet([board[0], board[1], c])),
          ];
          for (final card in wrong) {
            await tester.tap(find.byKey(ValueKey('card-${card.id}')));
            await tester.pump();
          }
        }
        await tester.tap(find.text('Abandon'));
        if (!duringCountdown) {
          await tester.pump();
          await tester.tap(find.text('Interrupted'));
        }
        await tester.pump(const Duration(seconds: 3));
        expect(find.text('Start run'), findsOneWidget);
        expect(find.byKey(const ValueKey('countdown')), findsNothing);
        expect(find.byKey(const ValueKey('timer')), findsNothing);
        final player = await PlayerData.load();
        expect(player.runHistory.single.completed, isFalse);
        expect(player.runHistory.single.seed, 's2-1234abcd');
        expect(await player.claimSeed('s2-1234abcd'), isFalse);
        if (!duringCountdown) {
          expect(player.practiceHistory, isEmpty);
          expect(player.attemptsHistory.single.mistakes, 1);
        }
        await tester.ensureVisible(find.text('Run a seed'));
        await tester.tap(find.text('Run a seed'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 's2-1234abcd');
        await tester.tap(find.text('Run seed'));
        await tester.pumpAndSettle();
        // This device already knows the seed, so there is nothing to ask.
        expect(find.text('First time on this seed?'), findsNothing);
        await tester.pump(const Duration(seconds: 2));
        expect(find.text('Practice replay · s2-1234abcd'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        expect(tester.takeException(), isNull);
      },
    );
  }

  Future<void> typeSeed(WidgetTester tester, String seed) async {
    await tester.ensureVisible(find.text('Run a seed'));
    await tester.tap(find.text('Run a seed'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), seed);
    await tester.tap(find.text('Run seed'));
    await tester.pumpAndSettle();
  }

  testWidgets('typed seeds that were played elsewhere become practice', (
    tester,
  ) async {
    await tester.pumpWidget(const TrioSprintApp());
    await tester.pumpAndSettle();
    await typeSeed(tester, 's2-0000abcd');
    await tester.tap(find.text('Played before'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Practice replay · s2-0000abcd'), findsOneWidget);
    final player = await PlayerData.load();
    expect(await player.hasAttempted('s2-0000abcd'), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cancelling the first-attempt question does not use the seed', (
    tester,
  ) async {
    await tester.pumpWidget(const TrioSprintApp());
    await tester.pumpAndSettle();
    await typeSeed(tester, 's2-0000abcd');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Start run'), findsOneWidget);
    final player = await PlayerData.load();
    expect(await player.hasAttempted('s2-0000abcd'), isFalse);
    await typeSeed(tester, 's2-0000abcd');
    expect(find.text('First time on this seed?'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
