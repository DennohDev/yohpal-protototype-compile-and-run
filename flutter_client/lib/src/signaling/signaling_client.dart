import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'request_tracker.dart';
import 'signal_message.dart';

class SignalingClient {
  final Uri uri;
  final RequestTracker _tracker = RequestTracker();

  WebSocketChannel? _channel;
  StreamSubscription? _subscription;
  final StreamController<SignalMessage> _events = StreamController.broadcast();

  SignalingClient(this.uri);

  Stream<SignalMessage> get events => _events.stream;
  bool get isConnected => _channel != null;

  void connect() {
    _channel = WebSocketChannel.connect(uri);
    _subscription = _channel!.stream.listen(
      (dynamic raw) {
        try {
          final decoded = jsonDecode(raw as String) as Map<String, dynamic>;
          final message = SignalMessage.fromMap(decoded);
          final resolved = _tracker.resolve(message);
          if (!resolved) _events.add(message);
        } catch (e) {
          _events.add(SignalMessage(action: 'error', requestId: null, data: {'message': e.toString()}));
        }
      },
      onDone: () => _events.add(const SignalMessage(action: 'socketClosed', requestId: null, data: {})),
      onError: (Object error, StackTrace stackTrace) {
        _tracker.failAll(error);
        _events.add(SignalMessage(action: 'error', requestId: null, data: {'message': error.toString()}));
      },
    );
  }

  Future<SignalMessage> request(String action, Map<String, dynamic> data) {
    final requestId = _requestId();
    final future = _tracker.create(requestId);
    _channel?.sink.add(jsonEncode({
      'action': action,
      'requestId': requestId,
      'data': data,
    }));
    return future;
  }

  Future<void> close() async {
    await _subscription?.cancel();
    await _channel?.sink.close();
    await _events.close();
  }

  String _requestId() => '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';
}
