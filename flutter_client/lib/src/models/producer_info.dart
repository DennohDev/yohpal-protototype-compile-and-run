class ProducerInfo {
  final String producerId;
  final String kind;
  final String? peerId;

  const ProducerInfo({
    required this.producerId,
    required this.kind,
    this.peerId,
  });

  factory ProducerInfo.fromMap(Map<String, dynamic> map) {
    return ProducerInfo(
      producerId: map['producerId'] as String? ?? '',
      kind: map['kind'] as String? ?? '',
      peerId: map['peerId'] as String?,
    );
  }
}
