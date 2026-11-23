import 'dart:math';

import 'daily.dart';

/// The 81 unique combinations of four attributes with three values each.
class SetCard {
  const SetCard(this.id);

  final int id;
  int get count => id % 3 + 1;
  int get shape => id ~/ 3 % 3;
  int get color => id ~/ 9 % 3;
  int get fill => id ~/ 27 % 3;

  List<int> get attributes => [count - 1, shape, color, fill];

  String get description =>
      '$count ${['red', 'green', 'purple'][color]} '
      '${['solid', 'striped', 'outlined'][fill]} '
      '${['oval', 'diamond', 'squiggle'][shape]}${count == 1 ? '' : 's'}';
}

bool isSet(List<SetCard> cards) {
  if (cards.length != 3 || cards.map((c) => c.id).toSet().length != 3) {
    return false;
  }
  for (var attribute = 0; attribute < 4; attribute++) {
    if (cards.fold(0, (sum, c) => sum + c.attributes[attribute]) % 3 != 0) {
      return false;
    }
  }
  return true;
}

List<SetCard>? findSet(List<SetCard> cards) {
  for (var a = 0; a < cards.length - 2; a++) {
    for (var b = a + 1; b < cards.length - 1; b++) {
      for (var c = b + 1; c < cards.length; c++) {
        final candidate = [cards[a], cards[b], cards[c]];
        if (isSet(candidate)) return candidate;
      }
    }
  }
  return null;
}

enum PickResult { selected, deselected, wrong, correct, finished }

/// Sprints end after five sets. Timed runs count sets until the time is up.
/// The mode is part of the seed, so a seed is only ever attempted in one mode.
enum RunMode {
  sprint('s2', null, 'Five sets', '5 sets'),
  oneMinute('1m', Duration(minutes: 1), 'One minute', '1 min'),
  threeMinutes('3m', Duration(minutes: 3), 'Three minutes', '3 min');

  const RunMode(this.prefix, this.limit, this.label, this.shortLabel);
  final String prefix;
  final Duration? limit;
  final String label;
  final String shortLabel;
  bool get timed => limit != null;

  static RunMode of(String seed) => values.firstWhere(
    (mode) => seed.startsWith('${mode.prefix}-'),
    orElse: () => sprint,
  );
}

/// Timed seeds deal like s2 seeds, but from a different starting state, so the
/// same digits in another mode reveal nothing about the boards.
int seedState(String seed) {
  if (seed.startsWith('d1-')) {
    // Daily seeds use the calendar date and their own fixed starting state.
    return int.parse(seed.substring(3)) ^ 0xd135a74f;
  }
  final digits = int.parse(seed.substring(3), radix: 16);
  return switch (RunMode.of(seed)) {
    RunMode.sprint => digits,
    RunMode.oneMinute => digits ^ 0x9e3779b9,
    RunMode.threeMinutes => digits ^ 0x7f4a7c15,
  };
}

class SetGame {
  SetGame({Random? random, this.seed}) : _random = random ?? Random() {
    restart();
  }

  final Random _random;
  final String? seed;
  List<List<SetCard>>? _rounds;
  SeedRandom? _seedRandom;
  final List<SetCard> board = [];
  final List<SetCard> _deck = [];
  final Set<int> selected = {};
  int streak = 0;
  int mistakes = 0;
  RunMode get mode => seed == null ? RunMode.sprint : RunMode.of(seed!);
  bool get finished => !mode.timed && streak == 5;

  void restart() {
    streak = 0;
    mistakes = 0;
    selected.clear();
    board.clear();
    _rounds = null;
    _seedRandom = null;
    if (seed != null && normalizeSeed(seed!) != seed) {
      throw ArgumentError('Invalid seed');
    }
    if (seed?.startsWith('s1-') == true) {
      _rounds = seededBoards(seed!);
      board.addAll(_rounds!.first);
      return;
    }
    if (seed != null) {
      _seedRandom = SeedRandom(seedState(seed!));
    }
    _deck
      ..clear()
      ..addAll(List.generate(81, SetCard.new));
    _shuffleDeck();
    _deal(12);
    _ensureSet(const [9, 10, 11]);
  }

