
import 'package:material_ui/material_ui.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../services/user_service.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final UserService _userService = UserService();

  final TextEditingController _nameController =
      TextEditingController();

  final TextEditingController _statusController =
      TextEditingController();

  final String? _uid = FirebaseAuth.instance.currentUser?.uid;

  bool _isEditing = false;
  bool _isSaving = false;
  bool _controllersLoaded = false;

  @override
  void dispose() {
    _nameController.dispose();
    _statusController.dispose();
    super.dispose();
  }

  void _loadControllers(Map<String, dynamic> data) {
    if (_controllersLoaded) return;

    _nameController.text = data['name']?.toString() ?? '';

    _statusController.text = data['status']?.toString() ??
        'Hey there! I am using ChatterBox.';

    _controllersLoaded = true;
  }

  Future<void> _saveProfile() async {
    if (_uid == null || _isSaving) return;

    final name = _nameController.text.trim();
    final status = _statusController.text.trim();

    if (name.isEmpty) {
      _showMessage('Name cannot be empty.');
      return;
    }

    if (name.length > 50) {
      _showMessage('Name cannot exceed 50 characters.');
      return;
    }

    if (status.length > 100) {
      _showMessage('Status cannot exceed 100 characters.');
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        throw Exception('User is not logged in.');
      }

      await user.updateDisplayName(name);

      await _userService.saveUserProfile(
        user,
        name: name,
      );

      await _userService.updateUserStatus(
        _uid,
        status,
      );

      if (!mounted) return;

      setState(() {
        _isEditing = false;
      });

      _showMessage('Profile updated successfully.');
    } catch (e) {
      _showMessage('Profile update failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String _formatLastSeen(dynamic timestamp) {
    if (timestamp is! Timestamp) {
      return 'Last seen unavailable';
    }

    final date = timestamp.toDate();
    final difference = DateTime.now().difference(date);

    if (difference.inMinutes < 1) {
      return 'Last seen just now';
    }

    if (difference.inHours < 1) {
      return 'Last seen ${difference.inMinutes} minutes ago';
    }

    if (difference.inDays < 1) {
      return 'Last seen ${difference.inHours} hours ago';
    }

    return 'Last seen ${date.day}/${date.month}/${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    if (_uid == null) {
      return const Scaffold(
        body: Center(
          child: Text('Please login first.'),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'My Profile',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
        actions: [
          if (!_isEditing)
            IconButton(
              onPressed: () {
                setState(() {
                  _isEditing = true;
                });
              },
              icon: const Icon(Icons.edit),
              tooltip: 'Edit Profile',
            ),
        ],
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .doc(_uid)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('Unable to load profile.'),
            );
          }

          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          if (!snapshot.data!.exists) {
            return const Center(
              child: Text('Profile not found.'),
            );
          }

          final data = snapshot.data!.data()!;

          _loadControllers(data);

          final name = data['name']?.toString() ?? 'User';
          final email = data['email']?.toString() ?? '';
          final isOnline = data['isOnline'] == true;
          final photoUrl = data['photoUrl']?.toString() ?? '';

          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const SizedBox(height: 20),
              Center(
                child: CircleAvatar(
                  radius: 55,
                  backgroundColor: Colors.blue.shade100,
                  backgroundImage: photoUrl.isNotEmpty
                      ? NetworkImage(photoUrl)
                      : null,
                  child: photoUrl.isEmpty
                      ? const Icon(
                          Icons.person,
                          size: 60,
                          color: Colors.blue,
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 15),
              Center(
                child: Text(
                  name,
                  style: const TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Center(
                child: Text(
                  email,
                  style: const TextStyle(color: Colors.grey),
                ),
              ),
              const SizedBox(height: 18),
              Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.circle,
                      size: 11,
                      color: isOnline ? Colors.green : Colors.grey,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      isOnline
                          ? 'Online'
                          : _formatLastSeen(data['lastSeen']),
                      style: TextStyle(
                        color: isOnline ? Colors.green : Colors.grey,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),
              const Divider(),
              const SizedBox(height: 15),
              if (_isEditing) ...[
                TextField(
                  controller: _nameController,
                  maxLength: 50,
                  decoration: const InputDecoration(
                    labelText: 'Your Name',
                    prefixIcon: Icon(Icons.person),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _statusController,
                  maxLength: 100,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'About / Status',
                    prefixIcon: Icon(Icons.info_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: _isSaving ? null : _saveProfile,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save),
                  label: Text(
                    _isSaving ? 'Saving...' : 'Save Changes',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
                TextButton(
                  onPressed: _isSaving
                      ? null
                      : () {
                          setState(() {
                            _nameController.text = name;
                            _statusController.text =
                                data['status']?.toString() ?? '';
                            _isEditing = false;
                          });
                        },
                  child: const Text('Cancel'),
                ),
              ] else ...[
                const Text(
                  'About',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    data['status']?.toString() ??
                        'No status available.',
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
