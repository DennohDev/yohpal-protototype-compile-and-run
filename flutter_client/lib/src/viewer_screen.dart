import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;

import 'config/app_config.dart';
import 'controllers/viewer_controller.dart';
import 'models/viewer_state.dart';

class ViewerScreen extends StatefulWidget {
  const ViewerScreen({super.key});

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  // Default to localhost for signaling, but the LAN IP for media will be auto-discovered.
  final _server = TextEditingController(text: 'ws://localhost:3001');
  final _roomId = TextEditingController(text: 'room1');
  final _token = TextEditingController();
  final _lanIp = TextEditingController(); // Leave empty for auto-discovery
  final _turnUser = TextEditingController(text: 'localuser');
  final _turnPass = TextEditingController(text: 'localpass');

  ViewerController? _controller;
  bool _initialized = false;
  bool _isWatching = false;

  Future<void> _init() async {
    String finalLanIp = _lanIp.text.trim();

    // Auto-discovery logic: if LAN IP is empty, fetch it from the server's health check
    if (finalLanIp.isEmpty) {
      try {
        final uri = Uri.parse(_server.text.replaceFirst('ws', 'http'));
        final healthUri = Uri(scheme: uri.scheme, host: uri.host, port: 3000, path: '/health');
        
        print('[Viewer] Attempting IP auto-discovery from $healthUri...');
        final response = await http.get(healthUri).timeout(const Duration(seconds: 3));
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          finalLanIp = data['announcedIp'] ?? '';
          print('[Viewer] Auto-discovered LAN IP: $finalLanIp');
          if (mounted) setState(() => _lanIp.text = finalLanIp);
        }
      } catch (e) {
        print('[Viewer] Auto-discovery failed: $e. Falling back to localhost.');
        finalLanIp = '127.0.0.1';
      }
    }

    _controller = ViewerController(
      config: AppConfig(wsUrl: _server.text, roomId: _roomId.text, jwtToken: _token.text),
      lanIp: finalLanIp,
      turnUsername: _turnUser.text,
      turnPassword: _turnPass.text,
    );
    await _controller!.initialize();
    setState(() => _initialized = true);
  }

  @override
  void dispose() {
    _controller?.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final renderer = _controller?.remoteRenderer;
    return Scaffold(
      appBar: AppBar(title: const Text('Viewer')),
      body: ListView(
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
          if (renderer != null && _isWatching)
            // Show video immediately once Watch is clicked — RTCVideoView renders
            // black until ICE media flows, then switches to live video automatically.
            SizedBox(
              height: 240,
              child: RTCVideoView(
                renderer,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
              ),
            )
          else
            SizedBox(
              height: 240,
              child: Center(
                child: Text(
                  _initialized ? 'Click Watch to start streaming' : 'Initialize viewer',
                  style: const TextStyle(color: Colors.grey),
                ),
              ),
            ),

          const SizedBox(height: 12),
          ElevatedButton(onPressed: _initialized ? null : _init, child: const Text('Initialize')),
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed: !_initialized || _isWatching ? null : () async {
              try {
                setState(() => _isWatching = true);
                await _controller!.watch();
                if (mounted) setState(() {}); 
              } catch (e) {
                if (mounted) setState(() => _isWatching = false);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Watch failed: $e')));
              }
            },
            child: const Text('Watch'),
          ),
          const SizedBox(height: 16),
          if (_controller != null)
            StreamBuilder<ViewerState>(
              stream: _controller!.states,
              initialData: _controller!.state,
              builder: (context, snapshot) {
                final state = snapshot.data ?? ViewerState.initial();
                final remote = _controller!.remoteMedia;
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Connected: ${state.connected}'),
                        Text('Loading: ${state.loading}'),
                        Text('Error: ${state.error ?? "None"}'),
                        const SizedBox(height: 8),
                        const Text('Discovered Producers:'),
                        for (final producer in state.producers)
                          Text('- ${producer.kind} (${producer.producerId})'),
                        const SizedBox(height: 8),
                        const Text('Active Consumers:'),
                        for (final consumer in remote.consumers)
                          Text('- ${consumer.kind} (${consumer.consumerId})'),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
