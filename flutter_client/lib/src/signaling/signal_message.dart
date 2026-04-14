class SignalMessage {
  final String action;
  final String? requestId;
  final Map<String, dynamic> data;

  const SignalMessage({
    required this.action,
    required this.requestId,
    required this.data,
  });

  factory SignalMessage.fromMap(Map<String, dynamic> map) {
    return SignalMessage(
      action: map['action'] as String? ?? 'unknown',
      requestId: map['requestId'] as String?,
      data: (map['data'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{},
    );
  }

  Map<String, dynamic> toMap() => {
        'action': action,
        'requestId': requestId,
        'data': data,
      };
}
