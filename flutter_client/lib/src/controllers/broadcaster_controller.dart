import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../config/app_config.dart';
import '../rtc/rtc_session_models.dart';
import '../rtc/rtp_parameter_builder.dart';
import '../rtc/sender_inspector.dart';
import '../rtc/webrtc_peer_factory.dart';
import '../signaling/signaling_client.dart';
import '../signaling/signal_message.dart';

class BroadcasterController {
  final AppConfig config;
  final String lanIp;
  final String turnUsername;
  final String turnPassword;

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();

  final WebRtcPeerFactory _peerFactory = WebRtcPeerFactory();
  SignalingClient? _signaling;
  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  StreamSubscription<SignalMessage>? _eventsSub;

  BroadcasterController({
    required this.config,
    required this.lanIp,
    required this.turnUsername,
    required this.turnPassword,
  });

  Future<void> initialize() async {
    await localRenderer.initialize();
    _localStream = await navigator.mediaDevices.getUserMedia({'audio': true, 'video': {'facingMode': 'user'}});
    localRenderer.srcObject = _localStream;
  }

  Future<void> goLive() async {
    _signaling = SignalingClient(Uri.parse(config.wsUrl));
    _signaling!.connect();

    _eventsSub = _signaling!.events.listen((event) {});

    final join = await _signaling!.request('joinRoom', {
      'roomId': config.roomId,
      'role': 'broadcaster',
      'token': config.jwtToken,
    });

    if (join.data['rtpCapabilities'] == null) {
      throw StateError('Missing router RTP capabilities');
    }

    _peerConnection = await _peerFactory.createRtcPeerConnection(
      lanIp: lanIp,
      turnUsername: turnUsername,
      turnPassword: turnPassword,
    );

    for (final track in _localStream?.getTracks() ?? const <MediaStreamTrack>[]) {
      await _peerConnection!.addTrack(track, _localStream!);
    }

    final transportCreated = await _signaling!.request('createTransport', {'direction': 'send'});
    final transport = TransportInfo.fromSignal(transportCreated.data);

    await _signaling!.request('connectTransport', {
      'transportId': transport.id,
      'dtlsParameters': transport.dtlsParameters,
    });

    final senders = await SenderInspector.activeSenders(_peerConnection!);
    for (final sender in senders) {
      final track = sender.track;
      if (track == null) continue;
      final rtpParameters = RtpParameterBuilder.buildForSender(sender: sender, track: track);
      await _signaling!.request('produce', {
        'transportId': transport.id,
        'kind': track.kind,
        'rtpParameters': rtpParameters,
      });
    }
  }

  Future<void> stop() async {
    await _eventsSub?.cancel();
    try { await _signaling?.request('leaveRoom', {}); } catch (_) {}
    await _peerConnection?.close();
    for (final track in _localStream?.getTracks() ?? const <MediaStreamTrack>[]) {
      await track.stop();
    }
    await _localStream?.dispose();
    await localRenderer.dispose();
    await _signaling?.close();
  }
}
