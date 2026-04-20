import '../controllers/broadcaster_controller.dart';

class BroadcasterState {
  final BroadcasterStatus status;
  final String? error;
  final double volumeLevel;
  final String? activeSpeakerPeerId;
  final int viewerCount;
  final Map<String, double> peerVolumes;
  final bool isScreenSharing;
  final bool isFrontCamera;

  const BroadcasterState({
    required this.status,
    this.error,
    this.viewerCount = 0,
    this.volumeLevel = 0.0,
    this.activeSpeakerPeerId,
    this.peerVolumes = const {},
    this.isScreenSharing = false,
    this.isFrontCamera = true,
  });

  factory BroadcasterState.initial() {
    return const BroadcasterState(
      status: BroadcasterStatus.initial,
      viewerCount: 0,
      peerVolumes: {},
      isScreenSharing: false,
      isFrontCamera: true,
    );
  }

  BroadcasterState copyWith({
    BroadcasterStatus? status,
    String? error,
    int? viewerCount,
    double? volumeLevel,
    String? activeSpeakerPeerId,
    Map<String, double>? peerVolumes,
    bool? isScreenSharing,
    bool? isFrontCamera,
  }) {
    return BroadcasterState(
      status: status ?? this.status,
      error: error,
      viewerCount: viewerCount ?? this.viewerCount,
      volumeLevel: volumeLevel ?? this.volumeLevel,
      activeSpeakerPeerId: activeSpeakerPeerId ?? this.activeSpeakerPeerId,
      peerVolumes: peerVolumes ?? this.peerVolumes,
      isScreenSharing: isScreenSharing ?? this.isScreenSharing,
      isFrontCamera: isFrontCamera ?? this.isFrontCamera,
    );
  }
}
