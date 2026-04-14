import 'dart:async';
import 'signal_message.dart';

class RequestTracker {
  final Map<String, Completer<SignalMessage>> _pending = {};

  Future<SignalMessage> create(String requestId) {
    final completer = Completer<SignalMessage>();
    _pending[requestId] = completer;
    return completer.future;
  }

  bool resolve(SignalMessage message) {
    final requestId = message.requestId;
    if (requestId == null) return false;
    final completer = _pending.remove(requestId);
    if (completer == null) return false;
    if (!completer.isCompleted) completer.complete(message);
    return true;
  }

  void failAll(Object error) {
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(error);
    }
    _pending.clear();
  }
}
