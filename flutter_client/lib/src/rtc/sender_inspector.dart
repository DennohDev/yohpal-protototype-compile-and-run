import 'package:flutter_webrtc/flutter_webrtc.dart';

class SenderInspector {
  static Future<List<RTCRtpSender>> activeSenders(RTCPeerConnection pc) async {
    final senders = await pc.getSenders();
    return senders.where((s) => s.track != null).toList();
  }
}
