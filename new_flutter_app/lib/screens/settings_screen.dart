import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/theme_provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _ttsEnabled = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _ttsEnabled = prefs.getBool('tts_enabled') ?? true;
      });
    }
  }

  Future<void> _saveTts(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('tts_enabled', value);
    if (mounted) setState(() => _ttsEnabled = value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          Consumer<ThemeProvider>(
            builder: (context, themeProvider, _) => SwitchListTile(
              title: const Text('Dark Mode'),
              value: themeProvider.isDarkMode,
              activeThumbColor: const Color(0xFF06B6D4),
              onChanged: themeProvider.setDarkMode,
            ),
          ),
          SwitchListTile(
            title: const Text('Voice Output (TTS)'),
            value: _ttsEnabled,
            activeThumbColor: const Color(0xFF06B6D4),
            onChanged: _saveTts,
          ),
          const Divider(),
          const ListTile(title: Text('App Version'), subtitle: Text('v1.0.0')),
        ],
      ),
    );
  }
}
