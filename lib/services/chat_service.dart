
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Central ChatService provider.
/// A shared ChatService instance is used across the app.
final chatServiceProvider = Provider<ChatService>((ref) {
  return ChatService();
});

/// Real-time provider for all chats of the current user.
final userChatsProvider =
    StreamProvider<QuerySnapshot<Map<String, dynamic>>>((ref) {
  final chatService = ref.watch(chatServiceProvider);
  return chatService.getUserChats();
});

/// Real-time provider for messages of a specific chat.
final chatMessagesProvider = StreamProvider.family<
    QuerySnapshot<Map<String, dynamic>>, String>((ref, chatId) {
  final chatService = ref.watch(chatServiceProvider);
  return chatService.getMessages(chatId);
});

/// Real-time provider for typing status of a specific chat.
final chatTypingStatusProvider = StreamProvider.family<
    DocumentSnapshot<Map<String, dynamic>>, String>((ref, chatId) {
  final chatService = ref.watch(chatServiceProvider);
  return chatService.getTypingStatus(chatId);
});

class ChatService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _chats =>
      _firestore.collection('chats');

  String createChatId(String user1, String user2) {
    final users = [user1, user2]..sort();
    return '${users[0]}_${users[1]}';
  }

  void _requireGroupAdmin(
    Map<String, dynamic> data,
    String uid,
  ) {
    final members = List<String>.from(data['members'] ?? []);
    final admins = List<String>.from(data['admins'] ?? []);

    if (data['type'] != 'group' ||
        !members.contains(uid) ||
        !admins.contains(uid)) {
      throw Exception('Only group admins can perform this action.');
    }
  }

  Future<String> createPrivateChat(String otherUserId) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      throw Exception('User is not logged in.');
    }

    if (currentUser.uid == otherUserId) {
      throw Exception('You cannot chat with yourself.');
    }

    final currentUserId = currentUser.uid;
    final chatId = createChatId(currentUserId, otherUserId);
    final chatRef = _chats.doc(chatId);

    await _firestore.runTransaction((transaction) async {
      final chatDoc = await transaction.get(chatRef);

      if (!chatDoc.exists) {
        transaction.set(chatRef, {
          'chatId': chatId,
          'type': 'private',
          'members': [currentUserId, otherUserId],
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'lastMessage': '',
          'lastMessageAt': FieldValue.serverTimestamp(),
          'unreadCounts': {
            currentUserId: 0,
            otherUserId: 0,
          },
          'typing': {
            currentUserId: false,
            otherUserId: false,
          },
        });
      } else {
        final data = chatDoc.data()!;
        final members = List<String>.from(data['members'] ?? []);

        if (data['type'] != 'private' ||
            !members.contains(currentUserId) ||
            !members.contains(otherUserId)) {
          throw Exception('Invalid private chat members.');
        }

        final unreadCounts =
            Map<String, dynamic>.from(data['unreadCounts'] ?? {});

        final typing =
            Map<String, dynamic>.from(data['typing'] ?? {});

        final updates = <String, dynamic>{};

        if (!unreadCounts.containsKey(currentUserId)) {
          updates['unreadCounts.$currentUserId'] = 0;
        }

        if (!unreadCounts.containsKey(otherUserId)) {
          updates['unreadCounts.$otherUserId'] = 0;
        }

        if (!typing.containsKey(currentUserId)) {
          updates['typing.$currentUserId'] = false;
        }

        if (!typing.containsKey(otherUserId)) {
          updates['typing.$otherUserId'] = false;
        }

        if (updates.isNotEmpty) {
          updates['updatedAt'] = FieldValue.serverTimestamp();
          transaction.update(chatRef, updates);
        }
      }
    });

    return chatId;
  }

  Future<String> createGroupChat({
    required String groupName,
    required List<String> memberIds,
  }) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      throw Exception('User is not logged in.');
    }

    final name = groupName.trim();

    if (name.isEmpty || name.length > 60) {
      throw Exception('Enter a group name up to 60 characters.');
    }

    final members = {
      currentUser.uid,
      ...memberIds.where((id) => id.trim().isNotEmpty),
    }.toList();

    if (members.length < 2) {
      throw Exception('A group needs at least two members.');
    }

    final chatRef = _chats.doc();

    final unreadCounts = <String, int>{};
    final typing = <String, bool>{};

    for (final memberId in members) {
      unreadCounts[memberId] = 0;
      typing[memberId] = false;
    }

    await chatRef.set({
      'chatId': chatRef.id,
      'type': 'group',
      'groupName': name,
      'members': members,
      'admins': [currentUser.uid],
      'createdBy': currentUser.uid,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'lastMessage': '',
      'lastMessageAt': FieldValue.serverTimestamp(),
      'unreadCounts': unreadCounts,
      'typing': typing,
    });

    return chatRef.id;
  }

  Future<void> addGroupMembers({
    required String chatId,
    required List<String> memberIds,
  }) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      throw Exception('User is not logged in.');
    }

    final chatRef = _chats.doc(chatId);

    await _firestore.runTransaction((transaction) async {
      final chatDoc = await transaction.get(chatRef);

      if (!chatDoc.exists) {
        throw Exception('Group does not exist.');
      }

      final data = chatDoc.data()!;
      _requireGroupAdmin(data, currentUser.uid);

      final members = List<String>.from(data['members'] ?? []);

      final newMembers = memberIds
          .where((id) => id.trim().isNotEmpty)
          .where((id) => !members.contains(id))
          .toSet()
          .toList();

      if (newMembers.isEmpty) return;

      final updatedMembers = [...members, ...newMembers];

      final unreadCounts =
          Map<String, dynamic>.from(data['unreadCounts'] ?? {});

      final typing =
          Map<String, dynamic>.from(data['typing'] ?? {});

      for (final memberId in newMembers) {
        unreadCounts[memberId] = 0;
        typing[memberId] = false;
      }

      transaction.update(chatRef, {
        'members': updatedMembers,
        'unreadCounts': unreadCounts,
        'typing': typing,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> removeGroupMember({
    required String chatId,
    required String memberId,
  }) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      throw Exception('User is not logged in.');
    }

    final chatRef = _chats.doc(chatId);

    await _firestore.runTransaction((transaction) async {
      final chatDoc = await transaction.get(chatRef);

      if (!chatDoc.exists) {
        throw Exception('Group does not exist.');
      }

      final data = chatDoc.data()!;
      _requireGroupAdmin(data, currentUser.uid);

      final members = List<String>.from(data['members'] ?? []);
      final admins = List<String>.from(data['admins'] ?? []);

      if (!members.contains(memberId)) return;

      if (members.length <= 1) {
        throw Exception('A group must have at least one member.');
      }

      if (admins.contains(memberId) && admins.length <= 1) {
        throw Exception('Assign another admin first.');
      }

      members.remove(memberId);
      admins.remove(memberId);

      final unreadCounts =
          Map<String, dynamic>.from(data['unreadCounts'] ?? {});

      final typing =
          Map<String, dynamic>.from(data['typing'] ?? {});

      unreadCounts.remove(memberId);
      typing.remove(memberId);

      transaction.update(chatRef, {
        'members': members,
        'admins': admins,
        'unreadCounts': unreadCounts,
        'typing': typing,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> makeGroupAdmin({
    required String chatId,
    required String memberId,
  }) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      throw Exception('User is not logged in.');
    }

    final chatRef = _chats.doc(chatId);

    await _firestore.runTransaction((transaction) async {
      final chatDoc = await transaction.get(chatRef);

      if (!chatDoc.exists) {
        throw Exception('Group does not exist.');
      }

      final data = chatDoc.data()!;
      _requireGroupAdmin(data, currentUser.uid);

      final members = List<String>.from(data['members'] ?? []);
      final admins = List<String>.from(data['admins'] ?? []);

      if (!members.contains(memberId)) {
        throw Exception('This user is not a group member.');
      }

      if (admins.contains(memberId)) return;

      admins.add(memberId);

      transaction.update(chatRef, {
        'admins': admins,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> removeGroupAdmin({
    required String chatId,
    required String memberId,
  }) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      throw Exception('User is not logged in.');
    }

    final chatRef = _chats.doc(chatId);

    await _firestore.runTransaction((transaction) async {
      final chatDoc = await transaction.get(chatRef);

      if (!chatDoc.exists) {
        throw Exception('Group does not exist.');
      }

      final data = chatDoc.data()!;
      _requireGroupAdmin(data, currentUser.uid);

      final members = List<String>.from(data['members'] ?? []);
      final admins = List<String>.from(data['admins'] ?? []);

      if (!members.contains(memberId)) {
        throw Exception('This user is not a group member.');
      }

      if (!admins.contains(memberId)) return;

      if (admins.length <= 1) {
        throw Exception('A group must have at least one admin.');
      }

      admins.remove(memberId);

      transaction.update(chatRef, {
        'admins': admins,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> updateGroupName({
    required String chatId,
    required String groupName,
  }) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      throw Exception('User is not logged in.');
    }

    final name = groupName.trim();

    if (name.isEmpty || name.length > 60) {
      throw Exception('Enter a valid group name.');
    }

    final chatRef = _chats.doc(chatId);

    await _firestore.runTransaction((transaction) async {
      final chatDoc = await transaction.get(chatRef);

      if (!chatDoc.exists) {
        throw Exception('Group does not exist.');
      }

      final data = chatDoc.data()!;
      _requireGroupAdmin(data, currentUser.uid);

      transaction.update(chatRef, {
        'groupName': name,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> leaveGroup(String chatId) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      throw Exception('User is not logged in.');
    }

    final chatRef = _chats.doc(chatId);

    await _firestore.runTransaction((transaction) async {
      final chatDoc = await transaction.get(chatRef);

      if (!chatDoc.exists) {
        throw Exception('Group does not exist.');
      }

      final data = chatDoc.data()!;

      if (data['type'] != 'group') {
        throw Exception('This is not a group chat.');
      }

      final members = List<String>.from(data['members'] ?? []);
      final admins = List<String>.from(data['admins'] ?? []);

      if (!members.contains(currentUser.uid)) {
        throw Exception('You are not a group member.');
      }

      if (members.length <= 1) {
        throw Exception('The last member cannot leave the group.');
      }

      if (admins.contains(currentUser.uid) && admins.length <= 1) {
        throw Exception('Assign another admin before leaving.');
      }

      members.remove(currentUser.uid);
      admins.remove(currentUser.uid);

      final unreadCounts =
          Map<String, dynamic>.from(data['unreadCounts'] ?? {});

      final typing =
          Map<String, dynamic>.from(data['typing'] ?? {});

      unreadCounts.remove(currentUser.uid);
      typing.remove(currentUser.uid);

      transaction.update(chatRef, {
        'members': members,
        'admins': admins,
        'unreadCounts': unreadCounts,
        'typing': typing,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> sendMessage({
    required String chatId,
    required String message,
    String? replyTo,
    String? replyText,
  }) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      throw Exception('User is not logged in.');
    }

    final text = message.trim();

    if (text.isEmpty) return;

    if (text.length > 5000) {
      throw Exception('Message is too long.');
    }

    final chatRef = _chats.doc(chatId);
    final chatDoc = await chatRef.get();

    if (!chatDoc.exists) {
      throw Exception('Chat does not exist.');
    }

    final chatData = chatDoc.data()!;
    final members = List<String>.from(chatData['members'] ?? []);

    if (!members.contains(currentUser.uid)) {
      throw Exception('You are not a member of this chat.');
    }

    final otherMembers =
        members.where((id) => id != currentUser.uid).toList();

    final messageRef = chatRef.collection('messages').doc();

    final messageData = <String, dynamic>{
      'messageId': messageRef.id,
      'senderId': currentUser.uid,
      'text': text,
      'type': 'text',
      'createdAt': FieldValue.serverTimestamp(),
      'readBy': [currentUser.uid],
      'reactions': <String, String>{},
    };

    if (replyTo != null && replyTo.isNotEmpty) {
      messageData['replyTo'] = replyTo;
      messageData['replyText'] = replyText ?? '';
    }

    final batch = _firestore.batch();

    batch.set(messageRef, messageData);

    final chatUpdate = <String, dynamic>{
      'lastMessage': text,
      'lastMessageAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'typing.${currentUser.uid}': false,
    };

    for (final memberId in otherMembers) {
      chatUpdate['unreadCounts.$memberId'] = FieldValue.increment(1);
    }

    batch.update(chatRef, chatUpdate);

    await batch.commit();
  }

  Future<void> sendImageMessage({
    required String chatId,
    required String imageUrl,
    String? replyTo,
    String? replyText,
  }) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      throw Exception('User is not logged in.');
    }

    final cleanUrl = imageUrl.trim();

    if (!cleanUrl.startsWith('https://')) {
      throw Exception('Invalid image URL.');
    }

    final chatRef = _chats.doc(chatId);
    final chatDoc = await chatRef.get();

    if (!chatDoc.exists) {
      throw Exception('Chat does not exist.');
    }

    final chatData = chatDoc.data()!;
    final members = List<String>.from(chatData['members'] ?? []);

    if (!members.contains(currentUser.uid)) {
      throw Exception('You are not a member of this chat.');
    }

    final otherMembers =
        members.where((id) => id != currentUser.uid).toList();

    final messageRef = chatRef.collection('messages').doc();

    final messageData = <String, dynamic>{
      'messageId': messageRef.id,
      'senderId': currentUser.uid,
      'text': '',
      'type': 'image',
      'imageUrl': cleanUrl,
      'createdAt': FieldValue.serverTimestamp(),
      'readBy': [currentUser.uid],
      'reactions': <String, String>{},
    };

    if (replyTo != null && replyTo.isNotEmpty) {
      messageData['replyTo'] = replyTo;
      messageData['replyText'] = replyText ?? '';
    }

    final batch = _firestore.batch();

    batch.set(messageRef, messageData);

    final chatUpdate = <String, dynamic>{
      'lastMessage': '📷 Photo',
      'lastMessageAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'typing.${currentUser.uid}': false,
    };

    for (final memberId in otherMembers) {
      chatUpdate['unreadCounts.$memberId'] = FieldValue.increment(1);
    }

    batch.update(chatRef, chatUpdate);

    await batch.commit();
  }

  Future<void> deleteMessage({
    required String chatId,
    required String messageId,
  }) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      throw Exception('User is not logged in.');
    }

    final chatRef = _chats.doc(chatId);
    final messageRef = chatRef.collection('messages').doc(messageId);

    await _firestore.runTransaction((transaction) async {
      final chatDoc = await transaction.get(chatRef);
      final messageDoc = await transaction.get(messageRef);

      if (!chatDoc.exists || !messageDoc.exists) {
        throw Exception('Message or chat not found.');
      }

      final chatData = chatDoc.data()!;
      final messageData = messageDoc.data()!;

      final members = List<String>.from(chatData['members'] ?? []);
      final admins = List<String>.from(chatData['admins'] ?? []);

      if (!members.contains(currentUser.uid)) {
        throw Exception('You are not a chat member.');
      }

      final isSender = messageData['senderId'] == currentUser.uid;
      final isGroupAdmin = chatData['type'] == 'group' &&
          admins.contains(currentUser.uid);

      if (!isSender && !isGroupAdmin) {
        throw Exception('You cannot delete this message.');
      }

      transaction.delete(messageRef);
    });
  }

  Future<void> toggleReaction({
    required String chatId,
    required String messageId,
    required String emoji,
  }) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      throw Exception('User is not logged in.');
    }

    final cleanEmoji = emoji.trim();

    if (cleanEmoji.isEmpty || cleanEmoji.length > 16) {
      throw Exception('Invalid reaction.');
    }

    final chatRef = _chats.doc(chatId);
    final messageRef = chatRef.collection('messages').doc(messageId);

    await _firestore.runTransaction((transaction) async {
      final chatDoc = await transaction.get(chatRef);
      final messageDoc = await transaction.get(messageRef);

      if (!chatDoc.exists || !messageDoc.exists) {
        throw Exception('Message or chat not found.');
      }

      final members = List<String>.from(
        chatDoc.data()?['members'] ?? [],
      );

      if (!members.contains(currentUser.uid)) {
        throw Exception('You are not a chat member.');
      }

      final messageData = messageDoc.data()!;
      final rawReactions = messageData['reactions'];
      final reactions = <String, String>{};

      if (rawReactions is Map) {
        rawReactions.forEach((key, value) {
          if (value is String) {
            reactions[key.toString()] = value;
          }
        });
      }

      final existingEmoji = reactions[currentUser.uid];

      if (existingEmoji == cleanEmoji) {
        reactions.remove(currentUser.uid);
      } else {
        reactions[currentUser.uid] = cleanEmoji;
      }

      transaction.update(messageRef, {
        'reactions': reactions,
      });
    });
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> getMessages(
    String chatId,
  ) {
    return _chats
        .doc(chatId)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .limit(30)
        .snapshots();
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
      loadOlderMessages({
    required String chatId,
    required DocumentSnapshot lastDocument,
  }) async {
    final result = await _chats
        .doc(chatId)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .startAfterDocument(lastDocument)
        .limit(30)
        .get();

    return result.docs;
  }

  Future<void> markMessageAsRead({
    required String chatId,
    required String messageId,
  }) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) return;

    final chatRef = _chats.doc(chatId);
    final messageRef = chatRef.collection('messages').doc(messageId);

    await _firestore.runTransaction((transaction) async {
      final chatDoc = await transaction.get(chatRef);
      final messageDoc = await transaction.get(messageRef);

      if (!chatDoc.exists || !messageDoc.exists) return;

      final chatData = chatDoc.data()!;
      final messageData = messageDoc.data()!;

      final members = List<String>.from(chatData['members'] ?? []);

      if (!members.contains(currentUser.uid)) return;
      if (messageData['senderId'] == currentUser.uid) return;

      final readBy = List<String>.from(messageData['readBy'] ?? []);

      if (readBy.contains(currentUser.uid)) return;

      final unreadCounts =
          Map<String, dynamic>.from(chatData['unreadCounts'] ?? {});

      final currentCount =
          (unreadCounts[currentUser.uid] as num?)?.toInt() ?? 0;

      transaction.update(messageRef, {
        'readBy': FieldValue.arrayUnion([currentUser.uid]),
      });

      if (currentCount > 0) {
        transaction.update(chatRef, {
          'unreadCounts.${currentUser.uid}': FieldValue.increment(-1),
        });
      }
    });
  }

  Future<void> markAllMessagesAsRead(String chatId) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) return;

    final chatRef = _chats.doc(chatId);
    final chatDoc = await chatRef.get();

    if (!chatDoc.exists) return;

    final members = List<String>.from(
      chatDoc.data()?['members'] ?? [],
    );

    if (!members.contains(currentUser.uid)) {
      throw Exception('You are not a chat member.');
    }

    final messagesRef = chatRef.collection('messages');
    DocumentSnapshot<Map<String, dynamic>>? cursor;

    while (true) {
      Query<Map<String, dynamic>> query = messagesRef
          .orderBy('createdAt', descending: true)
          .limit(100);

      if (cursor != null) {
        query = query.startAfterDocument(cursor);
      }

      final page = await query.get();

      if (page.docs.isEmpty) break;

      cursor = page.docs.last;

      final batch = _firestore.batch();
      var writes = 0;

      for (final doc in page.docs) {
        final data = doc.data();

        if (data['senderId'] == currentUser.uid) continue;

        final readBy = List<String>.from(data['readBy'] ?? []);

        if (!readBy.contains(currentUser.uid)) {
          batch.update(doc.reference, {
            'readBy': FieldValue.arrayUnion([currentUser.uid]),
          });
          writes++;
        }
      }

      if (writes > 0) {
        await batch.commit();
      }

      if (page.docs.length < 100) break;
    }

    await chatRef.update({
      'unreadCounts.${currentUser.uid}': 0,
    });
  }

  Future<void> setTyping({
    required String chatId,
    required bool isTyping,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;

    if (uid == null) return;

    final chatRef = _chats.doc(chatId);
    final chatDoc = await chatRef.get();

    if (!chatDoc.exists) return;

    final members = List<String>.from(
      chatDoc.data()?['members'] ?? [],
    );

    if (!members.contains(uid)) return;

    await chatRef.update({
      'typing.$uid': isTyping,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Stream<DocumentSnapshot<Map<String, dynamic>>> getTypingStatus(
    String chatId,
  ) {
    return _chats.doc(chatId).snapshots();
  }

  bool isOtherUserTyping({
    required Map<String, dynamic> chatData,
    required String otherUserId,
  }) {
    final typing = Map<String, dynamic>.from(
      chatData['typing'] ?? {},
    );

    return typing[otherUserId] == true;
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> getUserChats() {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      return const Stream.empty();
    }

    return _chats
        .where('members', arrayContains: currentUser.uid)
        .orderBy('lastMessageAt', descending: true)
        .snapshots();
  }

  int getUnreadCount(
    Map<String, dynamic> chatData,
    String userId,
  ) {
    final unreadCounts = Map<String, dynamic>.from(
      chatData['unreadCounts'] ?? {},
    );

    return (unreadCounts[userId] as num?)?.toInt() ?? 0;
  }
}