  PickResult pick(int id) {
    if (finished || !board.any((card) => card.id == id)) {
      return PickResult.selected;
    }
    if (selected.remove(id)) return PickResult.deselected;
    selected.add(id);
    if (selected.length < 3) return PickResult.selected;
    final chosen = board.where((card) => selected.contains(card.id)).toList();
    if (!isSet(chosen)) {
      selected.clear();
      mistakes++;
      return PickResult.wrong;
    }
    streak++;
    if (finished) {
      selected.clear();
      return PickResult.finished;
    }
    if (_rounds != null) {
      board
        ..clear()
        ..addAll(_rounds![streak]);
      selected.clear();
      return PickResult.correct;
    }
    if (_deck.length < 3) _refreshDeck();
    final lastDealtPositions = <int>[];
    for (var i = 0; i < board.length; i++) {
      if (selected.contains(board[i].id)) {
        board[i] = _deck.removeLast();
        lastDealtPositions.add(i);
      }
    }
    selected.clear();
    _ensureSet(lastDealtPositions);
    return PickResult.correct;
  }

  void _deal(int count) {
    for (var i = 0; i < count && _deck.isNotEmpty; i++) {
      board.add(_deck.removeLast());
    }
  }

  void _ensureSet(List<int> lastDealtPositions) {
    var attempts = 0;
    while (findSet(board) == null) {
      if (attempts++ == 100) {
        // A bounded fallback: keep the other nine cards and complete a pair
        // among them. Only a newly dealt position may change.
        final kept = [
          for (var i = 0; i < board.length; i++)
            if (!lastDealtPositions.contains(i)) board[i],
        ];
        var id = 0;
        var place = 1;
        for (var i = 0; i < 4; i++) {
          id +=
              ((6 - kept[0].attributes[i] - kept[1].attributes[i]) % 3) * place;
          place *= 3;
        }
        board[lastDealtPositions.first] = SetCard(id);
        _deck.removeWhere((card) => card.id == id);
        return;
      }
      if (_deck.length < 3) _refreshDeck();
      for (final position in lastDealtPositions) {
        board[position] = _deck.removeLast();
      }
    }
  }

  void _refreshDeck() {
    final boardIds = board.map((card) => card.id).toSet();
    _deck
      ..clear()
      ..addAll(
        List.generate(
          81,
          SetCard.new,
        ).where((card) => !boardIds.contains(card.id)),
      );
    _shuffleDeck();
  }

  void _shuffleDeck() {
    if (_seedRandom != null) {
      _seedRandom!.shuffle(_deck);
    } else {
      _deck.shuffle(_random);
    }
  }
}

String formatTime(Duration duration) {
  final hundredths = duration.inMilliseconds ~/ 10;
  final seconds = hundredths ~/ 100;
  final fraction = (hundredths % 100).toString().padLeft(2, '0');
  if (seconds < 60) return '$seconds.$fraction';
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}.$fraction';
}

/// Versioned runs use an explicitly specified PRNG and shuffle, shared with
/// the server. Never change an algorithm without a new seed version.
class SeedRandom {
  SeedRandom(this.state);
  int state;
  int nextInt(int maximum) {
    state = (1664525 * state + 1013904223) % 4294967296;
    return state % maximum;
  }

  void shuffle<T>(List<T> values) {
    for (var i = values.length - 1; i > 0; i--) {
      final j = nextInt(i + 1);
      final temporary = values[i];
      values[i] = values[j];
      values[j] = temporary;
    }
  }
}

String? normalizeSeed(String value) {
  final trimmed = value.trim();
  final uri = Uri.tryParse(trimmed);
  final seed = (uri?.queryParameters['seed'] ?? trimmed).toLowerCase();
  return RegExp(r'^(s[12]|[13]m)-[0-9a-f]{8}$').hasMatch(seed) ||
          dailySeedDay(seed) != null
      ? seed
      : null;
}

String newSeed([RunMode mode = RunMode.sprint]) =>
    '${mode.prefix}-${Random.secure().nextInt(0x100000000).toRadixString(16).padLeft(8, '0')}';

