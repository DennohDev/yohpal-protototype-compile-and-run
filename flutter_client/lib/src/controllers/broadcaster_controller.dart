import 'dart:async';

import 'package:mediasfu_mediasoup_client/mediasfu_mediasoup_client.dart';

import '../config/app_config.dart';
import '../signaling/signaling_client.dart';
import '../signaling/signal_message.dart';

enum BroadcasterStatus { initial, initializing, ready, goingLive, live, error, stopped }

class BroadcasterController {
  final AppConfig config;
  final String lanIp;
  final String turnUsername;
  final String turnPassword;

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  
  final StreamController<BroadcasterStatus> _statusController = StreamController<BroadcasterStatus>.broadcast();
  final StreamController<String?> _errorController = StreamController<String?>.broadcast();
  
  SignalingClient? _signaling;
  Device? _device;
  Transport? _sendTransport;
  MediaStream? _localStream;
  StreamSubscription<SignalMessage>? _eventsSub;

  final List<Producer> _producers = [];
  BroadcasterStatus _status = BroadcasterStatus.initial;

  BroadcasterController({
    required this.config,
    required this.lanIp,
    required this.turnUsername,
    required this.turnPassword,
  });

  Stream<BroadcasterStatus> get status => _statusController.stream;
  Stream<String?> get errors => _errorController.stream;

  void _setStatus(BroadcasterStatus s) {
    _status = s;
    _statusController.add(s);
  }

  void _setError(String? e) {
    if (e != null) _setStatus(BroadcasterStatus.error);
    _errorController.add(e);
  }

  Future<void> initialize() async {
    try {
      _setStatus(BroadcasterStatus.initializing);
      await localRenderer.initialize();
      
      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true, 
        'video': {'facingMode': 'user'}
      }).timeout(const Duration(seconds: 10), onTimeout: () {
        throw TimeoutException('Camera/Microphone access timed out. Please grant permissions.');
      });
      
      localRenderer.srcObject = _localStream;
      _setStatus(BroadcasterStatus.ready);
    } catch (e) {
      _setError('Initialization failed: ${e.toString()}');
    }
  }

  Future<void> goLive() async {
    try {
      _setStatus(BroadcasterStatus.goingLive);
      _setError(null);

      _signaling = SignalingClient(Uri.parse(config.wsUrl));
      _signaling!.connect();

      _eventsSub = _signaling!.events.listen((event) {
        if (event.action == 'error') {
          _setError('Signaling Error: ${event.data['message']}');
        }
      });

      // 1. Join Room
      final joinResponse = await _signaling!.request('joinRoom', {
        'roomId': config.roomId,
        'role': 'broadcaster',
        'token': config.jwtToken,
      }).timeout(const Duration(seconds: 5), onTimeout: () {
        throw TimeoutException('Join room request timed out.');
      });

      final routerRtpCapabilitiesMap = (joinResponse.data['rtpCapabilities'] as Map).cast<String, dynamic>();

      // 2. Initialize Mediasoup Device
      _device = Device();
      await _device!.load(routerRtpCapabilities: RtpCapabilities.fromMap(routerRtpCapabilitiesMap));

      // 3. Create Send Transport on Server
      final transportResponse = await _signaling!.request('createTransport', {
        'direction': 'send',
        'sctpCapabilities': _device!.sctpCapabilities.toMap(),
      });
      final transportData = (transportResponse.data as Map).cast<String, dynamic>();

      // 4. Create Local Send Transport
      _sendTransport = _device!.createSendTransportFromMap(
        transportData,
        producerCallback: (Producer producer) {
          _producers.add(producer);
        },
      );

      // 5. Set up Transport Callbacks
      // The mediasfu_mediasoup_client library passes callback & errback INSIDE the data map.
      _sendTransport!.on('connect', (data) async {
        final callback = data['callback'];
        final errback = data['errback'];
        try {
          await _signaling!.request('connectTransport', {
            'transportId': _sendTransport!.id,
            'dtlsParameters': data['dtlsParameters'].toMap(),
          }).timeout(const Duration(seconds: 5));
          callback();
        } catch (e) {
          _setError('Transport Connect Failed: $e');
          errback(e);
        }
      });

      _sendTransport!.on('produce', (data) async {
        final callback = data['callback'];
        final errback = data['errback'];
        try {
          final produceResponse = await _signaling!.request('produce', {
            'transportId': _sendTransport!.id,
            'kind': data['kind'],
            'rtpParameters': data['rtpParameters'].toMap(),
            'appData': data['appData'],
          }).timeout(const Duration(seconds: 5));
          // Dart library expects raw String producerId
          callback(produceResponse.data['producerId'] as String);
        } catch (e) {
          _setError('Producer Creation Failed: $e');
          errback(e);
        }
      });

      // Add delay to allow WebRTC peer connection to fully initialize.
      await Future.delayed(const Duration(milliseconds: 500));

      // 6. Fire produce() for all tracks. The 'produce' event above handles
      //    signaling with the server. We don't block on producerCallback here
      //    because Flutter Web's RTCVideoView assertions interfere with async
      //    completion. Instead we wait a generous period and then declare live.
      if (_localStream != null) {
        for (final track in _localStream!.getTracks()) {
          _sendTransport!.produce(
            track: track,
            stream: _localStream!,
            source: 'camera',
            appData: {'peerId': 'local-user', 'trackKind': track.kind},
          );
        }
      }

      // Wait for produces to complete on the server side.
      await Future.delayed(const Duration(seconds: 3));
      _setStatus(BroadcasterStatus.live);
    } catch (e) {
      _setError('Go Live Failed: ${e.toString()}');
      await stop();
    }
  }

  Future<void> stop() async {
    try {
      await _eventsSub?.cancel();
      
      for (final producer in _producers) {
        producer.close();
      }
      _producers.clear();

      _sendTransport?.close();
      
      if (_signaling != null && _signaling!.isConnected) {
        await _signaling!.request('leaveRoom', {}).timeout(const Duration(seconds: 2)).catchError((_) => null);
      }
      
      if (_localStream != null) {
        for (final track in _localStream!.getTracks()) {
          await track.stop();
        }
        await _localStream?.dispose();
        _localStream = null;
      }
      
      await localRenderer.dispose();
      await _signaling?.close();
      _setStatus(BroadcasterStatus.stopped);
    } catch (e) {
      // Log failure but ensure status represents stopping
      _setStatus(BroadcasterStatus.stopped);
    }
  }
}
