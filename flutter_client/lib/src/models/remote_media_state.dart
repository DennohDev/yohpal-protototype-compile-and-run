import 'consumer_info.dart';

class RemoteMediaState {
  final List<ConsumerInfo> consumers;
  final String? activeVideoConsumerId;
  final String? activeAudioConsumerId;

  const RemoteMediaState({
    required this.consumers,
    required this.activeVideoConsumerId,
    required this.activeAudioConsumerId,
  });

  factory RemoteMediaState.initial() {
    return const RemoteMediaState(
      consumers: [],
      activeVideoConsumerId: null,
      activeAudioConsumerId: null,
    );
  }

  RemoteMediaState upsert(ConsumerInfo info) {
    final next = [...consumers.where((c) => c.consumerId != info.consumerId), info];
    return RemoteMediaState(
      consumers: next,
      activeVideoConsumerId: info.kind == 'video' ? info.consumerId : activeVideoConsumerId,
      activeAudioConsumerId: info.kind == 'audio' ? info.consumerId : activeAudioConsumerId,
    );
  }

  RemoteMediaState removeByProducerId(String producerId) {
    final next = consumers.where((c) => c.producerId != producerId).toList();
    return RemoteMediaState(
      consumers: next,
      activeVideoConsumerId: next.where((c) => c.kind == 'video').map((c) => c.consumerId).cast<String?>().fold<String?>(null, (a, b) => a ?? b),
      activeAudioConsumerId: next.where((c) => c.kind == 'audio').map((c) => c.consumerId).cast<String?>().fold<String?>(null, (a, b) => a ?? b),
    );
  }
}
