import 'dart:async';
import 'package:mediasfu_mediasoup_client/mediasfu_mediasoup_client.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import '../config/app_config.dart';
import '../signaling/signaling_client.dart';
import '../signaling/signal_message.dart';
import '../models/broadcaster_state.dart';

enum BroadcasterStatus { initial, initializing, ready, goingLive, live, error, stopped }

class BroadcasterController {
  final AppConfig config;
  final String lanIp;
  final String turnUsername;
  final String turnPassword;

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  
  final StreamController<BroadcasterState> _stateController = StreamController<BroadcasterState>.broadcast();
  
  SignalingClient? _signaling;
  Device? _device;
  Transport? _sendTransport;
  MediaStream? _localStream;
  StreamSubscription<SignalMessage>? _eventsSub;

  final List<Producer> _producers = [];

  // Real-time Chat Log (WebSocket relay)
  final List<String> _chatMessages = [];
  List<String> get chatMessages => List.unmodifiable(_chatMessages);
  BroadcasterState _state = BroadcasterState.initial();

  BroadcasterController({
    required this.config,
    required this.lanIp,
    required this.turnUsername,
    required this.turnPassword,
  });

  Stream<BroadcasterState> get stateStream => _stateController.stream;
  BroadcasterState get currentState => _state;

  void _emit(BroadcasterState s) {
    _state = s;
    _stateController.add(s);
  }

  Future<void> _requestPermissions() async {
    print('[DEBUG] BroadcasterController: Requesting permissions...');
    
    // On Web, these do nothing and return 'granted' usually via browser prompt
    final cameraStatus = await Permission.camera.request();
    final micStatus = await Permission.microphone.request();
    
    if (!cameraStatus.isGranted || !micStatus.isGranted) {
      throw Exception('Camera or Microphone permission denied.');
    }
    
    print('[DEBUG] BroadcasterController: Permissions GRANTED.');
  }

  Future<void> initialize() async {
    print('[DEBUG] BroadcasterController: Starting initialize()...');
    try {
      _emit(_state.copyWith(status: BroadcasterStatus.initializing));
      
      print('[DEBUG] BroadcasterController: Initializing localRenderer...');
      await localRenderer.initialize();
      print('[DEBUG] BroadcasterController: localRenderer initialized.');
      
      print('[DEBUG] BroadcasterController: Requesting getUserMedia...');
      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true, 
        'video': {'facingMode': 'user'}
      }).timeout(const Duration(seconds: 10), onTimeout: () {
        print('[DEBUG] BroadcasterController: getUserMedia TIMEOUT (10s)');
        throw TimeoutException('Camera/Microphone access timed out. Please check permissions.');
      });
      print('[DEBUG] BroadcasterController: getUserMedia success.');
      
