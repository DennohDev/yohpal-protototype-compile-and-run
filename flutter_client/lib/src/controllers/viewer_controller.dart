import 'dart:async';

import 'package:mediasfu_mediasoup_client/mediasfu_mediasoup_client.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../config/app_config.dart';
import '../models/consumer_info.dart';
import '../models/producer_info.dart';
import '../models/remote_media_state.dart';
import '../models/viewer_state.dart';
import '../rtc/remote_media_attacher.dart';
import '../signaling/signaling_client.dart';
import '../signaling/signal_message.dart';

class ViewerController {
  final AppConfig config;
  final String lanIp;
  final String turnUsername;
  final String turnPassword;

  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteAudioRenderer = RTCVideoRenderer();

  MediaStream? _globalAudioStream;
  MediaStream? _globalVideoStream;

  final StreamController<ViewerState> _stateController = StreamController<ViewerState>.broadcast();

  ViewerState _state = ViewerState.initial();
  RemoteMediaState _remoteMedia = RemoteMediaState.initial();

  SignalingClient? _signaling;
  Device? _device;
  Transport? _recvTransport;
  StreamSubscription<SignalMessage>? _eventsSub;

  final Set<String> _consumedProducerIds = {};
  final List<Consumer> _consumers = [];
  final List<ProducerInfo> _pendingProducers = [];
  final List<String> _chatMessages = [];

  ViewerController({
    required this.config,
    required this.lanIp,
    required this.turnUsername,
    required this.turnPassword,
  });

  Stream<ViewerState> get states => _stateController.stream;
  ViewerState get state => _state;
  RemoteMediaState get remoteMedia => _remoteMedia;

  void _emit(ViewerState next) {
    _state = next;
    _stateController.add(_state);
  }

  Future<void> initialize() async {
    try {
      print('[DEBUG] ViewerController: Initializing remoteRenderer...');
      await remoteRenderer.initialize();
      await remoteAudioRenderer.initialize();
      
      _globalAudioStream = await createLocalMediaStream('yohpal_global_audio');
      _globalVideoStream = await createLocalMediaStream('yohpal_global_video');

      // CRITICAL: Mute video by default to allow Auto-Play on Chrome
      remoteRenderer.muted = true; 
      // Audio is unmuted since user gesture enabled playback
      remoteAudioRenderer.muted = false; 
      await remoteAudioRenderer.setVolume(1.0);
      _emit(_state.copyWith(loading: false));
    } catch (e) {
      _emit(_state.copyWith(loading: false, error: 'Failed to initialize renderer: $e'));
    }
  }

