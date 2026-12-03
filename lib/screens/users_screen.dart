
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../services/user_service.dart';
import '../services/chat_service.dart';
import 'chat_screen.dart';

/// Real-time users search using the shared UserService provider.
final usersScreenSearchProvider = StreamProvider.family<
    QuerySnapshot<Map<String, dynamic>>, String>((ref, searchText) {
  final userService = ref.watch(userServiceProvider);
  return userService.searchUsers(searchText);
});

class UsersScreen extends ConsumerStatefulWidget {
  const UsersScreen({super.key});

  @override
  ConsumerState<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends ConsumerState<UsersScreen> {
  final TextEditingController _searchController =
      TextEditingController();

  String searchText = '';
  String? openingUserId;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> openChat(String userId, String userName) async {
    if (openingUserId != null || userId.isEmpty) return;

    setState(() {
      openingUserId = userId;
    });

    try {
      final chatService = ref.read(chatServiceProvider);
      final chatId = await chatService.createPrivateChat(userId);

      if (!mounted) return;

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => ChatScreen(
            chatId: chatId,
            otherUserId: userId,
            otherUserName: userName,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Unable to open chat: $e'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          openingUserId = null;
        });
      }
    }
  }

  Widget _buildAvatar(String name, String photoUrl) {
    final validPhoto = photoUrl.startsWith('https://') ||
        photoUrl.startsWith('http://');

    return CircleAvatar(
      radius: 23,
      backgroundColor: Colors.blue.shade100,
      backgroundImage:
          validPhoto ? NetworkImage(photoUrl) : null,
      child: validPhoto
          ? null
          : Text(
              name.isNotEmpty ? name[0].toUpperCase() : '?',
              style: const TextStyle(
                color: Colors.blue,
                fontWeight: FontWeight.bold,
              ),
            ),
    );
  }

  String _formatLastSeen(dynamic timestamp) {
    if (timestamp is! Timestamp) return 'Offline';

    final lastSeen = timestamp.toDate();
    final difference = DateTime.now().difference(lastSeen);

    if (difference.inSeconds < 60) {
      return 'Last seen just now';
    }

    if (difference.inMinutes < 60) {
      return 'Last seen ${difference.inMinutes} min ago';
    }

    if (difference.inHours < 24) {
      return 'Last seen ${difference.inHours} hours ago';
    }

    if (difference.inDays == 1) {
      return 'Last seen yesterday';
    }

    return 'Last seen ${difference.inDays} days ago';
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId =
        FirebaseAuth.instance.currentUser?.uid;

    // Riverpod watches the users search stream.
    final usersAsync =
        ref.watch(usersScreenSearchProvider(searchText));

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'ChatterBox',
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
              controller: _searchController,
              onChanged: (value) {
                setState(() {
                  searchText = value.trim();
                });
              },
              decoration: InputDecoration(
                hintText: 'Search users by name...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: searchText.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();

                          setState(() {
                            searchText = '';
                          });
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 5,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Available Users',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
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
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.people_outline,
                          size: 55,
                          color: Colors.grey.shade400,
                        ),
                        const SizedBox(height: 10),
                        const Text('No users found.'),
                        if (searchText.isNotEmpty)
                          const Text(
                            'Try another name.',
                            style: TextStyle(color: Colors.grey),
                          ),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  itemCount: otherUsers.length,
                  itemBuilder: (context, index) {
                    final userDoc = otherUsers[index];
                    final data = userDoc.data();

                    final rawName =
                        data['name']?.toString().trim() ?? '';

                    final name = rawName.isNotEmpty
                        ? rawName
                        : 'Unknown User';

                    final photoUrl =
                        data['photoUrl']?.toString() ?? '';

                    final isOnline = data['isOnline'] == true;

                    final lastSeen = data['lastSeen'];

                    final isOpening = openingUserId == userDoc.id;

                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      child: ListTile(
                        leading: _buildAvatar(name, photoUrl),
                        title: Text(
                          name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: Row(
                          children: [
                            Icon(
                              Icons.circle,
                              size: 9,
                              color: isOnline
                                  ? Colors.green
                                  : Colors.grey,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                isOnline
                                    ? 'Online'
                                    : _formatLastSeen(lastSeen),
                                style: const TextStyle(fontSize: 12),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        trailing: isOpening
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.chat,
                                color: Colors.blue,
                              ),
                        onTap: openingUserId == null
                            ? () => openChat(userDoc.id, name)
                            : null,
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
