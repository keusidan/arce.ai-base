import 'dart:async';

import 'package:arce_ai_base/core.dart';
import 'package:test/test.dart';

import 'core/chat_controller_test.dart' show ScriptedEngine;

void main() {
  test('ChatController pure-Dart listeners and states stream track updates and handle dispose', () async {
    final engine = ScriptedEngine([('こんにちは！', FinishReason.eog)]);
    final chat = ChatController(engine);

    var listenerCount = 0;
    void onUpdate() => listenerCount++;
    chat.addListener(onUpdate);
    expect(chat.hasListeners, isTrue);

    final streamedStates = <ChatState>[];
    final sub = chat.states.listen(streamedStates.add);

    await chat.send('hello');
    await Future<void>.delayed(Duration.zero);

    expect(listenerCount, greaterThan(0));
    expect(streamedStates, isNotEmpty);
    expect(streamedStates.last.task, TaskState.completed);
    expect(streamedStates.last.messages.last.text, 'こんにちは！');

    chat.removeListener(onUpdate);
    expect(chat.hasListeners, isFalse);

    final beforeDispose = listenerCount;
    var streamDone = false;
    await sub.cancel();
    chat.states.listen((_) {}, onDone: () => streamDone = true);
    chat.dispose();
    await Future<void>.delayed(Duration.zero);

    expect(streamDone, isTrue);
    chat.notifyListeners();
    expect(listenerCount, beforeDispose);
  });

  test('removeListener during notifyListeners does not throw or skip subsequent listeners', () {
    final chat = ChatController(ScriptedEngine(const []));
    var secondCalls = 0;
    late void Function() first;
    first = () => chat.removeListener(first);
    chat.addListener(first);
    chat.addListener(() => secondCalls++);

    chat.clear();
    expect(secondCalls, 1);
    chat.clear();
    expect(secondCalls, 2);
    chat.dispose();
  });

  test('re-entrant dispose during notifyListeners does not throw or invoke subsequent listeners', () async {
    final chat = ChatController(ScriptedEngine(const []));
    var secondCalls = 0;
    var streamDone = false;
    chat.states.listen((_) {}, onDone: () => streamDone = true);

    chat.addListener(() => chat.dispose());
    chat.addListener(() => secondCalls++);

    expect(() => chat.clear(), returnsNormally);
    await Future<void>.delayed(Duration.zero);

    expect(secondCalls, 0);
    expect(chat.hasListeners, isFalse);
    expect(streamDone, isTrue);
  });

  test(
    'accessing states for the first time after dispose yields a closed stream',
    () async {
      final chat = ChatController(ScriptedEngine(const []));
      chat.dispose();

      var done = false;
      final sub = chat.states.listen((_) {}, onDone: () => done = true);
      await Future<void>.delayed(Duration.zero);

      expect(done, isTrue);
      await sub.cancel();
    },
  );

  test('public mutators and async actions are no-ops after dispose', () async {
    final engine = ScriptedEngine([
      ('first', FinishReason.eog),
      ('second', FinishReason.eog),
    ]);
    final chat = ChatController(engine);
    await chat.send('hello');
    expect(engine.requests, hasLength(1));
    final snapshotBefore = chat.snapshot();

    chat.dispose();

    chat.setThinking(false);
    chat.restore(
      const ConversationSnapshot(messages: [], history: [], nextId: 99),
    );
    chat.clear();
    expect(chat.interject('queued'), isFalse);
    chat.unqueue(0);
    await chat.send('after dispose');
    await chat.answer(['yes'], null);
    await chat.regenerate();
    await chat.continueReply();
    expect(await chat.compactNow(), isEmpty);

    expect(engine.requests, hasLength(1));
    expect(chat.snapshot().messages.length, snapshotBefore.messages.length);
    expect(chat.snapshot().nextId, snapshotBefore.nextId);
  });

  test('dispose cancels active generation and suppresses post-dispose notifications', () async {
    final controller = StreamController<GenerationEvent>();
    final engine = _CancellableEngine(controller);
    final chat = ChatController(engine);
    var notificationsAfterDispose = 0;
    var disposed = false;
    chat.addListener(() {
      if (disposed) notificationsAfterDispose++;
    });

    final pending = chat.send('stream');
    await Future<void>.delayed(Duration.zero);
    disposed = true;
    chat.dispose();
    await pending;

    expect(engine.cancelled, isTrue);
    expect(notificationsAfterDispose, 0);
  });
}

class _CancellableEngine implements InferenceEngine {
  _CancellableEngine(this._events);

  final StreamController<GenerationEvent> _events;
  bool cancelled = false;

  @override
  bool get isLoaded => true;

  @override
  Future<void> load(LoadParams params) async {}

  @override
  Future<void> unload() async {}

  @override
  Stream<GenerationEvent> generate(GenerateRequest request) => _events.stream;

  @override
  void cancel() {
    cancelled = true;
    if (!_events.isClosed) {
      _events.add(const Finished(FinishReason.cancelled));
      _events.close();
    }
  }
}
