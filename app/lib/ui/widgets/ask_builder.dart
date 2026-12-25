import 'package:flutter/material.dart';

/// Shows what [ask] answers. It is asked when this first shows and when [about] is another, never only because the page
/// is drawn again: a question that fails is not kept by the one who answers it, so a FutureBuilder that asks as it is
/// built would ask with every frame for as long as there is no network. After a failure, or an empty list, which is most
/// likely a page that could not be read, being drawn again asks again, but not sooner than [pause] later.
class AskBuilder<T> extends StatefulWidget {
  const AskBuilder({
    super.key,
    required this.about,
    required this.ask,
    required this.builder,
  });

  @visibleForTesting
  static Duration pause = const Duration(seconds: 30);

  /// What the question is about, as an id; null asks nothing.
  final Object? about;
  final Future<T> Function(BuildContext context) ask;
  final AsyncWidgetBuilder<T> builder;

  @override
  State<AskBuilder<T>> createState() => _AskBuilderState<T>();
}

class _AskBuilderState<T> extends State<AskBuilder<T>> {
  Future<T>? _answer;
  Object? _about;
  final _since = Stopwatch();
  bool _failed = false;

  void _askIfNew() {
    if (widget.about == _about && !(_failed && _since.elapsed >= AskBuilder.pause)) return;
    _about = widget.about;
    _failed = false;
    _since
      ..reset()
      ..start();
    final answer = _answer = _about == null ? null : widget.ask(context);
    answer?.then<void>(
      (value) {
        if (value is Iterable && value.isEmpty && identical(answer, _answer)) _failed = true;
      },
      onError: (Object _) {
        if (identical(answer, _answer)) _failed = true;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    _askIfNew();
    return FutureBuilder<T>(future: _answer, builder: widget.builder);
  }
}
