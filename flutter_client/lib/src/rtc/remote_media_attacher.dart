import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/consumer_info.dart';

class RemoteMediaAttacher {
  MediaStream? _stream;

  Future<MediaStream> ensureStream() async {
    _stream ??= await createLocalMediaStream('remote-aggregate');
    return _stream!;
  }

  Future<void> attachTrack({
    required MediaStreamTrack track,
    required ConsumerInfo consumer,
    required RTCVideoRenderer renderer,
  }) async {
    final stream = await ensureStream();
    await stream.addTrack(track);
    if (consumer.kind == 'video') {
      renderer.srcObject = stream;
    } else if (renderer.srcObject == null) {
      renderer.srcObject = stream;
    }
  }

  MediaStream? get stream => _stream;
}