List<List<SetCard>> seededBoards(String seed) {
  if (normalizeSeed(seed) != seed || !seed.startsWith('s1-')) {
    throw ArgumentError('Only legacy s1 seeds have independent boards');
  }
  final random = SeedRandom(int.parse(seed.substring(3), radix: 16));
  return List.generate(5, (_) {
    for (var attempt = 0; attempt < 100; attempt++) {
      final deck = List.generate(81, SetCard.new);
      random.shuffle(deck);
      final board = deck.take(12).toList();
      if (findSet(board) != null) return board;
    }
    // Bounded fallback with a guaranteed set.
    final rest = List.generate(78, (i) => SetCard(i + 3));
    random.shuffle(rest);
    final board = [
      const SetCard(0),
      const SetCard(1),
      const SetCard(2),
      ...rest.take(9),
    ];
    random.shuffle(board);
    return board;
  });
}

int differentAttributes(List<SetCard> cards) => List.generate(
  4,
  (i) => i,
).where((i) => cards.map((c) => c.attributes[i]).toSet().length == 3).length;

String explainTrio(List<SetCard> cards) {
  const names = ['Number', 'Shape', 'Color', 'Fill'];
  return List.generate(4, (i) {
    final count = cards.map((c) => c.attributes[i]).toSet().length;
    return '${names[i]}: ${count == 1
        ? 'all same'
        : count == 3
        ? 'all different'
        : 'two same, one different ✗'}';
  }).join(' · ');
}

class TrainingExercise {
  TrainingExercise({
    required this.differences,
    required this.completePair,
    Random? random,
  }) {
    final rng = random ?? Random();
    final candidates = <List<SetCard>>[];
    // Each pair determines exactly one third card.
    for (var a = 0; a < 81; a++) {
      for (var b = a + 1; b < 81; b++) {
        final aa = SetCard(a).attributes;
        final bb = SetCard(b).attributes;
        var c = 0;
        var place = 1;
        for (var i = 0; i < 4; i++) {
          c += ((6 - aa[i] - bb[i]) % 3) * place;
          place *= 3;
        }
        if (c <= b) continue;
        final trio = [SetCard(a), SetCard(b), SetCard(c)];
        if (differentAttributes(trio) == differences) candidates.add(trio);
      }
    }
    solution = [...candidates[rng.nextInt(candidates.length)]]..shuffle(rng);
    final excluded = solution.map((c) => c.id).toSet();
    final distractors = List.generate(
      81,
      SetCard.new,
    ).where((c) => !excluded.contains(c.id)).toList()..shuffle(rng);
    board = completePair
        ? [solution[2], ...distractors.take(5)]
        : [...solution, ...distractors.take(9)];
    board.shuffle(rng);
  }
  final int differences;
  final bool completePair;
  late final List<SetCard> solution;
  late final List<SetCard> board;
  bool accepts(List<SetCard> cards) =>
      isSet(cards) && differentAttributes(cards) == differences;
}

/// A balanced recognition exercise, sampled after choosing the answer.
class SetQuizExercise {
  SetQuizExercise({bool difficultOnly = false, Random? random}) {
    final rng = random ?? Random();
    answer = rng.nextBool();
    while (true) {
      final a = rng.nextInt(81);
      var b = rng.nextInt(80);
      if (b >= a) b++;
      final first = SetCard(a);
      final second = SetCard(b);
      var thirdId = 0;
      var place = 1;
      for (var i = 0; i < 4; i++) {
        thirdId +=
            ((6 - first.attributes[i] - second.attributes[i]) % 3) * place;
        place *= 3;
      }
      if (!answer) {
        // Exclude both chosen cards and the one valid completion.
        final excluded = [a, b, thirdId]..sort();
        thirdId = rng.nextInt(78);
        for (final id in excluded) {
          if (thirdId >= id) thirdId++;
        }
      }
      final trio = [first, second, SetCard(thirdId)];
      final same = List.generate(4, (i) => i)
          .where(
            (i) => trio.map((card) => card.attributes[i]).toSet().length == 1,
          )
          .length;
      if (difficultOnly && same > 1) continue;
      cards = trio..shuffle(rng);
      return;
    }
  }

  late final bool answer;
  late final List<SetCard> cards;
}
