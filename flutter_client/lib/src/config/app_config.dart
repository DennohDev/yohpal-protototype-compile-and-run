class AppConfig {
  final String wsUrl;
  final String roomId;
  final String jwtToken;

  const AppConfig({
    required this.wsUrl,
    required this.roomId,
    required this.jwtToken,
  });
}
