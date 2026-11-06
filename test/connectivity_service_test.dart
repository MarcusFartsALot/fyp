import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jm_notes/services/connectivity_service.dart';

class _Network implements Connectivity {
  final changes = StreamController<List<ConnectivityResult>>.broadcast(
    sync: true,
  );
  List<ConnectivityResult> value = [ConnectivityResult.none];
  Completer<List<ConnectivityResult>>? pending;
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      pending == null ? value : await pending!.future;
  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => changes.stream;
}

void main() {
  late _Network network;
  late ConnectivityService service;
  setUp(() {
    network = _Network();
    service = ConnectivityService(connectivity: network);
  });
  tearDown(() async {
    await service.dispose();
    await network.changes.close();
  });

  test(
    'initial state and active checks notify existing and late subscribers',
    () async {
      final events = <bool>[];
      final subscription = service.onStatusChange.listen(events.add);
      service.startListening();
      await service.checkNow();
      await Future<void>.delayed(Duration.zero);
      expect(events, [false]);
      network.value = [ConnectivityResult.wifi];
      await service.checkNow();
      await Future<void>.delayed(Duration.zero);
      expect(events, [false, true]);
      expect(await service.onStatusChange.first, isTrue);
      network.changes.add([ConnectivityResult.wifi]);
      await Future<void>.delayed(Duration.zero);
      expect(events, [
        false,
        true,
      ], reason: 'The same OS event must not duplicate sync');
      await subscription.cancel();
    },
  );

  test('newer OS state wins over an in-flight connectivity check', () async {
    network.pending = Completer<List<ConnectivityResult>>();
    service.startListening();
    final check = service.checkNow();
    network.changes.add([ConnectivityResult.mobile]);
    network.pending!.complete([ConnectivityResult.none]);
    expect(await check, isTrue);
    expect(service.isOnlineNow, isTrue);
  });

  test(
    'platform check and event errors are contained and recovery is possible',
    () async {
      network.pending = Completer<List<ConnectivityResult>>();
      service.startListening();
      final check = service.checkNow();
      network.pending!.completeError(StateError('network plugin unavailable'));
      expect(await check, isFalse);
      network.changes.add([ConnectivityResult.wifi]);
      expect(service.isOnlineNow, isTrue);
      network.changes.addError(StateError('connection lost'));
      expect(service.isOnlineNow, isFalse);
      network.pending = null;
      network.value = [ConnectivityResult.mobile];
      expect(await service.checkNow(), isTrue);
    },
  );
}
