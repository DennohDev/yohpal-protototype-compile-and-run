import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:http/http.dart' as http;
import 'theme/app_theme.dart';
import 'widgets/premium_widgets.dart';
import 'controllers/broadcaster_controller.dart';
import 'models/broadcaster_state.dart';
import 'config/app_config.dart';

class BroadcasterScreen extends StatefulWidget {
  final String roomId;
  final String serverUrl;
  final String token;

  const BroadcasterScreen({
    super.key,
    required this.roomId,
    required this.serverUrl,
    required this.token,
  });

  @override
  State<BroadcasterScreen> createState() => _BroadcasterScreenState();
}

class _BroadcasterScreenState extends State<BroadcasterScreen> {
  BroadcasterController? _controller;
  bool _isMicOn = true;
  bool _isCameraOn = true;
  final List<String> _uiLogs = [];
  final TextEditingController _chatInputCtrl = TextEditingController();
  final ScrollController _chatScrollCtrl = ScrollController();

  void _addUiLog(String msg) {
    print(msg);
    if (mounted) setState(() => _uiLogs.insert(0, msg));
  }

  @override
  void dispose() {
    _controller?.stop();
    _chatInputCtrl.dispose();
    _chatScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _startBroadcasting() async {
    _addUiLog('[DEBUG] UI: BUTTON CLICKED!');
    
    try {
      // 1. Create controller immediately
      _addUiLog('[DEBUG] UI: Constructing Controller...');
      _controller = BroadcasterController(
        config: AppConfig(
          wsUrl: widget.serverUrl, 
          roomId: widget.roomId, 
          jwtToken: widget.token
        ),
        lanIp: '127.0.0.1',
        turnUsername: 'localuser',
        turnPassword: 'localpass',
      );

      if (mounted) setState(() {});
      _addUiLog('[DEBUG] UI: Controller assigned to state.');

      _addUiLog('[DEBUG] UI: Starting initialization...');
      await _controller!.initialize();
      
      _addUiLog('[DEBUG] UI: Going Live...');
      await _controller!.goLive();
    } catch (e, stack) {
      _addUiLog('[ERROR] UI: STASH CRASHED! $e');
      print('CRASH: $stack');
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: StreamBuilder<BroadcasterState>(
        stream: _controller?.stateStream,
        initialData: _controller?.currentState ?? BroadcasterState.initial(),
        builder: (context, snapshot) {
          final state = snapshot.data!;
          final isLive = state.status == BroadcasterStatus.live;
          
          return Stack(
            children: [
              // 1. Full Screen Video Preview
              Positioned.fill(
                child: _controller?.localRenderer != null
                    ? Stack(
                    children: [
                      Positioned.fill(
                        child: AnimatedOpacity(
                          opacity: _isCameraOn ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 300),
                          child: RTCVideoView(
                            _controller!.localRenderer,
                            mirror: true,
                            objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: AnimatedOpacity(
                          opacity: !_isCameraOn ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 300),
                          child: const Center(
                            child: Icon(Icons.person, size: 160, color: Colors.white24),
                          ),
                        ),
                      ),
                    ],
                  )
                    : Container(
                        color: AppTheme.background,
                        child: const Center(
                          child: CircularProgressIndicator(color: AppTheme.primary),
                        ),
                      ),
              ),

              // 2. Top Header Overlay
              Positioned(
                top: 60,
                left: 20,
                right: 20,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back_ios, color: Colors.white),
                      onPressed: () {
                        _controller?.stop();
                        Navigator.of(context).pop();
                      },
                    ),
                    if (isLive) 
                      const StatusBadge(label: 'LIVE', color: AppTheme.primary)
                    else 
                      StatusBadge(label: state.status.name.toUpperCase(), color: Colors.blueAccent),
                    
                    if (isLive)
                      GlassCard(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        borderRadius: BorderRadius.circular(12),
                        child: Row(
                          children: [
                            const Icon(Icons.remove_red_eye_outlined, color: Colors.white70, size: 16),
                            const SizedBox(width: 8),
                            Text('${state.viewerCount}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),

              // 3. Bottom Controls Overlay
              Positioned(
                bottom: 40,
                left: 20,
                right: 20,
                child: Column(
                  children: [
                    if (isLive) ...[                     
                      // --- Live Chat Log ---
                      SizedBox(
                        height: 140,
                        child: Builder(builder: (ctx) {
                          final msgs = _controller?.chatMessages ?? [];
                          if (msgs.isEmpty) {
                            return const Center(
                              child: Text('Chat will appear here...', style: TextStyle(color: Colors.white24, fontSize: 12)),
                            );
                          }
                          return ListView.builder(
                            controller: _chatScrollCtrl,
                            reverse: true,
                            itemCount: msgs.length,
                            itemBuilder: (ctx, i) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const CircleAvatar(radius: 10, backgroundColor: AppTheme.primary, child: Text('Y', style: TextStyle(fontSize: 8))),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: GlassCard(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      borderRadius: BorderRadius.circular(12),
                                      child: Text(msgs[i], style: const TextStyle(fontSize: 12)),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 10),
                      // --- Chat Input ---
                      Row(
                        children: [
                          Expanded(
                            child: GlassCard(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                              borderRadius: BorderRadius.circular(16),
                              child: TextField(
                                controller: _chatInputCtrl,
                                style: const TextStyle(color: Colors.white, fontSize: 13),
                                decoration: const InputDecoration(
                                  hintText: 'Say something...',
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
                          GestureDetector(
                            onTap: () {
                              final v = _chatInputCtrl.text.trim();
                              if (v.isEmpty) return;
                              _controller?.sendChatMessage(v);
                              _chatInputCtrl.clear();
                            },
                            child: GlassCard(
                              padding: const EdgeInsets.all(14),
                              borderRadius: BorderRadius.circular(50),
                              child: const Icon(Icons.send_rounded, color: AppTheme.primary, size: 20),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _buildCircularControl(
                          icon: _isMicOn ? Icons.mic_none : Icons.mic_off,
                          isActive: _isMicOn,
                          volumeLevel: _isMicOn ? state.volumeLevel : 0.0,
                          onTap: () {
                            setState(() => _isMicOn = !_isMicOn);
                            _controller?.toggleMic(_isMicOn);
                          },
                        ),
                        
                        _buildCircularControl(
                          icon: state.isFrontCamera ? Icons.camera_front : Icons.camera_rear,
                          isActive: true,
                          onTap: () => _controller?.switchCamera(),
                        ),

                        _buildLiveButton(state),

                        _buildCircularControl(
                          icon: state.isScreenSharing ? Icons.stop_screen_share_outlined : Icons.screen_share_outlined,
                          isActive: state.isScreenSharing,
                          onTap: () => _controller?.toggleScreenSharing(),
                        ),

                        _buildCircularControl(
                          icon: _isCameraOn ? Icons.videocam_outlined : Icons.videocam_off_outlined,
                          isActive: _isCameraOn,
                          onTap: () {
                            setState(() => _isCameraOn = !_isCameraOn);
                            _controller?.toggleCamera(_isCameraOn);
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (state.error != null)
                Positioned(
                  top: 120,
                  left: 20,
                  right: 20,
                  child: GlassCard(
                    opacity: 0.2,
                    child: Text('Error: ${state.error}', style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCircularControl({required IconData icon, required bool isActive, required VoidCallback onTap, double volumeLevel = 0.0}) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            if (volumeLevel > 0.1)
              BoxShadow(
                color: AppTheme.primary.withOpacity((volumeLevel * 0.8).clamp(0.0, 0.8)),
                blurRadius: 30 * volumeLevel,
                spreadRadius: 15 * volumeLevel,
              ),
          ],
        ),
        child: GlassCard(
          padding: const EdgeInsets.all(16),
          borderRadius: BorderRadius.circular(50),
          child: Icon(icon, color: isActive ? Colors.white : Colors.redAccent, size: 24),
        ),
      ),
    );
  }

  Widget _buildLiveButton(BroadcasterState state) {
    final isLive = state.status == BroadcasterStatus.live;
    final isBusy = state.status == BroadcasterStatus.goingLive || state.status == BroadcasterStatus.initializing;

    return GestureDetector(
      onTap: () {
        _addUiLog('[DEBUG] UI: BUTTON GESTURE DETECTED!');
        if (isLive) {
          _controller?.stop();
        } else {
          _startBroadcasting();
        }
      },
      child: Container(
        width: 80,
        height: 80,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white24, width: 4),
          gradient: RadialGradient(
            colors: isLive 
              ? [Colors.red, Colors.red.shade900]
              : [AppTheme.primary, AppTheme.secondary],
          ),
          boxShadow: [
            BoxShadow(
              color: AppTheme.primary.withOpacity(0.4),
              blurRadius: 20,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Center(
          child: isBusy 
            ? const CircularProgressIndicator(color: Colors.white, strokeWidth: 2)
            : Icon(isLive ? Icons.stop : Icons.sensors, color: Colors.white, size: 32),
        ),
      ),
    );
  }
}
