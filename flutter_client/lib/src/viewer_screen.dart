import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:http/http.dart' as http;
import 'theme/app_theme.dart';
import 'widgets/premium_widgets.dart';
import 'controllers/viewer_controller.dart';
import 'models/viewer_state.dart';
import 'config/app_config.dart';

class ViewerScreen extends StatefulWidget {
  final String roomId;
  final String serverUrl;
  final String token;

  const ViewerScreen({
    super.key,
    required this.roomId,
    required this.serverUrl,
    required this.token,
  });

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  ViewerController? _controller;
  bool _isWatching = false;
  final TextEditingController _chatInputCtrl = TextEditingController();
  final ScrollController _chatScrollCtrl = ScrollController();

  @override
  void dispose() {
    _controller?.stop();
    _chatInputCtrl.dispose();
    _chatScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _startWatching() async {
    print('[DEBUG] UI: _startWatching sequence started');

    _controller = ViewerController(
      config: AppConfig(
        wsUrl: widget.serverUrl, 
        roomId: widget.roomId, 
        jwtToken: widget.token
      ),
      lanIp: '127.0.0.1', // Hardcoded for local prototype stability
      turnUsername: 'localuser',
      turnPassword: 'localpass',
    );

    // CRITICAL: Refresh UI immediately so StreamBuilder binds to the new controller's stream
    if (mounted) setState(() {});
    print('[DEBUG] UI: ViewerController created and UI notified.');

    await _controller!.initialize();
    await _controller!.watch();
    if (mounted) setState(() => _isWatching = true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: StreamBuilder<ViewerState>(
        stream: _controller?.states,
        initialData: _controller?.state ?? ViewerState.initial(),
        builder: (context, snapshot) {
          final state = snapshot.data!;
          final isActiveSpeaker = state.activeSpeakerPeerId != null;
          
          return Stack(
            children: [
              Positioned.fill(
                child: _isWatching && _controller?.remoteRenderer != null
                    ? AnimatedContainer(
                        duration: const Duration(milliseconds: 500),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: isActiveSpeaker ? AppTheme.primary.withOpacity(0.5) : Colors.transparent,
                            width: 4,
                          ),
                        ),
                        child: Stack(
                          children: [
                            if (state.producers.any((p) => p.kind == 'video' && p.paused))
                              Center(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    GlassCard(
                                      padding: const EdgeInsets.all(24),
                                      borderRadius: BorderRadius.circular(40),
                                      child: const FaIcon(FontAwesomeIcons.videoSlash, color: Colors.white, size: 40),
                                    ),
                                    const SizedBox(height: 16),
                                    const Text(
                                      'Camera is off',
                                      style: TextStyle(color: Colors.white70, fontSize: 16, fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ),
                              )
                            else
                              RTCVideoView(
                                _controller!.remoteRenderer,
                                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                              ),
                            Positioned.fill(
                              child: Opacity(
                                opacity: 0.01,
                                child: IgnorePointer(
                                  child: RTCVideoView(_controller!.remoteAudioRenderer),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : Container(
                        color: AppTheme.background,
                        child: Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(FontAwesomeIcons.play, color: Colors.white24, size: 64),
                              const SizedBox(height: 24),
                              if (state.loading)
                                const CircularProgressIndicator(color: AppTheme.primary)
                              else
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 48),
                                  child: CrimsonButton(
                                    text: 'Start Watching',
                                    onPressed: _startWatching,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
              ),

              if (_isWatching) ...[
                Positioned(
                  top: 60,
                  left: 20,
                  right: 20,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      GlassCard(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        borderRadius: BorderRadius.circular(12),
                        child: Row(
                          children: [
                            const Icon(FontAwesomeIcons.userGroup, color: Colors.white70, size: 14),
                            const SizedBox(width: 8),
                            Text('${state.viewerCount}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          if (state.producers.any((p) => p.kind == 'audio' && p.paused))
                            const Padding(
                              padding: EdgeInsets.only(right: 8),
                              child: StatusBadge(label: 'MUTED', color: Colors.orange),
                            ),
                          const StatusBadge(label: 'LIVE', color: AppTheme.primary),
                        ],
                      ),
                    ],
                  ),
                ),
                
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // --- Chat Messages ---
                      if (state.chatMessages.isNotEmpty)
                        SizedBox(
                          height: 140,
                          child: ListView.builder(
                            controller: _chatScrollCtrl,
                            reverse: true,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            itemCount: state.chatMessages.length,
                            itemBuilder: (ctx, i) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const CircleAvatar(radius: 10, backgroundColor: Color(0xFFE53935), child: Text('Y', style: TextStyle(fontSize: 8))),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: GlassCard(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      borderRadius: BorderRadius.circular(12),
                                      child: Text(state.chatMessages[i], style: const TextStyle(fontSize: 12)),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      // --- Chat Input Row ---
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
                        child: Row(
                          children: [
                            Expanded(
                              child: GlassCard(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                                borderRadius: BorderRadius.circular(16),
                                child: TextField(
                                  controller: _chatInputCtrl,
                                  style: const TextStyle(color: Colors.white, fontSize: 13),
                                  decoration: const InputDecoration(
                                    hintText: 'Send a message...',
                                    hintStyle: TextStyle(color: Colors.white38),
                                    border: InputBorder.none,
                                  ),
                                  onSubmitted: (v) {
                                    if (v.trim().isEmpty) return;
                                    _controller?.sendChatMessage(v.trim());
                                    _chatInputCtrl.clear();
                                  },
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _buildActionCircle(Icons.favorite_border, Colors.pinkAccent),
                          ],
                        ),
                      ),
                      // -- Audio Indicator --
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _buildAudioPulse(state),
                      ),
                    ],
                  ),
                ),
                
                if (isActiveSpeaker)
                  Positioned(
                    top: 120,
                    right: 20,
                    child: GlassCard(
                      blur: 20,
                      opacity: 0.2,
                      padding: const EdgeInsets.all(8),
                      borderRadius: BorderRadius.circular(12),
                      child: const Column(
                        children: [
                          Icon(Icons.volume_up, color: AppTheme.primary, size: 16),
                          SizedBox(height: 4),
                          Text('SPEAKING', style: TextStyle(fontSize: 8, fontWeight: FontWeight.bold, color: AppTheme.primary)),
                        ],
                      ),
                    ),
                  ),
              ],

              Positioned(
                top: 50,
                left: 20,
                child: IconButton(
                  icon: const Icon(Icons.arrow_back_ios, color: Colors.white),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
              
              if (state.error != null)
                Positioned(
                  bottom: 120,
                  left: 20,
                  right: 20,
                  child: GlassCard(
                    opacity: 0.2,
                    child: Text('Error: ${state.error}', style: const TextStyle(color: Colors.redAccent)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAudioPulse(ViewerState state) {
    // Show indicator if ANY broadcaster is speaking
    final isDetected = state.peerVolumes.values.any((v) => v > 0.08);
    
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      borderRadius: BorderRadius.circular(20),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.volume_up, 
            color: isDetected ? Colors.greenAccent : Colors.white24,
            size: 16,
          ),
          const SizedBox(width: 8),
          Text(
            isDetected ? 'AUDIO LIVE' : 'WAITING FOR AUDIO',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: isDetected ? Colors.greenAccent : Colors.white24,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionCircle(IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white24),
      ),
      child: Icon(icon, color: color, size: 24),
    );
  }
}
