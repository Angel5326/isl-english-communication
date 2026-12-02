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
  final Set<int> _declining = {};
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
        body: jsonEncode({
          'session_id': sessionId,
          'user_id': _email,
          'notification_id': id,
        }),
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

  Future<void> _decline(Map<String, dynamic> notification) async {
    final id = notification['id'] as int;
    if (!_declining.add(id)) return;
    setState(() {});
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/notifications/$id/decline'),
        headers: {'Authorization': 'Bearer $_token'},
      );
      if (response.statusCode != 200) {
        final body = jsonDecode(response.body);
        throw Exception(body['detail'] ?? 'Could not decline this call');
      }
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      _declining.remove(id);
      if (mounted) setState(() {});
    }
  }

  String _titleFor(Map<String, dynamic> notification) {
    final status = (notification['status'] ?? 'pending').toString();
    final direction = (notification['direction'] ?? 'incoming').toString();
    final contact = (notification['contact'] ?? notification['from']).toString();
    switch (status) {
      case 'missed':
        return direction == 'incoming'
            ? 'Missed call from ${notification['from']}'
            : 'Your call to $contact was missed';
      case 'declined':
        return direction == 'incoming'
            ? 'You declined $contact\'s call'
            : '$contact declined your call';
      case 'accepted':
        return direction == 'incoming'
            ? 'You joined ${notification['from']}\'s call'
            : '$contact accepted your call';
      default:
        return '${notification['from']} is calling';
    }
  }

  String _subtitleFor(Map<String, dynamic> notification) {
    final status = (notification['status'] ?? 'pending').toString();
    final sessionCode = notification['session_id'];
    if (status == 'missed') {
      return 'Not answered within 60 seconds • Session code: $sessionCode';
    }
    return 'Session code: $sessionCode';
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
                          final status = (notification['status'] ?? 'pending').toString();
                          final direction = (notification['direction'] ?? 'incoming').toString();
                          final pendingIncoming = status == 'pending' && direction == 'incoming';
                          return Card(
                            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            child: ListTile(
                              leading: Icon(
                                status == 'missed'
                                    ? Icons.phone_missed
                                    : status == 'declined'
                                        ? Icons.call_end
                                        : status == 'accepted'
                                            ? Icons.call
                                            : Icons.phone_in_talk,
                                color: status == 'missed' || status == 'declined'
                                    ? Colors.redAccent
                                    : status == 'accepted'
                                        ? Colors.grey
                                        : Colors.green,
                              ),
                              title: Text(_titleFor(notification)),
                              subtitle: Text(_subtitleFor(notification)),
                              trailing: pendingIncoming
                                  ? Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: 'Decline call',
                                          onPressed: _declining.contains(id)
                                              ? null
                                              : () => _decline(notification),
                                          icon: const Icon(Icons.call_end, color: Colors.redAccent),
                                        ),
                                        FilledButton(
                                          onPressed: _joining.contains(id)
                                              ? null
                                              : () => _join(notification),
                                          child: _joining.contains(id)
                                              ? const SizedBox(
                                                  width: 18,
                                                  height: 18,
                                                  child: CircularProgressIndicator(strokeWidth: 2),
                                                )
                                              : const Text('Join'),
                                        ),
                                      ],
                                    )
                                  : null,
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}
