import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../config/app_config.dart';
import '../models/consumer_info.dart';
import '../models/producer_info.dart';
import '../models/remote_media_state.dart';
import '../models/viewer_state.dart';
import '../rtc/remote_media_attacher.dart';
import '../rtc/rtc_session_models.dart';
import '../rtc/webrtc_peer_factory.dart';
import '../signaling/signaling_client.dart';
import '../signaling/signal_message.dart';

class ViewerController {
  final AppConfig config;
  final String lanIp;
  final String turnUsername;
  final String turnPassword;

  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();

  final WebRtcPeerFactory _peerFactory = WebRtcPeerFactory();
  final RemoteMediaAttacher _attacher = RemoteMediaAttacher();
  final StreamController<ViewerState> _stateController = StreamController<ViewerState>.broadcast();

  ViewerState _state = ViewerState.initial();
  RemoteMediaState _remoteMedia = RemoteMediaState.initial();

  SignalingClient? _signaling;
  RTCPeerConnection? _peerConnection;
  StreamSubscription<SignalMessage>? _eventsSub;

  String? _recvTransportId;
  Map<String, dynamic>? _routerRtpCapabilities;
  final Set<String> _consumedProducerIds = {};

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
    await remoteRenderer.initialize();
    _emit(_state.copyWith(loading: false));
  }

  Future<void> watch() async {
    _emit(_state.copyWith(loading: true, error: null));

    _signaling = SignalingClient(Uri.parse(config.wsUrl));
    _signaling!.connect();

    _eventsSub = _signaling!.events.listen((event) async {
      if (event.action == 'newProducer') {
        final producer = ProducerInfo.fromMap(event.data);
        final next = [..._state.producers.where((p) => p.producerId != producer.producerId), producer];
        _emit(_state.copyWith(producers: next));
        await _consumeIfReady(producer);
      } else if (event.action == 'producerClosed') {
        final producerId = event.data['producerId'] as String?;
        final next = _state.producers.where((p) => p.producerId != producerId).toList();
        _remoteMedia = _remoteMedia.removeByProducerId(producerId ?? '');
        _emit(_state.copyWith(producers: next));
      } else if (event.action == 'socketClosed') {
        _emit(_state.copyWith(connected: false, loading: false, error: 'Socket closed'));
      } else if (event.action == 'error') {
        _emit(_state.copyWith(loading: false, error: event.data['message'] as String?));
      }
    });

    final join = await _signaling!.request('joinRoom', {
      'roomId': config.roomId,
      'role': 'viewer',
      'token': config.jwtToken,
    });

    _routerRtpCapabilities = (join.data['rtpCapabilities'] as Map?)?.cast<String, dynamic>() ?? {};

    _peerConnection = await _peerFactory.createRtcPeerConnection(
      lanIp: lanIp,
      turnUsername: turnUsername,
      turnPassword: turnPassword,
    );

    _peerConnection!.onTrack = (RTCTrackEvent event) async {
      if (event.track != null && event.streams.isNotEmpty) {
        remoteRenderer.srcObject = event.streams.first;
      } else if (event.track != null) {
        final fallback = ConsumerInfo(
          consumerId: 'unknown',
          producerId: 'unknown',
          kind: event.track!.kind!,
          rtpParameters: const {},
        );
        await _attacher.attachTrack(track: event.track, consumer: fallback, renderer: remoteRenderer);
      }
    };

    final transportCreated = await _signaling!.request('createTransport', {'direction': 'recv'});
    final transport = TransportInfo.fromSignal(transportCreated.data);
    _recvTransportId = transport.id;

    await _signaling!.request('connectTransport', {
      'transportId': transport.id,
      'dtlsParameters': transport.dtlsParameters,
    });

    final list = await _signaling!.request('listProducers', {});
    final producers = ((list.data['producers'] as List?) ?? const [])
      .map((e) => ProducerInfo.fromMap((e as Map).cast<String, dynamic>()))
      .toList();

    _emit(_state.copyWith(connected: true, loading: false, producers: producers, error: null));

    for (final producer in producers) {
      await _consumeIfReady(producer);
    }
  }

  Future<void> _consumeIfReady(ProducerInfo producer) async {
    if (_recvTransportId == null || _routerRtpCapabilities == null) return;
    if (_consumedProducerIds.contains(producer.producerId)) return;

    final consumed = await _signaling!.request('consume', {
      'transportId': _recvTransportId,
      'producerId': producer.producerId,
      'rtpCapabilities': _routerRtpCapabilities,
    });

    final info = ConsumerInfo.fromMap(consumed.data);
    await _signaling!.request('resumeConsumer', {'consumerId': info.consumerId});

    _remoteMedia = _remoteMedia.upsert(info);
    _consumedProducerIds.add(producer.producerId);
  }

  Future<void> stop() async {
    await _eventsSub?.cancel();
    try { await _signaling?.request('leaveRoom', {}); } catch (_) {}
    await _peerConnection?.close();
    await remoteRenderer.dispose();
    await _signaling?.close();
    await _stateController.close();
  }
}
