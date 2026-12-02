import 'dart:convert';

import 'package:flutter/material.dart';

class ProfileAvatar extends StatelessWidget {
  final String? image;
  final String name;
  final double radius;
  final Color backgroundColor;

  const ProfileAvatar({
    super.key,
    required this.image,
    required this.name,
    this.radius = 24,
    this.backgroundColor = const Color(0xFF6366F1),
  });

  ImageProvider<Object>? _imageProvider() {
    final value = image?.trim();
    if (value == null || value.isEmpty) return null;

    if (value.startsWith('data:')) {
      final separator = value.indexOf(',');
      if (separator < 0) return null;
      try {
        return MemoryImage(base64Decode(value.substring(separator + 1)));
      } on FormatException {
        return null;
      }
    }

    final uri = Uri.tryParse(value);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    return NetworkImage(value);
  }

  Widget _initial() {
    final trimmedName = name.trim();
    return Text(
      trimmedName.isEmpty ? '?' : trimmedName.substring(0, 1).toUpperCase(),
      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = _imageProvider();
    return CircleAvatar(
      radius: radius,
      backgroundColor: backgroundColor,
      child: provider == null
          ? _initial()
          : ClipOval(
              child: Image(
                image: provider,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    Center(child: _initial()),
              ),
            ),
    );
  }
}
