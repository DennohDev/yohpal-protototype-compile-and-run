import 'producer_info.dart';

class ViewerState {
  final bool connected;
  final bool loading;
  final String? error;
  final List<ProducerInfo> producers;

  const ViewerState({
    required this.connected,
    required this.loading,
    required this.error,
    required this.producers,
  });

  factory ViewerState.initial() {
    return const ViewerState(
      connected: false,
      loading: false,
      error: null,
      producers: [],
    );
  }

  ViewerState copyWith({
    bool? connected,
    bool? loading,
    String? error,
    List<ProducerInfo>? producers,
  }) {
    return ViewerState(
      connected: connected ?? this.connected,
      loading: loading ?? this.loading,
      error: error,
      producers: producers ?? this.producers,
    );
  }
}
