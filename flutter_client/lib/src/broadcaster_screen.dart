import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'config/app_config.dart';
import 'controllers/broadcaster_controller.dart';

class BroadcasterScreen extends StatefulWidget {
  const BroadcasterScreen({super.key});

  @override
  State<BroadcasterScreen> createState() => _BroadcasterScreenState();
}

class _BroadcasterScreenState extends State<BroadcasterScreen> {
  final _server = TextEditingController(text: 'ws://macs-macbook-pro.local:9000/ws');
  final _roomId = TextEditingController(text: 'room1');
  final _token = TextEditingController();
  final _lanIp = TextEditingController(text: 'macs-macbook-pro.local');
  final _turnUser = TextEditingController(text: 'localuser');
  final _turnPass = TextEditingController(text: 'localpass');

  BroadcasterController? _controller;
  bool _initialized = false;

  Future<void> _init() async {
    _controller = BroadcasterController(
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
    final renderer = _controller?.localRenderer;
    return Scaffold(
      appBar: AppBar(title: const Text('Broadcaster')),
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
          SizedBox(height: 240, child: renderer == null ? const Center(child: Text('Initialize preview')) : RTCVideoView(renderer, mirror: true)),
          const SizedBox(height: 12),
          ElevatedButton(onPressed: _initialized ? null : _init, child: const Text('Initialize')),
          const SizedBox(height: 8),
          ElevatedButton(
            onPressed: !_initialized ? null : () async {
              try {
                await _controller!.goLive();
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Prototype go-live flow started')));
              } catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Go live failed: $e')));
              }
            },
            child: const Text('Go Live'),
          ),
        ],
      ),
    );
  }
}
