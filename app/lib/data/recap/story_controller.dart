import 'package:flutter/foundation.dart';

import '../app_log.dart';
import 'recap_story.dart';

/// Where the Story is: which card, what was answered, what was scratched away. The clock that moves it on is the page's.
class RecapStoryController extends ChangeNotifier {
  RecapStoryController(this.cards, {int index = 0}) : _index = cards.isEmpty ? 0 : index.clamp(0, cards.length - 1);

  /// How long a card with a question stays once it is answered: long enough to see whether it was right.
  static const answeredHold = Duration(seconds: 3);

  /// How long the artist stays once the card is scratched away.
  static const revealedHold = Duration(seconds: 6);

  final List<StoryCard> cards;
  int _index;
  final Map<StoryQuestion, int> _answers = {};
  final Set<StoryCard> _revealed = {};
  bool _disposed = false;

  int get index => _index;
  StoryCard get card => cards[_index];
  bool get isFirst => _index == 0;
  bool get isLast => _index == cards.length - 1;

  /// How long the card on show stays before the next, or null while it waits for the person.
  Duration? get hold => switch (card) {
    final StoryQuestion q => _answers.containsKey(q) ? answeredHold : null,
    final StoryTopArtist a => _revealed.contains(a) ? revealedHold : null,
    final c => c.hold,
  };

  /// Whether the card on show is waiting for an answer or a scratch.
  bool get waiting => hold == null && !isLast;

  /// Goes to the next card; false at the last one.
  bool next() {
    if (isLast) return false;
    _index++;
    _notify();
    return true;
  }

  /// Goes back a card; false at the first one.
  bool previous() {
    if (isFirst) return false;
    _index--;
    _notify();
    return true;
  }

  /// The choice made for [question], or null while it is not answered.
  int? answerOf(StoryQuestion? question) => question == null ? null : _answers[question];

  /// Whether [question] was answered, and answered right; null when it was not answered (or there was none).
  bool? rightOf(StoryQuestion? question) {
    final given = answerOf(question);
    return given == null ? null : given == question!.answer;
  }

  /// Takes the choice for [question]. The first one counts: a question is not asked twice.
  void answer(StoryQuestion question, int choice) {
    if (_answers.containsKey(question) || choice < 0 || choice >= question.options) return;
    _answers[question] = choice;
    _notify();
  }

  bool isRevealed(StoryCard card) => _revealed.contains(card);

  void reveal(StoryCard card) {
    if (!_revealed.add(card)) return;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// What the Story logs as it opens, with how many cards it has.
  void logStarted({required bool music}) => AppLog.k('recap', 'story started cards=${cards.length} music=${music ? 'on' : 'off'}');

  /// What the Story logs as it closes, with where it stopped.
  void logClosed() => AppLog.k('recap', 'story closed at ${_index + 1}/${cards.length}');

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
