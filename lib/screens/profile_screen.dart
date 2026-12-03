
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';

import '../services/user_service.dart';
import '../services/cloudinary_service.dart';

/// Real-time public profile using Riverpod.
final profileDataProvider =
    StreamProvider.family<DocumentSnapshot<Map<String, dynamic>>, String>(
  (ref, uid) {
    return FirebaseFirestore.instance
        .collection('publicProfiles')
        .doc(uid)
        .snapshots();
  },
);

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final CloudinaryService _cloudinaryService = CloudinaryService();
  final ImagePicker _imagePicker = ImagePicker();

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _statusController = TextEditingController();

  final String? _uid = FirebaseAuth.instance.currentUser?.uid;

  bool _isEditing = false;
  bool _isSaving = false;
  bool _isUploadingPhoto = false;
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
    _statusController.text =
        data['status']?.toString() ?? 'Hey there! I am using ChatterBox.';

    _controllersLoaded = true;
  }

  Future<void> _changeProfilePicture() async {
    if (_uid == null || _isUploadingPhoto) return;

    try {
      final XFile? selectedImage = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 70,
        maxWidth: 1200,
      );

      if (selectedImage == null) return;

      if (!mounted) return;
      setState(() {
        _isUploadingPhoto = true;
      });

      final imageBytes = await selectedImage.readAsBytes();

      final photoUrl = await _cloudinaryService.uploadImage(
        imageBytes: imageBytes,
        fileName: selectedImage.name,
      );

      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        throw Exception('User is not logged in.');
      }

      await user.updatePhotoURL(photoUrl);

      final userService = ref.read(userServiceProvider);
      await userService.updateProfilePhoto(_uid, photoUrl);

      if (!mounted) return;
      _showMessage('Profile picture updated successfully.');
    } catch (e) {
      _showMessage('Profile picture upload failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isUploadingPhoto = false;
        });
      }
    }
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
      if (user == null || user.uid != _uid) {
        throw Exception('User is not logged in.');
      }

      final userService = ref.read(userServiceProvider);

      // Update Firebase Authentication display name.
      await user.updateDisplayName(name);

      // Update name and status in public profile using the new service method.
      await userService.updateProfileDetails(
        _uid,
        name: name,
        status: status,
      );

      if (!mounted) return;

      setState(() {
        _isEditing = false;
        _controllersLoaded = true;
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

    final profileAsync = ref.watch(profileDataProvider(_uid));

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
      body: profileAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(),
        ),
        error: (error, stackTrace) => const Center(
          child: Text('Unable to load profile.'),
        ),
        data: (snapshot) {
          if (!snapshot.exists) {
            return const Center(
              child: Text('Profile not found.'),
            );
          }

          final data = snapshot.data()!;
          _loadControllers(data);

          final name = data['name']?.toString() ?? 'User';
          final email = FirebaseAuth.instance.currentUser?.email ?? '';
          final isOnline = data['isOnline'] == true;
          final photoUrl = data['photoUrl']?.toString() ?? '';

          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const SizedBox(height: 20),

              Center(
                child: Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    CircleAvatar(
                      radius: 58,
                      backgroundColor: Colors.blue.shade100,
                      backgroundImage:
                          photoUrl.isNotEmpty ? NetworkImage(photoUrl) : null,
                      child: photoUrl.isEmpty
                          ? const Icon(
                              Icons.person,
                              size: 60,
                              color: Colors.blue,
                            )
                          : null,
                    ),
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: CircleAvatar(
                        radius: 19,
                        backgroundColor: Colors.blue,
                        child: _isUploadingPhoto
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : IconButton(
                                padding: EdgeInsets.zero,
                                icon: const Icon(
                                  Icons.camera_alt,
                                  color: Colors.white,
                                  size: 19,
                                ),
                                onPressed: _changeProfilePicture,
                                tooltip: 'Change Profile Picture',
                              ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 10),

              Center(
                child: TextButton.icon(
                  onPressed:
                      _isUploadingPhoto ? null : _changeProfilePicture,
                  icon: const Icon(Icons.photo_camera),
                  label: Text(
                    _isUploadingPhoto
                        ? 'Uploading Picture...'
                        : 'Change Profile Picture',
                  ),
                ),
              ),

              const SizedBox(height: 10),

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
                    data['status']?.toString() ?? 'No status available.',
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