      localRenderer.srcObject = _localStream;
      _emit(_state.copyWith(status: BroadcasterStatus.ready));
      print('[DEBUG] BroadcasterController: Initialization complete. Status: READY');
    } catch (e, stack) {
      print('[DEBUG] BroadcasterController: Initialization ERROR: $e');
      print('[DEBUG] BroadcasterController: StackTrace: $stack');
      _emit(_state.copyWith(status: BroadcasterStatus.error, error: e.toString()));
    }
  }

  Future<void> goLive() async {
    try {
      print('[DEBUG] BroadcasterController: Starting goLive()...');
      _emit(_state.copyWith(status: BroadcasterStatus.goingLive, error: null));

      // Request permissions before going live
      await _requestPermissions();

      print('[DEBUG] BroadcasterController: Connecting Signaling...');
      _signaling = SignalingClient(Uri.parse(config.wsUrl));
      _signaling!.connect();

      _eventsSub = _signaling!.events.listen((event) {
        print('[DEBUG] BroadcasterController: EVENT received: ${event.action}');
        if (event.action == 'error') {
          _emit(_state.copyWith(status: BroadcasterStatus.error, error: event.data['message']));
        } else if (event.action == 'viewerCount') {
          _emit(_state.copyWith(viewerCount: event.data['count'] as int? ?? 0));
        } else if (event.action == 'activeSpeaker') {
          _emit(_state.copyWith(activeSpeakerPeerId: event.data['peerId'] as String?));
        } else if (event.action == 'audioLevels') {
          final levelsList = event.data['levels'] as List?;
          if (levelsList != null) {
            for (final item in levelsList) {
              if (item is Map && item['peerId'] == _signaling?.peerId) {
                final vol = (item['volume'] as num?)?.toDouble() ?? -80.0;
                // Sensitvity boost for UI visualizer
                final normalized = (vol + 80) / 60.0; 
                _emit(_state.copyWith(volumeLevel: normalized.clamp(0.0, 1.0)));
                break;
              }
            }
          }
        } else if (event.action == 'chatMessage') {
          // Ignore our own echo since we optimistically add it as "You: "
          if (event.data['peerId'] == _signaling?.peerId) return;

          final text = event.data['text'] as String? ?? '';
          final sender = event.data['senderName'] as String? ?? 'Viewer';
          if (text.isNotEmpty) {
            _chatMessages.insert(0, '$sender: $text');
            _emit(_state);
          }
        }
      });

      print('[DEBUG] BroadcasterController: Requesting joinRoom...');
      final joinResponse = await _signaling!.request('joinRoom', {
        'roomId': config.roomId,
        'role': 'broadcaster',
        'token': config.jwtToken,
      }).timeout(const Duration(seconds: 5));
      print('[DEBUG] BroadcasterController: joinRoom SUCCESS.');

      final joinData = joinResponse.data as Map<String, dynamic>;
      _signaling!.peerId = joinData['peerId'] as String?;
      final routerRtpCapabilitiesMap = joinData['rtpCapabilities'] as Map<String, dynamic>;

      print('[DEBUG] BroadcasterController: Initializing Device...');
      _device = Device();
      await _device!.load(routerRtpCapabilities: RtpCapabilities.fromMap(routerRtpCapabilitiesMap));
      print('[DEBUG] BroadcasterController: Device LOADED.');

      print('[DEBUG] BroadcasterController: Creating SendTransport...');
      final transportResponse = await _signaling!.request('createTransport', {
        'direction': 'send',
        'sctpCapabilities': _device!.sctpCapabilities.toMap(),
      });
      final transportData = transportResponse.data as Map<String, dynamic>;

      _sendTransport = _device!.createSendTransportFromMap(
        transportData,
        producerCallback: (Producer producer) => _producers.add(producer),
      );
      print('[DEBUG] BroadcasterController: SendTransport CREATED.');

      _sendTransport!.on('connect', (data) async {
        print('[DEBUG] BroadcasterController: Transport CONNECTING...');
        final callback = data['callback'] as Function;
        final errback = data['errback'] as Function;
        try {
          await _signaling!.request('connectTransport', {
            'transportId': _sendTransport!.id,
            'dtlsParameters': (data['dtlsParameters'] as DtlsParameters).toMap(),
          }).timeout(const Duration(seconds: 5));
          print('[DEBUG] BroadcasterController: Transport CONNECTED.');
          callback();
        } catch (e) {
          print('[DEBUG] BroadcasterController: Transport CONNECT FAILED: $e');
          errback(e);
        }
      });

      _sendTransport!.on('produce', (data) async {
        print('[DEBUG] BroadcasterController: PRODUCING ${data['kind']}...');
        final callback = data['callback'] as Function;
        final errback = data['errback'] as Function;
        try {
          final produceResponse = await _signaling!.request('produce', {
            'transportId': _sendTransport!.id,
            'kind': data['kind'],
            'rtpParameters': (data['rtpParameters'] as RtpParameters).toMap(),
            'appData': data['appData'],
          }).timeout(const Duration(seconds: 5));
          print('[DEBUG] BroadcasterController: PRODUCED ${data['kind']} success.');
          final produceData = produceResponse.data as Map<String, dynamic>;
          callback(produceData['producerId'] as String);
        } catch (e) {
          print('[DEBUG] BroadcasterController: PRODUCE FAILED: $e');
          errback(e);
        }
      });

      print('[DEBUG] BroadcasterController: Awaiting stabilization (500ms)...');
      await Future.delayed(const Duration(milliseconds: 500));

      // 6. Sequential Produce: Spaced out to prevent negotiation race conditions in Chrome
      if (_localStream != null) {
        final tracks = _localStream!.getTracks();
        print('[DEBUG] BroadcasterController: Found ${tracks.length} tracks in localStream.');
        
        for (final track in tracks) {
          print('[DEBUG] BroadcasterController: Producing track: id=${track.id} kind=${track.kind}');
          try {
            _sendTransport!.produce(
              track: track,
              stream: _localStream!,
              source: 'camera',
              appData: {'peerId': 'local-user', 'trackKind': track.kind},
            );
            print('[DEBUG] BroadcasterController: produce() triggered for ${track.kind}');
          } catch (e) {
            print('[DEBUG] BroadcasterController: produce() Error for ${track.kind}: $e');
          }
          
          // Wait 1s between tracks to ensure Chrome's engine is ready for the next one
          await Future.delayed(const Duration(seconds: 1));
        }
      }

      print('[DEBUG] BroadcasterController: Production loop finished. Total _producers=${_producers.length}');
      print('[DEBUG] BroadcasterController: All tracks produced. Going LIVE.');
      _emit(_state.copyWith(status: BroadcasterStatus.live));
    } catch (e) {
      print('[DEBUG] BroadcasterController: goLive CATCH: $e');
      _emit(_state.copyWith(status: BroadcasterStatus.error, error: e.toString()));
      await stop();
    }
  }

  Future<void> toggleMic(bool enabled) async {
    print('[DEBUG] BroadcasterController: Toggling MIC to $enabled');
    if (_localStream != null) {
      for (final track in _localStream!.getAudioTracks()) {
        track.enabled = enabled;
      }
    }

    if (_signaling != null && _signaling!.isConnected) {
      final audioProducer = _producers.where((p) => p.kind == 'audio').firstOrNull;
      if (audioProducer != null) {
        final action = enabled ? 'resumeProducer' : 'pauseProducer';
        await _signaling!.request(action, {'producerId': audioProducer.id}).catchError((e) {
          print('[ERROR] Server-side audio mute failed: $e');
        });
      }
    }
  }

  Future<void> toggleCamera(bool enabled) async {
    print('[DEBUG] BroadcasterController: Toggling CAMERA to $enabled');
    if (_localStream != null) {
      for (final track in _localStream!.getVideoTracks()) {
        track.enabled = enabled;
      }
    }

    if (_signaling != null && _signaling!.isConnected) {
      final videoProducer = _producers.where((p) => p.kind == 'video').firstOrNull;
      if (videoProducer != null) {
        final action = enabled ? 'resumeProducer' : 'pauseProducer';
        await _signaling!.request(action, {'producerId': videoProducer.id}).catchError((e) {
          print('[ERROR] Server-side video mute failed: $e');
        });
      }
    }
  }

  Future<void> switchCamera() async {
    if (_state.isScreenSharing) {
      print('[DEBUG] BroadcasterController: Cannot switch camera while screen sharing.');
      return;
    }
    
    final newFront = !_state.isFrontCamera;
    print('[DEBUG] BroadcasterController: Switching camera. New isFront=$newFront');
    
    try {
      final newStream = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {'facingMode': newFront ? 'user' : 'environment'}
      });
      
      final newTrack = newStream.getVideoTracks().first;
      final videoProducer = _producers.where((p) => p.kind == 'video').firstOrNull;
      
      if (videoProducer != null) {
        // CLOSE and RE-CREATE pattern for reliable visibility
        print('[DEBUG] BroadcasterController: Closing old camera producer: ${videoProducer.id}');
        await _signaling!.request('closeProducer', {'producerId': videoProducer.id});
        videoProducer.close();
        _producers.remove(videoProducer);

        // PRODUCE the new track
        print('[DEBUG] BroadcasterController: Producing new camera track (Front: $newFront)...');
        _sendTransport!.produce(
          track: newTrack,
          stream: newStream,
          source: 'camera',
          appData: {'peerId': 'local-user', 'trackKind': 'video', 'source': 'camera'},
        );
      }
      
      // Update local stream and renderer
      final oldTracks = _localStream?.getVideoTracks() ?? [];
      for (final t in oldTracks) {
        t.stop();
        _localStream?.removeTrack(t);
      }
      _localStream?.addTrack(newTrack);
      localRenderer.srcObject = _localStream;
      
      _emit(_state.copyWith(isFrontCamera: newFront));
    } catch (e) {
      print('[ERROR] BroadcasterController: switchCamera Error: $e');
    }
  }

  Future<void> toggleScreenSharing() async {
    final nowSharing = !_state.isScreenSharing;
    print('[DEBUG] BroadcasterController: Toggling screen share to $nowSharing');
    
    try {
      MediaStream? newStream;
      if (nowSharing) {
        newStream = await navigator.mediaDevices.getDisplayMedia({
          'video': true,
          'audio': false
        });
      } else {
        newStream = await navigator.mediaDevices.getUserMedia({
          'audio': false,
          'video': {'facingMode': _state.isFrontCamera ? 'user' : 'environment'}
        });
      }
      
      final newTrack = newStream.getVideoTracks().first;
      final videoProducer = _producers.where((p) => p.kind == 'video').firstOrNull;
      
      if (videoProducer != null) {
        // CLOSE and RE-CREATE pattern for reliable visibility
        print('[DEBUG] BroadcasterController: Closing old video producer: ${videoProducer.id}');
        await _signaling!.request('closeProducer', {'producerId': videoProducer.id});
        videoProducer.close();
        _producers.remove(videoProducer);

        // PRODUCE the new track as a fresh stream
        print('[DEBUG] BroadcasterController: Producing new ${nowSharing ? "SCREEN" : "CAMERA"} track...');
        _sendTransport!.produce(
          track: newTrack,
          stream: newStream,
          source: nowSharing ? 'screen' : 'camera',
          appData: {'peerId': 'local-user', 'trackKind': 'video', 'source': nowSharing ? 'screen' : 'camera'},
        );
      }
      
      // Update local stream and renderer
      final oldTracks = _localStream?.getVideoTracks() ?? [];
      for (final t in oldTracks) {
        t.stop();
        _localStream?.removeTrack(t);
      }
      _localStream?.addTrack(newTrack);
      localRenderer.srcObject = _localStream;
      
      _emit(_state.copyWith(isScreenSharing: nowSharing));
      
      // Listen for "Stop Sharing" button in browser UI
      newTrack.onEnded = () {
        if (_state.isScreenSharing) toggleScreenSharing();
      };
      
    } catch (e) {
      print('[ERROR] BroadcasterController: toggleScreenSharing Error: $e');
    }
  }


  void sendChatMessage(String message) {
    if (_signaling == null || !_signaling!.isConnected) {
      print('[DEBUG] BroadcasterController: Not connected, cannot send chat.');
      return;
    }
    // Optimistically add locally — the server echos it back to all peers
    _chatMessages.insert(0, 'You: $message');
    _emit(_state);
    _signaling!.request('chatMessage', {
      'text': message,
      'senderName': 'Broadcaster',
    }).catchError((e) => print('[DEBUG] Chat send error: $e'));
  }

  Future<void> stop() async {
    try {
      await _eventsSub?.cancel();
      for (final producer in _producers) producer.close();
      _producers.clear();
      _sendTransport?.close();
      if (_signaling != null && _signaling!.isConnected) {
        await _signaling!.request('leaveRoom', {}).catchError((_) => null);
      }
      if (_localStream != null) {
        for (final track in _localStream!.getTracks()) await track.stop();
        await _localStream!.dispose();
        _localStream = null;
      }
      await localRenderer.dispose();
      await _signaling?.close();
      _emit(_state.copyWith(status: BroadcasterStatus.stopped));
    } catch (e) {
      _emit(_state.copyWith(status: BroadcasterStatus.stopped));
    }
  }
}
