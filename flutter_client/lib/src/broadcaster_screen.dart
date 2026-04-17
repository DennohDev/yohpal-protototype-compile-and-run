import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;

import 'config/app_config.dart';
import 'controllers/broadcaster_controller.dart';

class BroadcasterScreen extends StatefulWidget {
  const BroadcasterScreen({super.key});

  @override
  State<BroadcasterScreen> createState() => _BroadcasterScreenState();
}

class _BroadcasterScreenState extends State<BroadcasterScreen> {
  final _server = TextEditingController(text: 'ws://localhost:3001');
  final _roomId = TextEditingController(text: 'room1');
  final _token = TextEditingController();
  final _lanIp = TextEditingController(); // Leave empty for auto-discovery
  final _turnUser = TextEditingController(text: 'localuser');
  final _turnPass = TextEditingController(text: 'localpass');

  BroadcasterController? _controller;
  BroadcasterStatus _status = BroadcasterStatus.initial;
  
  StreamSubscription<BroadcasterStatus>? _statusSub;
  StreamSubscription<String?>? _errorSub;

  final List<String> _logs = [];

  void _addLog(String msg) {
    if (!mounted) return;
    setState(() {
      _logs.insert(0, '${DateTime.now().toIso8601String().split('T').last.substring(0, 8)} - $msg');
      if (_logs.length > 50) _logs.removeLast();
    });
  }

  Future<void> _init() async {
    String finalLanIp = _lanIp.text.trim();

    // Auto-discovery logic: if LAN IP is empty, fetch it from the server's health check
    if (finalLanIp.isEmpty) {
      try {
        final uri = Uri.parse(_server.text.replaceFirst('ws', 'http'));
        final healthUri = Uri(scheme: uri.scheme, host: uri.host, port: 3000, path: '/health');
        
        _addLog('Attempting IP auto-discovery from $healthUri...');
        final response = await http.get(healthUri).timeout(const Duration(seconds: 3));
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          finalLanIp = data['announcedIp'] ?? '';
          _addLog('Auto-discovered LAN IP: $finalLanIp');
          if (mounted) setState(() => _lanIp.text = finalLanIp);
        }
      } catch (e) {
        _addLog('Auto-discovery failed: $e. Falling back to localhost.');
        finalLanIp = '127.0.0.1';
      }
    }

    _controller = BroadcasterController(
      config: AppConfig(wsUrl: _server.text, roomId: _roomId.text, jwtToken: _token.text),
      lanIp: finalLanIp,
      turnUsername: _turnUser.text,
      turnPassword: _turnPass.text,
    );

    _statusSub = _controller!.status.listen((status) {
      if (!mounted) return;
      setState(() => _status = status);
      _addLog('Status changed: ${status.name}');
    });

    _errorSub = _controller!.errors.listen((error) {
      if (error != null) _addLog('ERROR: $error');
    });

    _addLog('Initializing camera preview...');
    await _controller!.initialize();
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    _errorSub?.cancel();
    _controller?.stop();
    super.dispose();
  }

  Widget _buildSetupView() {
    final renderer = _controller?.localRenderer;
    final isInitialized = _status != BroadcasterStatus.initial && _status != BroadcasterStatus.stopped;
    
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(controller: _server, decoration: const InputDecoration(labelText: 'Server URL (ws://...)')),
        const SizedBox(height: 8),
        TextField(controller: _roomId, decoration: const InputDecoration(labelText: 'Room ID')),
        const SizedBox(height: 8),
        TextField(controller: _token, decoration: const InputDecoration(labelText: 'JWT Token')),
        const SizedBox(height: 8),
        TextField(controller: _lanIp, decoration: const InputDecoration(labelText: 'LAN IP')),
        const SizedBox(height: 8),
        TextField(controller: _turnUser, decoration: const InputDecoration(labelText: 'TURN Username')),
        const SizedBox(height: 8),
        TextField(controller: _turnPass, decoration: const InputDecoration(labelText: 'TURN Password')),
        const SizedBox(height: 12),
        SizedBox(height: 240, child: renderer == null ? const Center(child: Text('Initialize preview')) : RTCVideoView(renderer, mirror: true)),
        const SizedBox(height: 12),
        ElevatedButton(onPressed: isInitialized ? null : _init, child: const Text('Initialize')),
        const SizedBox(height: 8),
        ElevatedButton(
          onPressed: !isInitialized ? null : () async {
            _addLog('Triggering go live flow...');
            await _controller!.goLive();
          },
          child: const Text('Go Live'),
        ),
        const SizedBox(height: 16),
        const Text('Logs:', style: TextStyle(fontWeight: FontWeight.bold)),
        ..._logs.map((L) => Text(L, style: const TextStyle(fontSize: 12, color: Colors.grey))),
      ],
    );
  }

  Widget _buildLiveView() {
    final renderer = _controller?.localRenderer;
    return Column(
      children: [
        Expanded(
          flex: 3,
          child: Stack(
            children: [
              if (renderer != null) 
                Positioned.fill(child: RTCVideoView(renderer, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)),
              Positioned(
                top: 16,
                right: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(4)),
                  child: const Row(
                    children: [
                      Icon(Icons.circle, color: Colors.white, size: 12),
                      SizedBox(width: 6),
                      Text('LIVE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ),
              Positioned(
                bottom: 16,
                left: 0,
                right: 0,
                child: Center(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade900, foregroundColor: Colors.white),
                    onPressed: () async {
                      _addLog('Stopping stream...');
                      await _controller!.stop();
                      setState(() => _status = BroadcasterStatus.initial);
                    },
                    child: const Text('End Stream'),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          flex: 1,
          child: Container(
            color: Colors.grey.shade100,
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Live Logs & Events', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const Divider(),
                Expanded(
                  child: ListView.builder(
                    itemCount: _logs.length,
                    itemBuilder: (ctx, i) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(_logs[i], style: const TextStyle(fontSize: 12, fontFamily: 'monospace')),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLive = _status == BroadcasterStatus.live;
    return Scaffold(
      appBar: isLive ? null : AppBar(title: const Text('Broadcaster Setup')),
      body: SafeArea(
        child: isLive ? _buildLiveView() : _buildSetupView(),
      ),
    );
  }
}
