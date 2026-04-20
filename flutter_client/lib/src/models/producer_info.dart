class ProducerInfo {
  final String producerId;
  final String kind;
  final String? peerId;
  final bool paused;

  const ProducerInfo({
    required this.producerId,
    required this.kind,
    this.peerId,
    this.paused = false,
  });

  factory ProducerInfo.fromMap(Map<String, dynamic> map) {
    return ProducerInfo(
      producerId: map['producerId'] as String? ?? '',
      kind: map['kind'] as String? ?? '',
      peerId: map['peerId'] as String?,
      paused: map['paused'] as bool? ?? false,
    );
  }

  ProducerInfo copyWith({
    String? producerId,
    String? kind,
    String? peerId,
    bool? paused,
  }) {
    return ProducerInfo(
      producerId: producerId ?? this.producerId,
      kind: kind ?? this.kind,
      peerId: peerId ?? this.peerId,
      paused: paused ?? this.paused,
    );
  }
}
