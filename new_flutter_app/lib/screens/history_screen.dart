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
  static const _baseUrl = 'https://handy-talk.onrender.com';
  List<dynamic> _history = [];
  String? _token;
  String? _myEmail;
  String? _error;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('token');
    _myEmail = prefs.getString('email');
    if (_token == null) {
      if (mounted) setState(() { _error = 'Please log in to view your history.'; _isLoading = false; });
      return;
    }

    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/chat/history'),
        headers: {'Authorization': 'Bearer $_token'},
      );
      if (response.statusCode != 200) {
        throw Exception('Unable to load history (${response.statusCode})');
      }
      if (mounted) {
        setState(() {
          _history = jsonDecode(response.body) as List<dynamic>;
          _error = null;
          _isLoading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() { _error = 'Could not load history: $error'; _isLoading = false; });
      }
    }
  }

  Future<void> _delete(int id) async {
    try {
      final response = await http.delete(
        Uri.parse('$_baseUrl/api/chat/history/$id'),
        headers: {'Authorization': 'Bearer $_token'},
      );
      if (response.statusCode != 200) {
        throw Exception('Delete failed (${response.statusCode})');
      }
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _clearAll() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear all history?'),
        content: const Text('This deletes all messages in your history.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      final response = await http.delete(
        Uri.parse('$_baseUrl/api/chat/history/clear/all'),
        headers: {'Authorization': 'Bearer $_token'},
      );
      if (response.statusCode != 200) {
        throw Exception('Could not clear history (${response.statusCode})');
      }
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  String _formatTime(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    return parsed == null ? '' : parsed.toLocal().toString().substring(0, 16);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chat History'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_sweep, color: Colors.redAccent),
            tooltip: 'Clear all history',
            onPressed: _history.isEmpty ? null : _clearAll,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      TextButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                )
              : _history.isEmpty
                  ? const Center(child: Text('No history'))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount: _history.length,
                        itemBuilder: (context, index) {
                          final message = _history[index] as Map<String, dynamic>;
                          final isMe = message['sender'] == _myEmail;
                          final timestamp = _formatTime(message['time']);
                          return Card(
                            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            child: ListTile(
                              leading: Icon(
                                isMe ? Icons.send : Icons.call_received,
                                color: isMe ? Colors.blueAccent : Colors.green,
                              ),
                              title: Text((message['text'] ?? '').toString()),
                              subtitle: Text(
                                '${isMe ? "To" : "From"}: ${isMe ? message['receiver'] : message['sender']}${timestamp.isEmpty ? "" : " • $timestamp"}',
                              ),
                              trailing: IconButton(
                                tooltip: 'Delete message',
                                icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                                onPressed: () => _delete(message['id'] as int),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}
