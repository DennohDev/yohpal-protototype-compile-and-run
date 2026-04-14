import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'config/app_config.dart';
import 'controllers/viewer_controller.dart';
import 'models/viewer_state.dart';

class ViewerScreen extends StatefulWidget {
  const ViewerScreen({super.key});

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  final _server = TextEditingController(text: 'ws://macs-macbook-pro.local:9000/ws');
  final _roomId = TextEditingController(text: 'room1');
  final _token = TextEditingController();
  final _lanIp = TextEditingController(text: 'macs-macbook-pro.local');
  final _turnUser = TextEditingController(text: 'localuser');
  final _turnPass = TextEditingController(text: 'localpass');

  ViewerController? _controller;
  bool _initialized = false;

  Future<void> _init() async {
    _controller = ViewerController(
      config: AppConfig(wsUrl: _server.text, roomId: _roomId.text, jwtToken: _token.text),
      lanIp: _lanIp.text,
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
          SizedBox(height: 240, child: renderer == null ? const Center(child: Text('Initialize viewer')) : RTCVideoView(renderer)),
          const SizedBox(height: 12),
          ElevatedButton(onPressed: _initialized ? null : _init, child: const Text('Initialize')),
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed: !_initialized ? null : () async {
              try {
                await _controller!.watch();
              } catch (e) {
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
