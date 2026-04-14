import 'package:flutter/material.dart';
import 'broadcaster_screen.dart';
import 'viewer_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('YohPal Local Prototype')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ElevatedButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BroadcasterScreen())),
            child: const Text('Broadcaster Mode'),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ViewerScreen())),
            child: const Text('Viewer Mode'),
          ),
        ],
      ),
    );
  }
}
