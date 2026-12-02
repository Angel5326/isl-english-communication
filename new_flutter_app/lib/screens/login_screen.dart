import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'register_screen.dart';
import 'contacts_screen.dart';
import 'forgot_password_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _nameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false, _obscurePassword = true;
  List<String> _savedNames = [];
  bool _rememberName = false;

  @override
  void initState() {
    super.initState();
    _loadSavedNames();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedNames() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _savedNames = prefs.getStringList('saved_names') ?? [];
      _rememberName = _savedNames.contains(prefs.getString('saved_login_name'));
    });
  }

  Future<void> _login() async {
    setState(() => _isLoading = true);
    try {
      final response = await http.post(
        Uri.parse('https://handy-talk.onrender.com/api/login'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {'username': _nameController.text.trim(), 'password': _passwordController.text},
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final prefs = await SharedPreferences.getInstance();
        final name = _nameController.text.trim();
        if (_rememberName) {
          _savedNames = {..._savedNames, name}.toList();
          await prefs.setStringList('saved_names', _savedNames);
          await prefs.setString('saved_login_name', name);
        } else {
          _savedNames.remove(name);
          await prefs.setStringList('saved_names', _savedNames);
          await prefs.remove('saved_login_name');
        }
        await prefs.setString('token', data['access_token']);
        await prefs.setString('email', data['email']);
        await prefs.setString('name', data['name']);
        TextInput.finishAutofillContext(shouldSave: true);

        if (mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const ContactsScreen()));
      } else {
        final error = jsonDecode(response.body);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error['detail'] ?? 'Login failed')));
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: AutofillGroup(child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: Column(children: [
        Image.asset('assets/images/logo.png', width: 150),
        const SizedBox(height: 32),
        
        Autocomplete<String>(
          optionsBuilder: (TextEditingValue textEditingValue) {
            if (textEditingValue.text.isEmpty) return const Iterable<String>.empty();
            return _savedNames.where((name) => name.toLowerCase().contains(textEditingValue.text.toLowerCase()));
          },
          onSelected: (String selection) { _nameController.text = selection; },
          fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
            return TextField(
              controller: controller,
              focusNode: focusNode,
              autofillHints: const [AutofillHints.username],
              onChanged: (value) => _nameController.text = value,
              onSubmitted: (_) => onFieldSubmitted(),
              style: TextStyle(color: foreground),
              decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder(), prefixIcon: Icon(Icons.person)),
            );
          },
        ),
        const SizedBox(height: 16),
        
        TextField(
          controller: _passwordController,
          obscureText: _obscurePassword,
          autofillHints: const [AutofillHints.password],
          style: TextStyle(color: foreground),
          decoration: InputDecoration(labelText: 'Password', border: const OutlineInputBorder(), prefixIcon: const Icon(Icons.lock), suffixIcon: IconButton(icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility), onPressed: () => setState(() => _obscurePassword = !_obscurePassword))),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Save name on this device', style: TextStyle(color: foreground.withOpacity(0.8))),
          value: _rememberName,
          onChanged: (value) => setState(() => _rememberName = value ?? false),
          controlAffinity: ListTileControlAffinity.leading,
        ),
        Align(alignment: Alignment.centerRight, child: TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ForgotPasswordScreen())), child: const Text('Forgot Password?', style: TextStyle(color: Colors.blueAccent)))),
        
        const SizedBox(height: 8),
        SizedBox(width: double.infinity, height: 50, child: ElevatedButton(onPressed: _isLoading ? null : _login, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF6366F1), foregroundColor: Colors.white), child: _isLoading ? const CircularProgressIndicator(color: Colors.white) : const Text('Log In', style: TextStyle(fontSize: 16)))),
        TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RegisterScreen())), child: const Text('Create an Account', style: TextStyle(color: Colors.blueAccent))),
      ])))),
    );
  }
}