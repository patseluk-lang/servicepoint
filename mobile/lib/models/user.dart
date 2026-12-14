class User {
  const User({required this.id, required this.email, required this.fullName, required this.role});

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'] as String,
      email: json['email'] as String,
      fullName: json['fullName'] as String,
      role: json['role'] as String,
    );
  }

  final String id;
  final String email;
  final String fullName;
  final String role;

  bool get isTechnician => role == 'TECHNICIAN';
}
