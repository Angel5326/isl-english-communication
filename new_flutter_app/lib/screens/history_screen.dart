import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/profile_avatar.dart';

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
  Map<String, dynamic>? _selectedPeer;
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
      if (mounted) {
        setState(() {
          _error = 'Please log in to view your history.';
          _isLoading = false;
        });
      }
      return;
    }

    if (mounted) setState(() => _isLoading = true);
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
        setState(() {
          _error = 'Could not load history: $error';
          _isLoading = false;
        });
      }
    }
  }

  List<Map<String, dynamic>> _participantsFor(Map<String, dynamic> message) {
    final participants = message['participants'];
    if (participants is List) {
      return participants
          .whereType<Map>()
          .map((participant) => Map<String, dynamic>.from(participant))
          .toList();
    }
    return [
      {'email': message['sender'], 'name': message['sender']},
      {'email': message['receiver'], 'name': message['receiver']},
    ];
  }

  DateTime? _dateOf(dynamic value) =>
      DateTime.tryParse(value?.toString() ?? '');

  List<Map<String, dynamic>> get _conversations {
    final latestByEmail = <String, Map<String, dynamic>>{};
    for (final item in _history) {
      if (item is! Map) continue;
      final message = Map<String, dynamic>.from(item);
      for (final person in _participantsFor(message)) {
        final email = (person['email'] ?? '').toString();
        if (email.isEmpty || email == _myEmail) continue;
        final previous =
            latestByEmail[email]?['latest'] as Map<String, dynamic>?;
        final previousDate = _dateOf(previous?['time']);
        final messageDate = _dateOf(message['time']);
        if (previous == null ||
            (messageDate != null &&
                (previousDate == null || messageDate.isAfter(previousDate)))) {
          latestByEmail[email] = {...person, 'latest': message};
        }
      }
    }
    final conversations = latestByEmail.values.toList();
    conversations.sort((first, second) {
      final firstDate = _dateOf((first['latest'] as Map)['time']);
      final secondDate = _dateOf((second['latest'] as Map)['time']);
      if (firstDate == null) return secondDate == null ? 0 : 1;
      if (secondDate == null) return -1;
      return secondDate.compareTo(firstDate);
    });
    return conversations;
  }

  List<Map<String, dynamic>> get _selectedMessages {
    final peerEmail = _selectedPeer?['email'];
    if (peerEmail == null) return [];
    final messages = _history
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((message) {
      final emails = _participantsFor(message)
          .map((person) => person['email']?.toString())
          .toSet();
      return emails.contains(_myEmail) && emails.contains(peerEmail);
    }).toList();
    messages.sort((first, second) {
      final firstDate = _dateOf(first['time']);
      final secondDate = _dateOf(second['time']);
      if (firstDate == null) return secondDate == null ? 0 : -1;
      if (secondDate == null) return 1;
      return firstDate.compareTo(secondDate);
    });
    return messages;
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
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _clearAll() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear all history?'),
        content: const Text('This deletes all messages in your history.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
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
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  String _formatTime(dynamic value) {
    final parsed = _dateOf(value);
    if (parsed == null) return '';
    final local = parsed.toLocal().toString();
    return local.length > 16 ? local.substring(0, 16) : local;
  }

  void _openConversation(Map<String, dynamic> conversation) {
    setState(() {
      _selectedPeer = {
        'email': conversation['email'],
        'name': conversation['name'],
        'profile_pic': conversation['profile_pic'],
      };
    });
  }

  Widget _buildConversationList() {
    final conversations = _conversations;
    if (conversations.isEmpty) return const Center(child: Text('No history'));
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: conversations.length,
        itemBuilder: (context, index) {
          final conversation = conversations[index];
          final latest = conversation['latest'] as Map<String, dynamic>;
          final sentByMe = latest['sender'] == _myEmail;
          final preview = (latest['text'] ?? '').toString();
          final timestamp = _formatTime(latest['time']);
          final name =
              (conversation['name'] ?? conversation['email']).toString();
          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: ListTile(
              leading: ProfileAvatar(
                image: conversation['profile_pic']?.toString(),
                name: name,
              ),
              title: Text(name),
              subtitle: Text(
                '${sentByMe ? "You: " : ""}$preview${timestamp.isEmpty ? "" : " • $timestamp"}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => _openConversation(conversation),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMessageList() {
    final messages = _selectedMessages;
    if (messages.isEmpty) {
      return const Center(child: Text('No messages with this person'));
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: messages.length,
        itemBuilder: (context, index) {
          final message = messages[index];
          final sentByMe = message['sender'] == _myEmail;
          final participants = _participantsFor(message);
          final sender = participants.firstWhere(
            (person) => person['email'] == message['sender'],
            orElse: () => {'name': message['sender']},
          );
          final senderName = (sender['name'] ?? message['sender']).toString();
          final timestamp = _formatTime(message['time']);
          final messageId = message['id'] as int;
          final color = sentByMe
              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.14)
              : Theme.of(context).colorScheme.surfaceContainerHighest;

          return Align(
            alignment: sentByMe ? Alignment.centerRight : Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.82,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!sentByMe)
                    IconButton(
                      tooltip: 'Delete message',
                      icon: const Icon(Icons.delete_outline,
                          color: Colors.redAccent),
                      onPressed: () => _delete(messageId),
                    ),
                  Flexible(
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 5),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (participants.length > 2)
                            Text(
                              sentByMe ? 'You' : senderName,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          Text((message['text'] ?? '').toString()),
                          if (timestamp.isNotEmpty)
                            Text(
                              timestamp,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (sentByMe)
                    IconButton(
                      tooltip: 'Delete message',
                      icon: const Icon(Icons.delete_outline,
                          color: Colors.redAccent),
                      onPressed: () => _delete(messageId),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedPeer = _selectedPeer;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: selectedPeer == null,
        leading: selectedPeer == null
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Recent conversations',
                onPressed: () => setState(() => _selectedPeer = null),
              ),
        title: selectedPeer == null
            ? const Text('Recent conversations')
            : Row(
                children: [
                  ProfileAvatar(
                    image: selectedPeer['profile_pic']?.toString(),
                    name: (selectedPeer['name'] ?? '').toString(),
                    radius: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      (selectedPeer['name'] ?? selectedPeer['email'])
                          .toString(),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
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
              : selectedPeer == null
                  ? _buildConversationList()
                  : _buildMessageList(),
    );
  }
}
