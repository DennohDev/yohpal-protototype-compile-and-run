import 'dart:async';

import 'package:mediasfu_mediasoup_client/mediasfu_mediasoup_client.dart';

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
  final RemoteMediaAttacher _attacher = RemoteMediaAttacher();
  final StreamController<ViewerState> _stateController = StreamController<ViewerState>.broadcast();

  ViewerState _state = ViewerState.initial();
  RemoteMediaState _remoteMedia = RemoteMediaState.initial();

  SignalingClient? _signaling;
  Device? _device;
  Transport? _recvTransport;
  StreamSubscription<SignalMessage>? _eventsSub;

  final Set<String> _consumedProducerIds = {};
  final List<Consumer> _consumers = [];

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
      await remoteRenderer.initialize();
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
        } else if (event.action == 'socketClosed') {
          _emit(_state.copyWith(connected: false, loading: false, error: 'Server connection closed'));
        } else if (event.action == 'error') {
          _emit(_state.copyWith(error: event.data['message'] as String?));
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

      final routerRtpCapabilitiesMap = (joinResponse.data['rtpCapabilities'] as Map).cast<String, dynamic>();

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
        print('[VIEWER connect] data type: ${data.runtimeType}');
        // ignore: avoid_dynamic_calls
        print('[VIEWER connect] data keys: ${data is Map ? (data as Map).keys.toList() : data}');
        print('[VIEWER connect] data: $data');
        
        final callback = data['callback'];
        final errback = data['errback'];
        print('[VIEWER connect] callback=$callback errback=$errback');
        
        try {
          await _signaling!.request('connectTransport', {
            'transportId': _recvTransport!.id,
            'dtlsParameters': data['dtlsParameters'].toMap(),
          }).timeout(const Duration(seconds: 5));
          print('[VIEWER connect] connectTransport succeeded');
          if (callback != null) callback();
        } catch (e) {
          print('[VIEWER connect] ERROR: $e');
          if (errback != null) errback(e);
        }
      });

      // 6. List and Consume existing Producers
      final list = await _signaling!.request('listProducers', {}).timeout(const Duration(seconds: 5));
      final producers = ((list.data['producers'] as List?) ?? const [])
        .map((e) => ProducerInfo.fromMap((e as Map).cast<String, dynamic>()))
        .toList();

      _emit(_state.copyWith(connected: true, loading: false, producers: producers, error: null));

      for (final producer in producers) {
        _consumeInternal(producer).catchError((e) {
             _emit(_state.copyWith(error: 'Initial consumption failed: $e'));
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
      _recvTransport!.consume(
        id: data['consumerId'],
        producerId: data['producerId'],
        peerId: producer.peerId ?? 'remote-peer',
        kind: RTCRtpMediaTypeExtension.fromString(data['kind']),
        rtpParameters: RtpParameters.fromMap(data['rtpParameters']),
        appData: data['appData'] ?? {},
        accept: () { print('[VIEWER consume] accept() called for ${data['consumerId']}'); }, 
      );

      // 3. Give the consumer time to initialize
      print('[VIEWER consume] Waiting 2s for consumerCallback...');
      await Future.delayed(const Duration(seconds: 2));
      print('[VIEWER consume] _consumers count=${_consumers.length} ids=${_consumers.map((c) => c.producerId).toList()}');

      // 4. Find consumer from consumerCallback
      final consumer = _consumers.where((c) => c.producerId == producer.producerId).firstOrNull;
      if (consumer == null) {
        print('[VIEWER consume] ERROR: Consumer not found after 2s! consumerCallback may not have fired.');
        throw Exception('Consumer for producer ${producer.producerId} was not created');
      }
      print('[VIEWER consume] Consumer found: id=${consumer.id} track=${consumer.track} trackKind=${consumer.track?.kind}');

      // 5. Resume Consumer on Server
      print('[VIEWER consume] Resuming consumer on server...');
      await _signaling!.request('resumeConsumer', {'consumerId': consumer.id}).timeout(const Duration(seconds: 5));
      print('[VIEWER consume] Consumer resumed');

      // 6. Attach to UI
      final info = ConsumerInfo.fromMap(data);
      _remoteMedia = _remoteMedia.upsert(info);
      print('[VIEWER consume] Attaching track=${consumer.track} to renderer...');
      await _attacher.attachTrack(
        track: consumer.track, 
        consumer: info, 
        renderer: remoteRenderer
      );
      print('[VIEWER consume] Done. renderer.srcObject=${remoteRenderer.srcObject} renderVideo=${remoteRenderer.value.renderVideo}');
    } catch (e) {
      print('[VIEWER consume] CATCH: $e');
      _consumedProducerIds.remove(producer.producerId);
      rethrow;
    }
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
      
      _remoteMedia = RemoteMediaState.initial();
      await remoteRenderer.dispose();
      await _signaling?.close();
      _emit(ViewerState.initial());
    } catch (e) {
      // Cleanup failed but ensured state is reset
       _emit(ViewerState.initial());
    }
  }
}
