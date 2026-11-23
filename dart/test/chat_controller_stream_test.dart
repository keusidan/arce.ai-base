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
}
