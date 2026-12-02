import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'chat_dashboard.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  static const _baseUrl = 'https://handy-talk.onrender.com';
  List<dynamic> _notifications = [];
  String? _token;
  String? _email;
  String? _error;
  bool _isLoading = true;
  final Set<int> _joining = {};
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _load();
    _refreshTimer = Timer.periodic(const Duration(seconds: 10), (_) => _load());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('token');
    _email = prefs.getString('email');
    if (_token == null) {
      if (mounted) setState(() { _error = 'Please log in to view notifications.'; _isLoading = false; });
      return;
    }

    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/notifications'),
        headers: {'Authorization': 'Bearer $_token'},
      );
      if (response.statusCode != 200) {
        throw Exception('Unable to load notifications (${response.statusCode})');
      }
      if (mounted) {
        setState(() {
          _notifications = jsonDecode(response.body) as List<dynamic>;
          _error = null;
          _isLoading = false;
        });
      }
    } catch (error) {
      if (mounted) setState(() { _error = 'Could not load notifications: $error'; _isLoading = false; });
    }
  }

  Future<void> _join(Map<String, dynamic> notification) async {
    final id = notification['id'] as int;
    if (!_joining.add(id)) return;
    setState(() {});
    try {
      final sessionId = notification['session_id'].toString();
      final response = await http.post(
        Uri.parse('$_baseUrl/api/session/join'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'session_id': sessionId, 'user_id': _email}),
      );
      if (response.statusCode != 200) {
        final body = jsonDecode(response.body);
        throw Exception(body['detail'] ?? 'Could not join this session');
      }
      await http.post(
        Uri.parse('$_baseUrl/api/notifications/$id/read'),
        headers: {'Authorization': 'Bearer $_token'},
      );
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ChatDashboard(initialSessionId: sessionId)),
      );
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      _joining.remove(id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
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
              : _notifications.isEmpty
                  ? const Center(child: Text('No notifications'))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount: _notifications.length,
                        itemBuilder: (context, index) {
                          final notification = _notifications[index] as Map<String, dynamic>;
                          final id = notification['id'] as int;
                          return Card(
                            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            child: ListTile(
                              leading: Icon(
                                notification['is_read'] == true ? Icons.phone : Icons.phone_in_talk,
                                color: notification['is_read'] == true ? Colors.grey : Colors.green,
                              ),
                              title: Text('${notification['from']} is calling'),
                              subtitle: Text('Session code: ${notification['session_id']}'),
                              trailing: FilledButton(
                                onPressed: _joining.contains(id) ? null : () => _join(notification),
                                child: _joining.contains(id)
                                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                    : const Text('Join'),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}
