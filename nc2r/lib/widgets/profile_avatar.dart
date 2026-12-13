import 'package:flutter/material.dart';

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.name, this.url});

  final String name;
  final String? url;

  @override
  Widget build(BuildContext context) {
    final fallback = Text(
      name.isEmpty ? '?' : name.characters.first.toUpperCase(),
    );
    final imageUrl = url;
    return CircleAvatar(
      child: imageUrl == null
          ? fallback
          : ClipOval(
              child: Image.network(
                imageUrl,
                width: 40,
                height: 40,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Center(child: fallback),
              ),
            ),
    );
  }
}
