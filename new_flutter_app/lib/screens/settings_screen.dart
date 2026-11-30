import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _ttsEnabled = true;
  bool _notificationsEnabled = true;
  bool _isDarkMode = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _ttsEnabled = prefs.getBool('tts_enabled') ?? true;
      _notificationsEnabled = prefs.getBool('notif_enabled') ?? true;
      _isDarkMode = prefs.getBool('dark_mode') ?? true;
    });
  }

  Future<void> _saveSetting(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0F19),
      appBar: AppBar(title: const Text('Settings'), backgroundColor: Colors.transparent),
      body: ListView(
        children: [
          SwitchListTile(
            title: const Text('Dark Mode', style: TextStyle(color: Colors.white)),
            subtitle: const Text('Toggle app theme', style: TextStyle(color: Colors.white54)),
            value: _isDarkMode,
            activeColor: const Color(0xFF06B6D4),
            onChanged: (val) {
              _isDarkMode = val;
              _saveSetting('dark_mode', val);
              // Note: To apply globally, use a ThemeProvider (Provider package) in main.dart
            },
          ),
          SwitchListTile(
            title: const Text('Voice Output (TTS)', style: TextStyle(color: Colors.white)),
            subtitle: const Text('Speak incoming messages aloud', style: TextStyle(color: Colors.white54)),
            value: _ttsEnabled,
            activeColor: const Color(0xFF06B6D4),
            onChanged: (val) { _ttsEnabled = val; _saveSetting('tts_enabled', val); },
          ),
          SwitchListTile(
            title: const Text('Push Notifications', style: TextStyle(color: Colors.white)),
            subtitle: const Text('Alerts for new messages and calls', style: TextStyle(color: Colors.white54)),
            value: _notificationsEnabled,
            activeColor: const Color(0xFF06B6D4),
            onChanged: (val) { _notificationsEnabled = val; _saveSetting('notif_enabled', val); },
          ),
          const Divider(color: Colors.white24),
          const ListTile(
            title: Text('App Version', style: TextStyle(color: Colors.white)),
            subtitle: Text('v1.0.0 (Handy Talk)', style: TextStyle(color: Colors.white54)),
          ),
          const ListTile(
            title: Text('Developed By', style: TextStyle(color: Colors.white)),
            subtitle: Text('Team Sign Nexus', style: TextStyle(color: Colors.white54)),
          )
        ],
      ),
    );
  }
}