import 'package:flutter_webrtc/flutter_webrtc.dart';

class RtpParameterBuilder {
  static Map<String, dynamic> buildForSender({
    required RTCRtpSender sender,
    required MediaStreamTrack track,
  }) {
    final kind = track.kind;
    return {
      'mid': kind,
      'codecs': <Map<String, dynamic>>[
        if (kind == 'audio')
          {
            'mimeType': 'audio/opus',
            'clockRate': 48000,
            'channels': 2,
            'parameters': <String, dynamic>{},
            'rtcpFeedback': <Map<String, dynamic>>[],
            'payloadType': 111,
          },
        if (kind == 'video')
          {
            'mimeType': 'video/VP8',
            'clockRate': 90000,
            'parameters': <String, dynamic>{},
            'rtcpFeedback': <Map<String, dynamic>>[
              {'type': 'nack'},
              {'type': 'nack', 'parameter': 'pli'},
              {'type': 'goog-remb'},
            ],
            'payloadType': 96,
          },
      ],
      'headerExtensions': <Map<String, dynamic>>[],
      'encodings': <Map<String, dynamic>>[{'active': true}],
      'rtcp': <String, dynamic>{
        'cname': 'local-${track.id}',
        'reducedSize': true,
        'mux': true,
      },
    };
  }
}
