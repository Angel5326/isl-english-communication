import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/profile_avatar.dart';

class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});
  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _nameController = TextEditingController();
  final _picController = TextEditingController();
  String? _email;
  String? _token;
  String? _selectedProfilePic;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('token');
    if (_token == null) return;

    try {
      final res = await http.get(
        Uri.parse('https://handy-talk.onrender.com/api/user/profile'),
        headers: {'Authorization': 'Bearer $_token'},
      );
      if (res.statusCode != 200) {
        throw Exception('Could not load profile (${res.statusCode})');
      }
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _nameController.text = data['name'] ?? '';
        _email = data['email'];
        final profilePic = data['profile_pic'] as String?;
        if (profilePic?.startsWith('data:') == true) {
          _selectedProfilePic = profilePic;
          _picController.clear();
        } else {
          _picController.text = profilePic ?? '';
        }
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load profile: $error')),
        );
      }
    }
  }

  Future<void> _pickProfilePicture() async {
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 75,
      );
      if (image == null) return;
      final bytes = await image.readAsBytes();
      if (bytes.isEmpty) throw Exception('The selected image is empty');
      final mimeType = image.mimeType?.startsWith('image/') == true
          ? image.mimeType!
          : 'image/jpeg';
      if (mounted) {
        setState(() {
          _selectedProfilePic = 'data:$mimeType;base64,${base64Encode(bytes)}';
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not select profile photo: $error')),
        );
      }
    }
  }

  Future<void> _updateProfile() async {
    if (_token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Please log in again to update your profile.')),
      );
      return;
    }
    setState(() => _isLoading = true);
    try {
      final profilePic = _selectedProfilePic ?? _picController.text.trim();
      final res = await http.put(
        Uri.parse('https://handy-talk.onrender.com/api/user/profile'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $_token'
        },
        body: jsonEncode(
            {'name': _nameController.text.trim(), 'profile_pic': profilePic}),
      );
      if (res.statusCode == 200) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('name', _nameController.text.trim());
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Profile updated!'),
              backgroundColor: Colors.green));
        }
      } else {
        final body = jsonDecode(res.body);
        throw Exception(
            body['detail'] ?? 'Profile update failed (${res.statusCode})');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _picController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(title: const Text('My Account')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          child: Column(
            children: [
              ProfileAvatar(
                radius: 50,
                name: _nameController.text,
                image: _selectedProfilePic ?? _picController.text,
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _isLoading ? null : _pickProfilePicture,
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Choose profile photo'),
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _nameController,
                style: TextStyle(color: foreground),
                decoration: const InputDecoration(
                    labelText: 'Full Name', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _picController,
                style: TextStyle(color: foreground),
                decoration: const InputDecoration(
                    labelText: 'Or paste a profile picture URL',
                    border: OutlineInputBorder()),
                onChanged: (val) => setState(() => _selectedProfilePic = null),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: TextEditingController(text: _email),
                enabled: false,
                style: TextStyle(color: foreground.withOpacity(0.6)),
                decoration: const InputDecoration(
                    labelText: 'Email (Cannot be changed)',
                    border: OutlineInputBorder()),
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _updateProfile,
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF6366F1),
                      foregroundColor: Colors.white),
                  child: _isLoading
                      ? const CircularProgressIndicator(color: Colors.white)
                      : const Text('Save Changes'),
                ),
              )
            ],
          ),
        ),
      ),
    );
  }
}
