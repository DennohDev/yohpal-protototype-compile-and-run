import 'package:flutter_webrtc/flutter_webrtc.dart';

class WebRtcPeerFactory {
  Future<RTCPeerConnection> createRtcPeerConnection({
    required String lanIp,
    required String turnUsername,
    required String turnPassword,
  }) {
    return createPeerConnection({
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
        {'urls': 'turn:$lanIp:3478', 'username': turnUsername, 'credential': turnPassword}
      ],
      'sdpSemantics': 'unified-plan',
    });
  }
}