  Future<void> watch() async {
    try {
      _emit(_state.copyWith(loading: true, error: null));

      _signaling = SignalingClient(Uri.parse(config.wsUrl));
      _signaling!.connect();

      _eventsSub = _signaling!.events.listen((event) async {
        if (event.action == 'newProducer') {
          final producer = ProducerInfo.fromMap(event.data);
          final nextList = [..._state.producers.where((p) => p.producerId != producer.producerId), producer];
          _emit(_state.copyWith(producers: nextList));
          _consumeInternal(producer).catchError((e) {
            _emit(_state.copyWith(error: 'Failed to consume new producer: $e'));
          });
        } else if (event.action == 'producerClosed') {
          final producerId = event.data['producerId'] as String?;
          final nextList = _state.producers.where((p) => p.producerId != producerId).toList();
          _emit(_state.copyWith(producers: nextList));
          
          final consumer = _consumers.where((c) => c.producerId == producerId).firstOrNull;
          if (consumer != null) {
            consumer.close();
            _consumers.remove(consumer);
            _remoteMedia = _remoteMedia.removeByProducerId(producerId ?? '');
          }
        } else if (event.action == 'activeSpeaker') {
          final peerId = event.data['peerId'] as String?;
          _emit(_state.copyWith(activeSpeakerPeerId: peerId));
        } else if (event.action == 'viewerCount') {
          final count = event.data['count'] as int? ?? 0;
          _emit(_state.copyWith(viewerCount: count));
        } else if (event.action == 'audioLevels') {
          final levelsList = event.data['levels'] as List?;
          if (levelsList != null) {
            final Map<String, double> volumes = {};
            for (final item in levelsList) {
              if (item is Map) {
                final pid = item['peerId'] as String?;
                if (pid == null) continue;
                final vol = (item['volume'] as num?)?.toDouble() ?? -80.0;
                // Sensitvity boost for UI visualizer
                final normalized = (vol + 80) / 60.0; 
                volumes[pid] = normalized.clamp(0.0, 1.0);
              }
            }
            _emit(_state.copyWith(peerVolumes: volumes));
          }
        } else if (event.action == 'consumerPaused') {
          final consumerId = event.data['consumerId'] as String?;
          print('[RTC] ViewerController: Consumer PAUSED by server id=$consumerId');
        } else if (event.action == 'consumerClosed') {
          final consumerId = event.data['consumerId'] as String?;
          print('[RTC] ViewerController: Consumer CLOSED by server id=$consumerId');
        } else if (event.action == 'socketClosed') {
          _emit(_state.copyWith(connected: false, loading: false, error: 'Server connection closed'));
        } else if (event.action == 'error') {
          _emit(_state.copyWith(error: event.data['message'] as String?));
        } else if (event.action == 'chatMessage') {
          // Ignore our own echo since we optimistically add it as "You: "
          if (event.data['peerId'] == _signaling?.peerId) return;

          final text = event.data['text'] as String? ?? '';
          final sender = event.data['senderName'] as String? ?? 'Guest';
          if (text.isNotEmpty) {
            _chatMessages.insert(0, '$sender: $text');
            _emit(_state.copyWith(chatMessages: List.from(_chatMessages)));
          }
        } else if (event.action == 'newProducer') {
          final producerId = event.data['producerId'] as String?;
          final kind = event.data['kind'] as String? ?? '';
          final peerId = event.data['peerId'] as String? ?? '';
          if (producerId != null) {
            final info = ProducerInfo(producerId: producerId, kind: kind, peerId: peerId);
            if (_recvTransport == null) {
              print('[VIEWER] Transport not ready, queuing producer: $producerId');
              _pendingProducers.add(info);
            } else {
              _consumeInternal(info).catchError((e) {
                print('[VIEWER] newProducer consumption failed: $e');
              });
            }
          }
        } else if (event.action == 'producerPaused') {
          final producerId = event.data['producerId'] as String?;
          if (producerId != null) {
            _updateProducerPaused(producerId, true);
          }
        } else if (event.action == 'producerResumed') {
          final producerId = event.data['producerId'] as String?;
          if (producerId != null) {
            _updateProducerPaused(producerId, false);
          }
        } else if (event.action == 'producerClosed') {
          final producerId = event.data['producerId'] as String?;
          if (producerId != null) {
            _handleProducerClosed(producerId);
          }
        }
      });

      // 1. Join Room
      final joinResponse = await _signaling!.request('joinRoom', {
        'roomId': config.roomId,
        'role': 'viewer',
        'token': config.jwtToken,
      }).timeout(const Duration(seconds: 5), onTimeout: () {
        throw TimeoutException('Join room request timed out');
      });

      final joinData = joinResponse.data as Map<String, dynamic>;
      _signaling?.peerId = joinData['peerId'] as String?;
      final routerRtpCapabilitiesMap = (joinData['rtpCapabilities'] as Map).cast<String, dynamic>();

      // 2. Initialize Device
      _device = Device();
      await _device!.load(routerRtpCapabilities: RtpCapabilities.fromMap(routerRtpCapabilitiesMap));

      // 3. Create Recv Transport on Server
      final transportResponse = await _signaling!.request('createTransport', {
        'direction': 'recv',
        'sctpCapabilities': _device!.sctpCapabilities.toMap(),
      });
      final transportData = (transportResponse.data as Map).cast<String, dynamic>();

      // 4. Create Local Recv Transport
      _recvTransport = _device!.createRecvTransportFromMap(
        transportData,
        consumerCallback: (Consumer consumer, [dynamic accept]) {
          print('[VIEWER consumerCallback] Fired! consumer.id=${consumer.id} producerId=${consumer.producerId} track=${consumer.track}');
          if (accept != null) accept();
          _consumers.add(consumer);
          _consumedProducerIds.add(consumer.producerId ?? '');
          print('[VIEWER consumerCallback] Added to _consumers. Total: ${_consumers.length}');
        },
      );

      // 5. Set up Transport Callbacks
      // The mediasfu_mediasoup_client library passes callback & errback INSIDE the data map.
      _recvTransport!.on('connect', (data) async {
        print('[DEBUG] ViewerController: Transport CONNECTING...');
        final callback = data['callback'] as Function;
        final errback = data['errback'] as Function;
        try {
          await _signaling!.request('connectTransport', {
            'transportId': _recvTransport!.id,
            'dtlsParameters': (data['dtlsParameters'] as DtlsParameters).toMap(),
          }).timeout(const Duration(seconds: 5));
          print('[DEBUG] ViewerController: Transport CONNECTED.');
          callback();
        } catch (e) {
          print('[DEBUG] ViewerController: Transport CONNECT FAILED: $e');
          errback(e);
        }
      });

      _recvTransport!.on('connectionstatechange', (state) {
        print('[RTC] ViewerController: Transport CONNECTION STATE: $state');
      });

      _recvTransport!.on('iceconnectionstatechange', (state) {
        print('[RTC] ViewerController: Transport ICE STATE: $state');
      });

      // 6. List and Consume existing Producers
      final list = await _signaling!.request('listProducers', {}).timeout(const Duration(seconds: 5));
      final producers = ((list.data['producers'] as List?) ?? const [])
        .map((e) => ProducerInfo.fromMap((e as Map).cast<String, dynamic>()))
        .toList();

      _emit(_state.copyWith(connected: true, loading: false, producers: producers, error: null));

      // 7. Process Initial and Pending Producers
      final allToConsume = [...producers, ..._pendingProducers];
      _pendingProducers.clear();
      
      for (final producer in allToConsume) {
        _consumeInternal(producer).catchError((e) {
             print('[VIEWER] Initial consumption failed: $e');
        });
      }
    } catch (e) {
      _emit(_state.copyWith(loading: false, connected: false, error: 'Watch failed: ${e.toString()}'));
      await stop();
    }
  }

