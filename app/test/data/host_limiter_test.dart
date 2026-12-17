import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:podfree/data/downloads.dart';

void main() {
  test('at most N per host; other hosts are not held up', () async {
    var max = 2;
    final l = HostLimiter(() => max);
    final started = <String>[];
    final done = <String, Completer<void>>{};
    Future<void> job(String host, String name) async {
      await l.acquire(host);
      started.add(name);
      await (done[name] = Completer()).future;
      l.release(host);
    }

    for (final n in ['a1', 'a2', 'a3', 'a4']) {
      unawaited(job('a.example', n));
    }
    unawaited(job('b.example', 'b1'));
    await pumpEventQueue();
    expect(started, ['a1', 'a2', 'b1']);
    done['a1']!.complete();
    await pumpEventQueue();
    expect(started, ['a1', 'a2', 'b1', 'a3']);
    max = 1; // lowered in the settings: takes effect as slots free up
    done['a2']!.complete();
    await pumpEventQueue();
    expect(started.length, 4);
    done['a3']!.complete();
    await pumpEventQueue();
    expect(started.last, 'a4');
    expect(l.running('a.example'), 1);
  });
}
