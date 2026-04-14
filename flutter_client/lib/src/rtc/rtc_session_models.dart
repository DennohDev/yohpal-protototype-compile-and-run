class TransportInfo {
  final String id;
  final Map<String, dynamic> iceParameters;
  final List<dynamic> iceCandidates;
  final Map<String, dynamic> dtlsParameters;

  const TransportInfo({
    required this.id,
    required this.iceParameters,
    required this.iceCandidates,
    required this.dtlsParameters,
  });

  factory TransportInfo.fromSignal(Map<String, dynamic> map) {
    return TransportInfo(
      id: map['id'] as String? ?? '',
      iceParameters: (map['iceParameters'] as Map?)?.cast<String, dynamic>() ?? {},
      iceCandidates: (map['iceCandidates'] as List?) ?? const [],
      dtlsParameters: (map['dtlsParameters'] as Map?)?.cast<String, dynamic>() ?? {},
    );
  }
}