  Future<void> _consumeInternal(ProducerInfo producer) async {
    print('[VIEWER consume] Start for producerId=${producer.producerId} kind=${producer.kind}');
    if (_recvTransport == null || _device == null) return;
    if (_consumedProducerIds.contains(producer.producerId)) {
      print('[VIEWER consume] Already consumed ${producer.producerId}, skipping');
      return;
    }
    _consumedProducerIds.add(producer.producerId);

    try {
      // 1. Request server to create a Consumer
      print('[VIEWER consume] Requesting server consume...');
      final consumedResponse = await _signaling!.request('consume', {
        'transportId': _recvTransport!.id,
        'producerId': producer.producerId,
        'rtpCapabilities': _device!.rtpCapabilities.toMap(),
      }).timeout(const Duration(seconds: 5));
      print('[VIEWER consume] Server respond: ${consumedResponse.data}');

      final data = (consumedResponse.data as Map).cast<String, dynamic>();
      
      // 2. Start Local Consumption via recvTransport.consume()
      print('[VIEWER consume] Calling recvTransport.consume() consumerId=${data['consumerId']}');
      final consumer = _recvTransport!.consume(
        id: data['consumerId'],
        producerId: data['producerId'],
        peerId: producer.peerId ?? 'remote-peer',
        kind: RTCRtpMediaTypeExtension.fromString(data['kind']),
        rtpParameters: RtpParameters.fromMap(data['rtpParameters']),
        appData: data['appData'] ?? {},
      );

      // 3. Force Immediate Resume
      print('[VIEWER consume] Resuming consumer on server...');
      await _signaling!.request('resumeConsumer', {'consumerId': data['consumerId']}).timeout(const Duration(seconds: 5));

      // 4. Wait for the internal callback to catch the track
      for (int i = 0; i < 10; i++) {
        Consumer? c;
        for (final item in _consumers) {
          if (item.producerId == producer.producerId) {
            c = item;
            break;
          }
        }
        if (c != null && c.track != null) {
          print('[VIEWER consume] Consumer found after ${i * 100}ms');
          break;
        }
        await Future.delayed(const Duration(milliseconds: 100));
      }

      Consumer? trackedConsumer;
      for (final item in _consumers) {
        if (item.producerId == producer.producerId) {
          trackedConsumer = item;
          break;
        }
      }
      if (trackedConsumer == null) {
        throw Exception('Consumer for producer ${producer.producerId} timed out');
      }

      // 6. Attach to UI
      final info = ConsumerInfo.fromMap(data);
      _remoteMedia = _remoteMedia.upsert(info);
      
      final peerId = producer.peerId ?? 'remote-peer';
      if (trackedConsumer.track != null) {
        final track = trackedConsumer.track!;
        print('[VIEWER consume] Attaching track=${track.id} kind=${track.kind} for peer=$peerId');
        
        track.onEnded = () {
          print('[RTC] ViewerController: Track ENDED kind=${track.kind} id=${track.id}');
        };
        track.onMute = () {
          print('[RTC] ViewerController: Track MUTED kind=${track.kind} id=${track.id}');
        };
        track.onUnMute = () {
          print('[RTC] ViewerController: Track UNMUTED kind=${track.kind} id=${track.id}');
        };

        if (track.kind == 'audio') {
          track.enabled = true; // Ensure the track is enabled
          await _globalAudioStream!.addTrack(track);
          // Force HTML audio element to re-bind and play the updated stream
          remoteAudioRenderer.srcObject = null;
          remoteAudioRenderer.srcObject = _globalAudioStream;
          remoteAudioRenderer.muted = false;
        } else if (track.kind == 'video') {
          // HTML5 Video Elements CANNOT natively mix multiple video tracks.
          // They will corrupt and render black. We must prune older/ghost video tracks first!
          for (var existing in _globalVideoStream!.getVideoTracks()) {
            await _globalVideoStream!.removeTrack(existing);
          }
          await _globalVideoStream!.addTrack(track);
          // Force HTML video element to re-bind and render the updated stream
          remoteRenderer.srcObject = null;
          remoteRenderer.srcObject = _globalVideoStream;
        }
      }
      print('[VIEWER consume] Done. renderer.srcObject=${remoteRenderer.srcObject} renderVideo=${remoteRenderer.value.renderVideo}');
    } catch (e) {
      print('[VIEWER consume] CATCH: $e');
      _consumedProducerIds.remove(producer.producerId);
      rethrow;
    }
  }


