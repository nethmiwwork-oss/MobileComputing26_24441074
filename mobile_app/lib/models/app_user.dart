enum UserRole {
  student,
  lecturer;

  static UserRole parse(Object? value) =>
      value == 'lecturer' ? UserRole.lecturer : UserRole.student;
}

/// Users (user_id, name, email, role)
class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
  });

  factory AppUser.fromMap(Map<String, Object?> map) => AppUser(
    id: map['user_id']! as String,
    name: map['name']! as String,
    email: map['email']! as String,
    role: UserRole.parse(map['role']),
  );

  final String id;
  final String name;
  final String email;
  final UserRole role;

  Map<String, Object?> toMap() => {
    'user_id': id,
    'name': name,
    'email': email,
    'role': role.name,
  };
}
