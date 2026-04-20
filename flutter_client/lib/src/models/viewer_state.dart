import 'producer_info.dart';

class ViewerState {
  final bool connected;
  final bool loading;
  final String? error;
  final List<ProducerInfo> producers;
  final String? activeSpeakerPeerId;
  final int viewerCount;
  final Map<String, double> peerVolumes;
  final List<String> chatMessages;

  const ViewerState({
    required this.connected,
    required this.loading,
    required this.error,
    required this.producers,
    this.activeSpeakerPeerId,
    this.viewerCount = 0,
    this.peerVolumes = const {},
    this.chatMessages = const [],
  });

  factory ViewerState.initial() {
    return const ViewerState(
      connected: false,
      loading: false,
      error: null,
      producers: [],
      viewerCount: 0,
      peerVolumes: {},
      chatMessages: [],
    );
  }

  ViewerState copyWith({
    bool? connected,
    bool? loading,
    String? error,
    List<ProducerInfo>? producers,
    String? activeSpeakerPeerId,
    int? viewerCount,
    Map<String, double>? peerVolumes,
    List<String>? chatMessages,
  }) {
    return ViewerState(
      connected: connected ?? this.connected,
      loading: loading ?? this.loading,
      error: error ?? this.error,
      producers: producers ?? this.producers,
      activeSpeakerPeerId: activeSpeakerPeerId ?? this.activeSpeakerPeerId,
      viewerCount: viewerCount ?? this.viewerCount,
      peerVolumes: peerVolumes ?? this.peerVolumes,
      chatMessages: chatMessages ?? this.chatMessages,
    );
  }
}