  void sendChatMessage(String message) {
    if (_signaling == null || !_signaling!.isConnected) {
      print('[VIEWER chat] Not connected, cannot send chat.');
      return;
    }
    // Optimistically add locally
    _chatMessages.insert(0, 'You: $message');
    _emit(_state.copyWith(chatMessages: List.from(_chatMessages)));
    _signaling!.request('chatMessage', {
      'text': message,
      'senderName': 'Viewer',
    }).catchError((e) => print('[VIEWER chat] Send error: $e'));
  }


  Future<void> stop() async {
    try {
      await _eventsSub?.cancel();
      
      for (final consumer in _consumers) {
        consumer.close();
      }
      _consumers.clear();
      _consumedProducerIds.clear();
      
      _recvTransport?.close();
      
      if (_signaling != null && _signaling!.isConnected) {
        await _signaling!.request('leaveRoom', {}).catchError((_) => null);
      }
      
      for (final track in _globalAudioStream?.getTracks() ?? []) await track.stop();
      await _globalAudioStream?.dispose();
      _globalAudioStream = null;

      for (final track in _globalVideoStream?.getTracks() ?? []) await track.stop();
      await _globalVideoStream?.dispose();
      _globalVideoStream = null;
      
      _remoteMedia = RemoteMediaState.initial();
      await remoteRenderer.dispose();
      await remoteAudioRenderer.dispose();
      await _signaling?.close();
      _emit(ViewerState.initial());
    } catch (e) {
      _emit(ViewerState.initial());
    }
  }

  void _updateProducerPaused(String producerId, bool paused) {
    print('[VIEWER] Updating producer $producerId paused=$paused');
    final updatedProducers = _state.producers.map((p) {
      if (p.producerId == producerId) {
        return p.copyWith(paused: paused);
      }
      return p;
    }).toList();
    _emit(_state.copyWith(producers: updatedProducers));
  }

  void _handleProducerClosed(String producerId) {
    print('[VIEWER] Producer closed: $producerId');
    
    // Find and close the consumer
    final consumerIndex = _consumers.indexWhere((c) => c.producerId == producerId);
    if (consumerIndex != -1) {
      final consumer = _consumers.removeAt(consumerIndex);
      consumer.close();
      _consumedProducerIds.remove(producerId);
      print('[VIEWER] Consumer closed for producer: $producerId');
    }

    // Update UI state
    final updatedProducers = _state.producers.where((p) => p.producerId != producerId).toList();
    _emit(_state.copyWith(producers: updatedProducers));
  }
}
