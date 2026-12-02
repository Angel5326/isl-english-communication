import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'chat_dashboard.dart';
import 'login_screen.dart';
import 'account_screen.dart';
import 'notifications_screen.dart';
import 'settings_screen.dart';
import 'history_screen.dart';
import '../widgets/profile_avatar.dart';

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});
  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  List<dynamic> _contacts = [];
  String? _token;
  Timer? _contactsRefreshTimer;
  final Set<int> _knownNotificationIds = {};
  int _unreadNotifications = 0;
  bool _notificationsLoaded = false;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadContacts();
    _loadNotificationCount();
    _contactsRefreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      _loadContacts();
      _loadNotificationCount();
    });
  }

  @override
  void dispose() {
    _contactsRefreshTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  List<dynamic> get _filteredContacts {
    if (_searchQuery.isEmpty) return _contacts;
    return _contacts.where((c) {
      final name = (c['name'] ?? '').toString().toLowerCase();
      final email = (c['email'] ?? '').toString().toLowerCase();
      return name.contains(_searchQuery.toLowerCase()) ||
          email.contains(_searchQuery.toLowerCase());
    }).toList();
  }

  Future<void> _loadContacts() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('token');
    if (_token == null) return;

    try {
      final response = await http.get(
        Uri.parse('https://handy-talk.onrender.com/api/contacts'),
        headers: {'Authorization': 'Bearer $_token'},
      );
      if (response.statusCode == 200 && mounted) {
        setState(() => _contacts = jsonDecode(response.body));
      } else if (response.statusCode != 200) {
        debugPrint('Failed to refresh contacts: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint('Failed to refresh contacts: $e');
    }
  }

  Future<void> _logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    await prefs.remove('email');
    await prefs.remove('name');
    if (mounted)
      Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false);
  }

  Future<void> _loadNotificationCount() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    if (token == null) return;
    try {
      final response = await http.get(
        Uri.parse('https://handy-talk.onrender.com/api/notifications'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) {
        debugPrint('Failed to check call invitations: ${response.statusCode}');
        return;
      }
      final items = jsonDecode(response.body) as List<dynamic>;
      final unread = items.where((item) => item['is_read'] != true).toList();
      final ids = unread.map<int>((item) => item['id'] as int).toSet();
      final incoming = _notificationsLoaded &&
          ids.difference(_knownNotificationIds).isNotEmpty;
      if (mounted) {
        setState(() {
          _knownNotificationIds
            ..clear()
            ..addAll(ids);
          _unreadNotifications = unread.length;
          _notificationsLoaded = true;
        });
        if (incoming) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('You have a new call invitation.')),
          );
        }
      }
    } catch (error) {
      debugPrint('Failed to check call invitations: $error');
    }
  }

  Future<void> _addContactDialog() async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Contact'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Name')),
            TextField(
                controller: emailCtrl,
                decoration: const InputDecoration(labelText: 'Email')),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                final email = emailCtrl.text.trim();
                if (name.isEmpty ||
                    !RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$')
                        .hasMatch(email)) return;

                final res = await http.post(
                  Uri.parse('https://handy-talk.onrender.com/api/contacts/add'),
                  headers: {
                    'Content-Type': 'application/json',
                    'Authorization': 'Bearer $_token'
                  },
                  body: jsonEncode(
                      {'contact_name': name, 'contact_email': email}),
                );
                if (res.statusCode == 200) {
                  Navigator.pop(ctx);
                  _loadContacts();
                }
              },
              child: const Text('Add')),
        ],
      ),
    );
  }

  Future<void> _deleteContact(String email) async {
    bool confirm = await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Delete Contact'),
              content: Text('Remove $email?'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel')),
                TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Delete',
                        style: TextStyle(color: Colors.red))),
              ],
            ));
    if (confirm != true) return;

    final encodedEmail = Uri.encodeComponent(email);
    await http.delete(
        Uri.parse('https://handy-talk.onrender.com/api/contacts/$encodedEmail'),
        headers: {'Authorization': 'Bearer $_token'});
    _loadContacts();
  }

  Future<void> _inviteContact(String email) async {
    try {
      final response = await http.post(
        Uri.https('handy-talk.onrender.com', '/api/session/invite',
            {'contact_email': email}),
        headers: {'Authorization': 'Bearer $_token'},
      );
      if (response.statusCode != 200) {
        final error = jsonDecode(response.body);
        throw Exception(error['detail'] ?? 'Could not invite this contact');
      }
      final data = jsonDecode(response.body);
      final generatedCode = data['session_id'].toString();
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Call invitation sent'),
          content: Text(
            'Your contact will see this call in Notifications.\n\nSession code: $generatedCode',
            style: const TextStyle(fontSize: 18),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => ChatDashboard(
                          initialSessionId: generatedCode,
                          partnerEmail: email)),
                );
              },
              child: const Text('Enter Session'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _startGroupSession() async {
    final selectedEmails = <String>{};
    final invitees = await showDialog<Set<String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Start a group session'),
          content: _contacts.length < 2
              ? const Text(
                  'Add at least two contacts before starting a group session.')
              : SizedBox(
                  width: double.maxFinite,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 420),
                    child: ListView(
                      shrinkWrap: true,
                      children: _contacts.map((contact) {
                        final email = (contact['email'] ?? '').toString();
                        final name = (contact['name'] ?? email).toString();
                        return CheckboxListTile(
                          value: selectedEmails.contains(email),
                          onChanged: (selected) => setDialogState(() {
                            if (selected == true) {
                              selectedEmails.add(email);
                            } else {
                              selectedEmails.remove(email);
                            }
                          }),
                          secondary: ProfileAvatar(
                            image: contact['profile_pic']?.toString(),
                            name: name,
                            radius: 20,
                          ),
                          title: Text(name),
                          subtitle: Text(email),
                        );
                      }).toList(),
                    ),
                  ),
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: selectedEmails.length < 2
                  ? null
                  : () => Navigator.pop(
                      dialogContext, Set<String>.from(selectedEmails)),
              child: const Text('Invite selected'),
            ),
          ],
        ),
      ),
    );
    if (invitees == null || invitees.isEmpty || _token == null) return;

    try {
      final response = await http.post(
        Uri.parse('https://handy-talk.onrender.com/api/session/group-invite'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $_token',
        },
        body: jsonEncode({'contact_emails': invitees.toList()}),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode != 200) {
        throw Exception(data['detail'] ?? 'Could not start group session');
      }

      final sessionId = data['session_id'].toString();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Group invitations sent'),
          content: Text(
            'Your contacts can join from Notifications.\n\nSession code: $sessionId',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ChatDashboard(initialSessionId: sessionId),
                  ),
                );
              },
              child: const Text('Enter session'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foreground = isDark ? Colors.white : const Color(0xFF1F2937);
    final secondaryForeground =
        isDark ? Colors.white54 : const Color(0xFF6B7280);
    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0B0F19) : const Color(0xFFF5F7FB),
      appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: Text('My Contacts', style: TextStyle(color: foreground)),
          actions: [
            IconButton(
                icon: Icon(Icons.history, color: foreground),
                tooltip: 'History',
                onPressed: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const HistoryScreen()))),
            IconButton(
                icon: Icon(Icons.group_add, color: foreground),
                tooltip: 'Start group session',
                onPressed: _startGroupSession),
            IconButton(
                icon: Icon(Icons.person_add_alt_1, color: foreground),
                tooltip: 'Add contact',
                onPressed: _addContactDialog),
            IconButton(
              tooltip: 'Notifications',
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const NotificationsScreen())),
              icon: Badge(
                isLabelVisible: _unreadNotifications > 0,
                label: Text('$_unreadNotifications'),
                child: Icon(Icons.notifications_active_outlined,
                    color: foreground),
              ),
            ),
            IconButton(
                icon:
                    const Icon(Icons.account_circle, color: Colors.blueAccent),
                tooltip: 'Account',
                onPressed: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const AccountScreen()))),
            IconButton(
                icon: Icon(Icons.settings, color: foreground),
                tooltip: 'Settings',
                onPressed: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const SettingsScreen()))),
            IconButton(
                icon: const Icon(Icons.logout, color: Colors.redAccent),
                tooltip: 'Logout',
                onPressed: _logout),
          ]),
      body: Column(
        children: [
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
            child: TextField(
              controller: _searchController,
              style: TextStyle(color: foreground),
              onChanged: (value) => setState(() => _searchQuery = value),
              decoration: InputDecoration(
                hintText: 'Search by name or email...',
                hintStyle: TextStyle(color: secondaryForeground),
                prefixIcon: Icon(Icons.search, color: secondaryForeground),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear, color: secondaryForeground),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        })
                    : null,
                filled: true,
                fillColor:
                    isDark ? Colors.white.withOpacity(0.05) : Colors.white,
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(30),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(
            child: _filteredContacts.isEmpty
                ? Center(
                    child: Text(
                        _searchQuery.isEmpty
                            ? 'No contacts yet. Click + to add.'
                            : 'No contacts found',
                        style: TextStyle(color: secondaryForeground)))
                : ListView.builder(
                    itemCount: _filteredContacts.length,
                    itemBuilder: (ctx, i) {
                      final c = _filteredContacts[i];
                      return Card(
                        color: isDark
                            ? Colors.white.withOpacity(0.05)
                            : Colors.white,
                        margin: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 8),
                        child: ListTile(
                          leading: ProfileAvatar(
                            image: c['profile_pic']?.toString(),
                            name: (c['name'] ?? '?').toString(),
                          ),
                          title: Text(c['name'] ?? '',
                              style: TextStyle(
                                  color: foreground,
                                  fontWeight: FontWeight.bold)),
                          subtitle: Text(c['email'] ?? '',
                              style: TextStyle(color: secondaryForeground)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ElevatedButton(
                                onPressed: () => _inviteContact(c['email']),
                                style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF06B6D4),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12),
                                    minimumSize: const Size(60, 36)),
                                child: const Text('Connect'),
                              ),
                              IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      color: Colors.redAccent),
                                  onPressed: () => _deleteContact(c['email'])),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => const ChatDashboard())),
        backgroundColor: const Color(0xFF6366F1),
        icon: const Icon(Icons.link, color: Colors.white),
        label: const Text('Group / Manual Session',
            style: TextStyle(color: Colors.white)),
      ),
    );
  }
}
