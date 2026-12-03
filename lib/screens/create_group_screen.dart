
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../services/user_service.dart';
import '../services/chat_service.dart';

/// Shared UserService instance for group member search.
final createGroupUserServiceProvider = Provider<UserService>((ref) {
  return UserService();
});

/// Real-time user search for selecting group members.
final createGroupUsersProvider = StreamProvider.family<
    QuerySnapshot<Map<String, dynamic>>, String>((ref, searchText) {
  final userService = ref.watch(createGroupUserServiceProvider);
  return userService.searchUsers(searchText);
});

class CreateGroupScreen extends ConsumerStatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  ConsumerState<CreateGroupScreen> createState() =>
      _CreateGroupScreenState();
}

class _CreateGroupScreenState
    extends ConsumerState<CreateGroupScreen> {
  final TextEditingController _nameController =
      TextEditingController();

  final TextEditingController _searchController =
      TextEditingController();

  final Set<String> _selectedUsers = {};

  String _searchText = '';
  bool _creating = false;

  @override
  void dispose() {
    _nameController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _createGroup() async {
    final groupName = _nameController.text.trim();

    if (groupName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a group name.'),
        ),
      );
      return;
    }

    if (_selectedUsers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select at least one member.'),
        ),
      );
      return;
    }

    setState(() {
      _creating = true;
    });

    try {
      final chatService = ref.read(chatServiceProvider);

      final chatId = await chatService.createGroupChat(
        groupName: groupName,
        memberIds: _selectedUsers.toList(),
      );

      if (!mounted) return;

      Navigator.pop(context, chatId);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Group creation failed: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _creating = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId =
        FirebaseAuth.instance.currentUser?.uid;

    // Riverpod watches the real-time users search stream.
    final usersAsync =
        ref.watch(createGroupUsersProvider(_searchText));

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Create Group',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _nameController,
              decoration: InputDecoration(
                labelText: 'Group Name',
                hintText: 'Enter group name',
                prefixIcon: const Icon(Icons.group),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
            ),
            child: TextField(
              controller: _searchController,
              onChanged: (value) {
                setState(() {
                  _searchText = value.trim();
                });
              },
              decoration: InputDecoration(
                hintText: 'Search members...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchText.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {
                            _searchText = '';
                          });
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Text(
                  'Select Members',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                Text(
                  '${_selectedUsers.length} selected',
                  style: const TextStyle(
                    color: Colors.blue,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: usersAsync.when(
              loading: () {
                return const Center(
                  child: CircularProgressIndicator(),
                );
              },
              error: (error, stackTrace) {
                return const Center(
                  child: Text('Unable to load users.'),
                );
              },
              data: (snapshot) {
                final users = snapshot.docs;

                final otherUsers = users
                    .where((doc) => doc.id != currentUserId)
                    .toList();

                if (otherUsers.isEmpty) {
                  return const Center(
                    child: Text('No users found.'),
                  );
                }

                return ListView.builder(
                  itemCount: otherUsers.length,
                  itemBuilder: (context, index) {
                    final userDoc = otherUsers[index];
                    final data = userDoc.data();

                    final name =
                        data['name']?.toString() ?? 'Unknown User';

                    final email =
                        data['email']?.toString() ?? '';

                    final selected =
                        _selectedUsers.contains(userDoc.id);

                    return CheckboxListTile(
                      value: selected,
                      onChanged: (value) {
                        setState(() {
                          if (value == true) {
                            _selectedUsers.add(userDoc.id);
                          } else {
                            _selectedUsers.remove(userDoc.id);
                          }
                        });
                      },
                      secondary: CircleAvatar(
                        backgroundColor: Colors.blue.shade100,
                        child: Text(
                          name.isNotEmpty
                              ? name[0].toUpperCase()
                              : '?',
                          style: const TextStyle(
                            color: Colors.blue,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      title: Text(name),
                      subtitle: Text(email),
                      activeColor: Colors.blue,
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _creating ? null : _createGroup,
                  icon: _creating
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.group_add),
                  label: Text(
                    _creating
                        ? 'Creating Group...'
                        : 'Create Group',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      vertical: 15,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
