import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../models/consumer_info.dart';

class RemoteMediaAttacher {
  MediaStream? _audioStream;
  MediaStream? _videoStream;

  Future<void> attachTrack({
    required MediaStreamTrack track,
    required ConsumerInfo consumer,
    required RTCVideoRenderer videoRenderer,
    required RTCVideoRenderer audioRenderer,
  }) async {
    print('[RTC] RemoteMediaAttacher: Attaching track kind=${track.kind} consumerId=${consumer.consumerId}');
    
    if (track.kind == 'audio') {
      if (_audioStream == null) {
        print('[RTC] RemoteMediaAttacher: Creating dedicated audio stream');
        _audioStream = await createLocalMediaStream('remote_audio_${DateTime.now().millisecondsSinceEpoch}');
      }
      
      final stream = _audioStream!;
      final existingTracks = stream.getAudioTracks();
      for (final existing in existingTracks) {
        await stream.removeTrack(existing);
      }
      
      track.enabled = true;
      await stream.addTrack(track);
      
      // Update Audio Renderer
      audioRenderer.srcObject = stream;
      print('[RTC] RemoteMediaAttacher: Audio Stream bound. channels=${stream.getAudioTracks().length}');
      
    } else if (track.kind == 'video') {
      if (_videoStream == null) {
        print('[RTC] RemoteMediaAttacher: Creating dedicated video stream');
        _videoStream = await createLocalMediaStream('remote_video_${DateTime.now().millisecondsSinceEpoch}');
      }
      
      final stream = _videoStream!;
      final existingTracks = stream.getVideoTracks();
      for (final existing in existingTracks) {
        await stream.removeTrack(existing);
      }
      
      track.enabled = true;
      await stream.addTrack(track);
      
      // Update Video Renderer
      videoRenderer.srcObject = stream;
      print('[RTC] RemoteMediaAttacher: Video Stream bound. lines=${stream.getVideoTracks().length}');
    }
  }

  MediaStream? get stream => _videoStream; // Deprecated single accessor
}
