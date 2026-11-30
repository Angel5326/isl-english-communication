import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<dynamic> _history = [];
  String? _token;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('token');

    try {
      final res = await http.get(
        Uri.parse('https://handy-talk.onrender.com/api/chat/history'),
        headers: {'Authorization': 'Bearer $_token'},
      );
      if (res.statusCode == 200) {
        setState(() => _history = jsonDecode(res.body));
      }
    } catch (e) {
      debugPrint('Error: $e');
    }
  }

  Future<void> _deleteSingleMessage(int id) async {
    final res = await http.delete(
      Uri.parse('https://handy-talk.onrender.com/api/chat/history/$id'),
      headers: {'Authorization': 'Bearer $_token'},
    );
    if (res.statusCode == 200) _loadHistory();
  }

  Future<void> _clearAllHistory() async {
    bool confirm = await showDialog(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Clear All History?'),
      content: const Text('This will delete all your chat messages permanently.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear All', style: TextStyle(color: Colors.red))),
      ],
    ));
    if (confirm != true) return;

    final res = await http.delete(
      Uri.parse('https://handy-talk.onrender.com/api/chat/history/clear/all'),
      headers: {'Authorization': 'Bearer $_token'},
    );
    if (res.statusCode == 200) _loadHistory();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0F19),
      appBar: AppBar(
        title: const Text('Chat History'), 
        backgroundColor: Colors.transparent,
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_sweep, color: Colors.redAccent),
            tooltip: 'Clear All',
            onPressed: _history.isEmpty ? null : _clearAllHistory,
          )
        ],
      ),
      body: _history.isEmpty 
          ? const Center(child: Text('No chat history found.', style: TextStyle(color: Colors.white54)))
          : ListView.builder(
              itemCount: _history.length,
              itemBuilder: (ctx, i) {
                final msg = _history[i];
                bool isMe = msg['sender'] == _token; // Basic check, better to compare with email
                return Card(
                  color: Colors.white.withOpacity(0.05),
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: ListTile(
                    title: Text(msg['text'], style: const TextStyle(color: Colors.white)),
                    subtitle: Text('To: ${msg['receiver']} | ${msg['time'].toString().substring(0, 16)}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                      onPressed: () => _deleteSingleMessage(msg['id']),
                    ),
                  ),
                );
              },
            ),
    );
  }
}