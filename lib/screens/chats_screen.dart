
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../services/chat_service.dart';
import 'chat_screen.dart';
import 'create_group_screen.dart';

/// Real-time public profile provider.
/// Profile name, photo and online status update automatically.
final publicProfileProvider = StreamProvider.family<
    DocumentSnapshot<Map<String, dynamic>>, String>((ref, userId) {
  return FirebaseFirestore.instance
      .collection('publicProfiles')
      .doc(userId)
      .snapshots();
});

class ChatsScreen extends ConsumerWidget {
  const ChatsScreen({super.key});

  Future<void> _openGroupCreator(BuildContext context) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const CreateGroupScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUserId = FirebaseAuth.instance.currentUser?.uid;

    if (currentUserId == null) {
      return const Center(
        child: Text('Please login first.'),
      );
    }

    // Riverpod watches the real-time chats stream.
    final chatsAsync = ref.watch(userChatsProvider);

    // Use the shared ChatService provider.
    final chatService = ref.watch(chatServiceProvider);

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openGroupCreator(context),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.group_add),
        label: const Text('New Group'),
      ),
      body: chatsAsync.when(
        loading: () {
          return const Center(
            child: CircularProgressIndicator(),
          );
        },
        error: (error, stackTrace) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'Unable to load chats:\n$error',
                textAlign: TextAlign.center,
              ),
            ),
          );
        },
        data: (snapshot) {
          final chats =
              List<QueryDocumentSnapshot<Map<String, dynamic>>>.of(
            snapshot.docs,
          );

          chats.sort((a, b) {
            final aTime = a.data()['lastMessageAt'];
            final bTime = b.data()['lastMessageAt'];

            final aMillis = aTime is Timestamp
                ? aTime.millisecondsSinceEpoch
                : 0;

            final bMillis = bTime is Timestamp
                ? bTime.millisecondsSinceEpoch
                : 0;

            return bMillis.compareTo(aMillis);
          });

          if (chats.isEmpty) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.chat_bubble_outline,
                    size: 65,
                    color: Colors.grey,
                  ),
                  SizedBox(height: 12),
                  Text(
                    'No conversations yet.',
                    style: TextStyle(fontSize: 16),
                  ),
                  SizedBox(height: 5),
                  Text(
                    'Open Users or create a new group.',
                    style: TextStyle(color: Colors.grey),
                  ),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 90),
            itemCount: chats.length,
            itemBuilder: (context, index) {
              final chatDoc = chats[index];
              final chatData = chatDoc.data();

              final members = List<String>.from(
                chatData['members'] ?? [],
              );

              if (!members.contains(currentUserId)) {
                return const SizedBox.shrink();
              }

              final isGroup = chatData['type'] == 'group';

              final otherMembers = members
                  .where((id) => id != currentUserId)
                  .toList();

              if (!isGroup && otherMembers.isEmpty) {
                return const SizedBox.shrink();
              }

              final lastMessage =
                  chatData['lastMessage']?.toString() ?? '';

              final unreadCount = chatService.getUnreadCount(
                chatData,
                currentUserId,
              );

              // GROUP CHAT CARD
              if (isGroup) {
                final groupName =
                    chatData['groupName']?.toString().trim();

                final displayName =
                    groupName == null || groupName.isEmpty
                        ? 'Unnamed Group'
                        : groupName;

                return Card(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Colors.blue.shade100,
                      child: const Icon(
                        Icons.groups,
                        color: Colors.blue,
                      ),
                    ),
                    title: Text(
                      displayName,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      lastMessage.isEmpty
                          ? '${members.length} members'
                          : lastMessage,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: unreadCount > 0
                        ? CircleAvatar(
                            radius: 11,
                            backgroundColor: Colors.blue,
                            child: Text(
                              unreadCount > 99
                                  ? '99+'
                                  : unreadCount.toString(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                              ),
                            ),
                          )
                        : const Icon(
                            Icons.chevron_right,
                            color: Colors.grey,
                          ),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ChatScreen(
                            chatId: chatDoc.id,
                            otherUserId: otherMembers.isNotEmpty
                                ? otherMembers.first
                                : currentUserId,
                            otherUserName: displayName,
                            isGroupChat: true,
                          ),
                        ),
                      );
                    },
                  ),
                );
              }

              // PRIVATE CHAT CARD
              final otherUserId = otherMembers.first;

              // Riverpod real-time public profile stream.
              final profileAsync =
                  ref.watch(publicProfileProvider(otherUserId));

              return profileAsync.when(
                loading: () {
                  return Card(
                    margin: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: const ListTile(
                      leading: CircleAvatar(
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                        ),
                      ),
                      title: Text('Loading profile...'),
                    ),
                  );
                },
                error: (error, stackTrace) {
                  return _buildPrivateChatCard(
                    context: context,
                    chatId: chatDoc.id,
                    otherUserId: otherUserId,
                    userName: 'Unknown User',
                    photoUrl: '',
                    isOnline: false,
                    lastMessage: lastMessage,
                    unreadCount: unreadCount,
                  );
                },
                data: (userSnapshot) {
                  final userData = userSnapshot.data();

                  final rawName =
                      userData?['name']?.toString().trim() ?? '';

                  final userName = rawName.isNotEmpty
                      ? rawName
                      : 'Unknown User';

                  final photoUrl =
                      userData?['photoUrl']?.toString() ?? '';

                  final isOnline =
                      userData?['isOnline'] == true;

                  return _buildPrivateChatCard(
                    context: context,
                    chatId: chatDoc.id,
                    otherUserId: otherUserId,
                    userName: userName,
                    photoUrl: photoUrl,
                    isOnline: isOnline,
                    lastMessage: lastMessage,
                    unreadCount: unreadCount,
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildPrivateChatCard({
    required BuildContext context,
    required String chatId,
    required String otherUserId,
    required String userName,
    required String photoUrl,
    required bool isOnline,
    required String lastMessage,
    required int unreadCount,
  }) {
    final hasPhoto = photoUrl.startsWith('https://');

    return Card(
      margin: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 4,
      ),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Colors.blue.shade100,
          backgroundImage: hasPhoto
              ? NetworkImage(photoUrl)
              : null,
          child: !hasPhoto
              ? Text(
                  userName.isNotEmpty
                      ? userName[0].toUpperCase()
                      : '?',
                  style: const TextStyle(
                    color: Colors.blue,
                    fontWeight: FontWeight.bold,
                  ),
                )
              : null,
        ),
        title: Text(
          userName,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Text(
          lastMessage.isEmpty
              ? 'Start a conversation'
              : lastMessage,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isOnline)
              const Icon(
                Icons.circle,
                color: Colors.green,
                size: 10,
              ),
            if (unreadCount > 0) ...[
              const SizedBox(height: 5),
              CircleAvatar(
                radius: 11,
                backgroundColor: Colors.blue,
                child: Text(
                  unreadCount > 99
                      ? '99+'
                      : unreadCount.toString(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                  ),
                ),
              ),
            ],
          ],
        ),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ChatScreen(
                chatId: chatId,
                otherUserId: otherUserId,
                otherUserName: userName,
                isGroupChat: false,
              ),
            ),
          );
        },
      ),
    );
  }
}
