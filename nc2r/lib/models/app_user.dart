class AppUser {
  final int id;
  final String name;
  final String email;
  final String role;
  final String? certificateUrl;
  final String? avatarUrl;
  final String? bio;
  final String? phone;
  final String? location;

  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.certificateUrl,
    this.avatarUrl,
    this.bio,
    this.phone,
    this.location,
  });

  bool get isAdmin => role == 'admin';
  bool get isViewer => role == 'viewer';

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: json['id'] as int,
      name: json['name'] as String,
      email: json['email'] as String,
      role: json['role'] as String? ?? 'user',
      certificateUrl: json['certificate_url'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      bio: json['bio'] as String?,
      phone: json['phone'] as String?,
      location: json['location'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'role': role,
    'certificate_url': certificateUrl,
    'avatar_url': avatarUrl,
    'bio': bio,
    'phone': phone,
    'location': location,
  };

  AppUser copyWith({String? certificateUrl}) {
    return AppUser(
      id: id,
      name: name,
      email: email,
      role: role,
      certificateUrl: certificateUrl ?? this.certificateUrl,
      avatarUrl: avatarUrl,
      bio: bio,
      phone: phone,
      location: location,
    );
  }
}
