
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../services/chat_service.dart';
import '../services/cloudinary_service.dart';
import 'group_info_screen.dart';

/// Real-time profile provider for the private chat header.
final chatScreenProfileProvider =
    StreamProvider.family<DocumentSnapshot<Map<String, dynamic>>, String>(
  (ref, userId) {
    return FirebaseFirestore.instance
        .collection('publicProfiles')
        .doc(userId)
        .snapshots();
  },
);

/// Real-time profile provider for group message senders.
final groupSenderProfileProvider =
    StreamProvider.family<DocumentSnapshot<Map<String, dynamic>>, String>(
  (ref, userId) {
    return FirebaseFirestore.instance
        .collection('publicProfiles')
        .doc(userId)
        .snapshots();
  },
);

class ChatScreen extends ConsumerStatefulWidget {
  final String chatId;
  final String otherUserId;
  final String otherUserName;
  final bool isGroupChat;

  const ChatScreen({
    super.key,
    required this.chatId,
    required this.otherUserId,
    required this.otherUserName,
    this.isGroupChat = false,
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  ChatService get _chatService => ref.read(chatServiceProvider);

  final CloudinaryService _cloudinaryService = CloudinaryService();

  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _imagePicker = ImagePicker();

  final List<QueryDocumentSnapshot<Map<String, dynamic>>> _olderMessages = [];

  final Set<String> _readRequestIds = {};

  DocumentSnapshot<Map<String, dynamic>>? _lastDocument;

  Uint8List? _selectedImageBytes;

  bool _isSending = false;
  bool _isLoadingOlder = false;
  bool _hasMoreMessages = true;
  bool _isTyping = false;
  bool _isPickingImage = false;

  String? _replyMessageId;
  String? _replyMessageText;
  String? _replySenderName;

  String get _currentUserId => FirebaseAuth.instance.currentUser?.uid ?? '';

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
  }

  @override
  void dispose() {
    if (_isTyping) {
      _chatService.setTyping(
        chatId: widget.chatId,
        isTyping: false,
      );
    }

    _messageController.dispose();
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _showError(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void _handleScroll() {
    if (!_scrollController.hasClients ||
        _isLoadingOlder ||
        !_hasMoreMessages) {
      return;
    }

    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      _loadOlderMessages();
    }
  }

  Future<void> _loadOlderMessages() async {
    if (_lastDocument == null ||
        _isLoadingOlder ||
        !_hasMoreMessages) {
      return;
    }

    setState(() => _isLoadingOlder = true);

    try {
      final older = await _chatService.loadOlderMessages(
        chatId: widget.chatId,
        lastDocument: _lastDocument!,
      );

      if (!mounted) return;

      setState(() {
        _olderMessages.addAll(older);

        if (older.isNotEmpty) {
          _lastDocument = older.last;
        }

        if (older.length < 30) {
          _hasMoreMessages = false;
        }
      });

      _markMessagesAsRead(older);
    } catch (e) {
      debugPrint('Older messages loading error: $e');
      _showError('Unable to load older messages.');
    } finally {
      if (mounted) {
        setState(() => _isLoadingOlder = false);
      }
    }
  }

  void _markMessagesAsRead(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> messages,
  ) {
    for (final message in messages) {
      final data = message.data();

      if (data['senderId'] == _currentUserId) continue;
      if (_readRequestIds.contains(message.id)) continue;

      _readRequestIds.add(message.id);

      _chatService
          .markMessageAsRead(
            chatId: widget.chatId,
            messageId: message.id,
          )
          .catchError((error) {
        _readRequestIds.remove(message.id);
        debugPrint('Read receipt update failed: $error');
      });
    }
  }

  Future<void> _pickImage() async {
    if (_isPickingImage || _isSending) return;

    setState(() => _isPickingImage = true);

    try {
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 75,
        maxWidth: 1200,
      );

      if (image == null || !mounted) return;

      final bytes = await image.readAsBytes();

      if (!mounted) return;

      if (bytes.isEmpty) {
        _showError('Selected image is empty.');
        return;
      }

      setState(() => _selectedImageBytes = bytes);
    } catch (e) {
      debugPrint('Image selection error: $e');
      _showError('Image selection failed.');
    } finally {
      if (mounted) {
        setState(() => _isPickingImage = false);
      }
    }
  }

  Widget _buildImagePreview() {
    if (_selectedImageBytes == null) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(
              _selectedImageBytes!,
              width: 75,
              height: 75,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Image selected',
              style: TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          IconButton(
            onPressed: _isSending
                ? null
                : () {
                    setState(() => _selectedImageBytes = null);
                  },
            icon: const Icon(Icons.close, color: Colors.red),
          ),
        ],
      ),
    );
  }

  Future<bool> _sendSelectedImage() async {
    if (_selectedImageBytes == null || _isSending) {
      return false;
    }

    setState(() => _isSending = true);

    try {
      final imageBytes = _selectedImageBytes!;

      final imageUrl = await _cloudinaryService.uploadImage(
        imageBytes: imageBytes,
        fileName:
            'chatterbox_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );

      await _chatService.sendImageMessage(
        chatId: widget.chatId,
        imageUrl: imageUrl,
        replyTo: _replyMessageId,
        replyText: _replyMessageText ?? '📷 Photo',
      );

      if (!mounted) return true;

      setState(() {
        _selectedImageBytes = null;
        _replyMessageId = null;
        _replyMessageText = null;
        _replySenderName = null;
      });

      return true;
    } catch (e) {
      debugPrint('Image sending error: $e');
      _showError('Image sending failed: $e');
      return false;
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  Future<void> _sendMessage() async {
    if (_isSending) return;

    final message = _messageController.text.trim();
    final hasImage = _selectedImageBytes != null;

    if (message.isEmpty && !hasImage) return;

    if (hasImage) {
      final imageSent = await _sendSelectedImage();

      if (!imageSent) return;
      if (!mounted) return;

      if (message.isEmpty) {
        _messageController.clear();
        return;
      }
    }

    if (message.isEmpty) return;

    setState(() => _isSending = true);

    try {
      await _chatService.sendMessage(
        chatId: widget.chatId,
        message: message,
        replyTo: _replyMessageId,
        replyText: _replyMessageText,
      );

      if (!mounted) return;

      _messageController.clear();

      setState(() {
        _replyMessageId = null;
        _replyMessageText = null;
        _replySenderName = null;
      });

      if (_isTyping) {
        await _chatService.setTyping(
          chatId: widget.chatId,
          isTyping: false,
        );
        _isTyping = false;
      }
    } catch (e) {
      debugPrint('Message sending error: $e');
      _showError('Message sending failed: $e');
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  Future<void> _handleTyping(String value) async {
    final typingNow = value.trim().isNotEmpty;

    if (typingNow == _isTyping) return;

    _isTyping = typingNow;

    try {
      await _chatService.setTyping(
        chatId: widget.chatId,
        isTyping: typingNow,
      );
    } catch (e) {
      debugPrint('Typing status update failed: $e');
    }
  }

  void _startReply(
    QueryDocumentSnapshot<Map<String, dynamic>> messageDoc,
  ) {
    final data = messageDoc.data();
    final senderId = data['senderId']?.toString() ?? '';
    final isImage = data['type'] == 'image';

    setState(() {
      _replyMessageId = messageDoc.id;
      _replyMessageText =
          isImage ? '📷 Photo' : data['text']?.toString() ?? '';

      _replySenderName = senderId == _currentUserId
          ? 'You'
          : widget.isGroupChat
              ? 'Member'
              : widget.otherUserName;
    });
  }

  Future<void> _showMessageOptions(
    QueryDocumentSnapshot<Map<String, dynamic>> messageDoc,
  ) async {
    final data = messageDoc.data();
    final isMe = data['senderId'] == _currentUserId;

    await showModalBottomSheet(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.reply),
                title: const Text('Reply'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _startReply(messageDoc);
                },
              ),
              ListTile(
                leading: const Icon(Icons.emoji_emotions_outlined),
                title: const Text('React'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showReactions(messageDoc.id);
                },
              ),
              if (isMe)
                ListTile(
                  leading: const Icon(
                    Icons.delete_outline,
                    color: Colors.red,
                  ),
                  title: const Text(
                    'Delete message',
                    style: TextStyle(color: Colors.red),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _confirmDeleteMessage(messageDoc.id);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showReactions(String messageId) async {
    const emojis = ['👍', '❤️', '😂', '😮', '😢', '🔥'];

    await showModalBottomSheet(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: emojis.map((emoji) {
                return IconButton(
                  onPressed: () async {
                    Navigator.pop(sheetContext);

                    try {
                      await _chatService.toggleReaction(
                        chatId: widget.chatId,
                        messageId: messageId,
                        emoji: emoji,
                      );
                    } catch (e) {
                      _showError('Reaction failed: $e');
                    }
                  },
                  icon: Text(
                    emoji,
                    style: const TextStyle(fontSize: 27),
                  ),
                );
              }).toList(),
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDeleteMessage(String messageId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete message?'),
          content: const Text(
            'Are you sure you want to delete this message?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text(
                'Delete',
                style: TextStyle(color: Colors.red),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    try {
      await _chatService.deleteMessage(
        chatId: widget.chatId,
        messageId: messageId,
      );
    } catch (e) {
      _showError('Message deletion failed: $e');
    }
  }

  Widget _buildTypingIndicator(Map<String, dynamic> chatData) {
    final typing = Map<String, dynamic>.from(
      chatData['typing'] ?? {},
    );

    final typingMembers = typing.entries
        .where(
          (entry) =>
              entry.key != _currentUserId && entry.value == true,
        )
        .map((entry) => entry.key)
        .toList();

    if (typingMembers.isEmpty) {
      return const SizedBox.shrink();
    }

    final typingText = widget.isGroupChat
        ? typingMembers.length == 1
            ? 'A member is typing...'
            : '${typingMembers.length} members are typing...'
        : '${widget.otherUserName} is typing...';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          typingText,
          style: const TextStyle(
            color: Colors.grey,
            fontSize: 12,
            fontStyle: FontStyle.italic,
          ),
        ),
      ),
    );
  }

  Widget _buildMessageBubble(
    QueryDocumentSnapshot<Map<String, dynamic>> messageDoc,
  ) {
    final data = messageDoc.data();
    final senderId = data['senderId']?.toString() ?? '';
    final messageText = data['text']?.toString() ?? '';
    final messageType = data['type']?.toString() ?? 'text';
    final imageUrl = data['imageUrl']?.toString();
    final isMe = senderId == _currentUserId;

    final readBy = List<String>.from(data['readBy'] ?? []);

    final hasBeenRead = widget.isGroupChat
        ? readBy.any((uid) => uid != _currentUserId)
        : readBy.contains(widget.otherUserId);

    final replyText = data['replyText']?.toString();

    final reactions = Map<String, dynamic>.from(
      data['reactions'] ?? {},
    );

    final reactionCounts = <String, int>{};

    for (final emoji in reactions.values) {
      final key = emoji.toString();
      reactionCounts[key] = (reactionCounts[key] ?? 0) + 1;
    }

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _showMessageOptions(messageDoc),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 290),
          margin: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 4,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: isMe ? Colors.blue : Colors.grey.shade200,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.isGroupChat && !isMe)
                _buildGroupSenderName(senderId),

              if (replyText != null && replyText.isNotEmpty)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 7),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: isMe
                        ? Colors.white.withValues(alpha: 0.15)
                        : Colors.black.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(8),
                    border: Border(
                      left: BorderSide(
                        color: isMe ? Colors.white : Colors.blue,
                        width: 3,
                      ),
                    ),
                  ),
                  child: Text(
                    replyText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isMe ? Colors.white70 : Colors.black54,
                      fontSize: 12,
                    ),
                  ),
                ),

              if (messageType == 'image' &&
                  imageUrl != null &&
                  imageUrl.startsWith('https://'))
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      imageUrl,
                      width: 240,
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;

                        return const SizedBox(
                          width: 240,
                          height: 180,
                          child: Center(
                            child: CircularProgressIndicator(),
                          ),
                        );
                      },
                      errorBuilder: (context, error, stackTrace) {
                        return const SizedBox(
                          width: 240,
                          height: 120,
                          child: Center(
                            child: Icon(
                              Icons.broken_image_outlined,
                              size: 35,
                              color: Colors.grey,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),

              if (messageType == 'image' &&
                  (imageUrl == null ||
                      !imageUrl.startsWith('https://')))
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.broken_image_outlined),
                      SizedBox(width: 6),
                      Text('Image unavailable'),
                    ],
                  ),
                ),

              if (messageText.isNotEmpty)
                Text(
                  messageText,
                  style: TextStyle(
                    color: isMe ? Colors.white : Colors.black87,
                    fontSize: 15,
                  ),
                ),

              if (reactionCounts.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 5,
                  children: reactionCounts.entries.map((entry) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isMe
                            ? Colors.white.withValues(alpha: 0.18)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${entry.key} ${entry.value}',
                        style: TextStyle(
                          color: isMe ? Colors.white : Colors.black87,
                          fontSize: 12,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],

              const SizedBox(height: 5),

              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _formatTime(data['createdAt']),
                    style: TextStyle(
                      color: isMe ? Colors.white70 : Colors.black54,
                      fontSize: 10,
                    ),
                  ),
                  if (isMe) ...[
                    const SizedBox(width: 5),
                    Icon(
                      hasBeenRead ? Icons.done_all : Icons.done,
                      size: 14,
                      color: hasBeenRead
                          ? Colors.lightBlueAccent
                          : Colors.white70,
                    ),
                    if (widget.isGroupChat && readBy.length > 1) ...[
                      const SizedBox(width: 3),
                      Text(
                        '${readBy.length - 1}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGroupSenderName(String senderId) {
    final senderAsync = ref.watch(
      groupSenderProfileProvider(senderId),
    );

    return senderAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.only(bottom: 4),
        child: Text(
          'Member',
          style: TextStyle(
            color: Colors.blue,
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
      error: (_, _) => const Padding(
        padding: EdgeInsets.only(bottom: 4),
        child: Text(
          'Member',
          style: TextStyle(
            color: Colors.blue,
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
      data: (snapshot) {
        final senderName =
            snapshot.data()?['name']?.toString() ?? 'Member';

        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            senderName,
            style: const TextStyle(
              color: Colors.blue,
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
          ),
        );
      },
    );
  }

  String _formatTime(dynamic timestamp) {
    if (timestamp is Timestamp) {
      final date = timestamp.toDate();
      final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
      final minute = date.minute.toString().padLeft(2, '0');
      final period = date.hour >= 12 ? 'PM' : 'AM';

      return '$hour:$minute $period';
    }

    return 'Sending...';
  }

  String _formatLastSeen(dynamic timestamp) {
    if (timestamp is! Timestamp) {
      return 'Last seen recently';
    }

    final date = timestamp.toDate();
    final now = DateTime.now();

    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';

    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      return 'Last seen today at $hour:$minute $period';
    }

    return 'Last seen ${date.day}/${date.month}/${date.year}';
  }

  Widget _buildReplyPreview() {
    if (_replyMessageId == null) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.blue.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: const Border(
          left: BorderSide(color: Colors.blue, width: 3),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Replying to ${_replySenderName ?? 'Member'}',
                  style: const TextStyle(
                    color: Colors.blue,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _replyMessageText ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () {
              setState(() {
                _replyMessageId = null;
                _replyMessageText = null;
                _replySenderName = null;
              });
            },
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  Widget _buildPrivateChatTitle() {
    final profileAsync = ref.watch(
      chatScreenProfileProvider(widget.otherUserId),
    );

    return profileAsync.when(
      loading: () => _buildPrivateTitleContent(
        displayName: widget.otherUserName,
        photoUrl: '',
        isOnline: false,
        statusText: 'Private Chat',
      ),
      error: (_,  _) => _buildPrivateTitleContent(
        displayName: widget.otherUserName,
        photoUrl: '',
        isOnline: false,
        statusText: 'Private Chat',
      ),
      data: (snapshot) {
        final userData = snapshot.data();

        final profileName = userData?['name']?.toString().trim();

        final displayName =
            profileName != null && profileName.isNotEmpty
                ? profileName
                : widget.otherUserName;

        final photoUrl =
            userData?['photoUrl']?.toString() ?? '';

        final isOnline = userData?['isOnline'] == true;
        final lastSeen = userData?['lastSeen'];

        final statusText = userData == null
            ? 'Private Chat'
            : isOnline
                ? 'Online'
                : _formatLastSeen(lastSeen);

        return _buildPrivateTitleContent(
          displayName: displayName,
          photoUrl: photoUrl,
          isOnline: isOnline,
          statusText: statusText,
        );
      },
    );
  }

  Widget _buildPrivateTitleContent({
    required String displayName,
    required String photoUrl,
    required bool isOnline,
    required String statusText,
  }) {
    final hasPhoto = photoUrl.startsWith('https://');

    return Row(
      children: [
        CircleAvatar(
          radius: 20,
          backgroundColor: Colors.white,
          backgroundImage: hasPhoto ? NetworkImage(photoUrl) : null,
          child: hasPhoto
              ? null
              : Text(
                  displayName.isNotEmpty
                      ? displayName[0].toUpperCase()
                      : '?',
                  style: const TextStyle(
                    color: Colors.blue,
                    fontWeight: FontWeight.bold,
                  ),
                ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              Text(
                statusText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: isOnline
                      ? Colors.lightGreenAccent
                      : Colors.white70,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMessagesContent(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final liveMessages = snapshot.docs;

    if (liveMessages.isNotEmpty && _olderMessages.isEmpty) {
      _lastDocument = liveMessages.last;
    }

    final allMessages = [...liveMessages, ..._olderMessages];

    final uniqueMessages =
        <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};

    for (final message in allMessages) {
      uniqueMessages[message.id] = message;
    }

    final messages = uniqueMessages.values.toList();

    _markMessagesAsRead(messages);

    return Column(
      children: [
        Expanded(
          child: messages.isEmpty
              ? const Center(
                  child: Text(
                    'No messages yet. Say hello!',
                    style: TextStyle(color: Colors.grey),
                  ),
                )
              : ListView.builder(
                  controller: _scrollController,
                  reverse: true,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    return _buildMessageBubble(messages[index]);
                  },
                ),
        ),
        if (_isLoadingOlder)
          const Padding(
            padding: EdgeInsets.all(8),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        _buildTypingStatus(),
      ],
    );
  }

  Widget _buildTypingStatus() {
    final typingAsync = ref.watch(
      chatTypingStatusProvider(widget.chatId),
    );

    return typingAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (snapshot) {
        return _buildTypingIndicator(snapshot.data() ?? {});
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final messagesAsync = ref.watch(
      chatMessagesProvider(widget.chatId),
    );

    return Scaffold(
      appBar: AppBar(
        title: widget.isGroupChat
            ? const Text(
                'Group Chat',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              )
            : _buildPrivateChatTitle(),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
        actions: [
          if (widget.isGroupChat)
            IconButton(
              tooltip: 'Group Information',
              icon: const Icon(Icons.info_outline),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) =>
                        GroupInfoScreen(chatId: widget.chatId),
                  ),
                );
              },
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: messagesAsync.when(
              loading: () => const Center(
                child: CircularProgressIndicator(),
              ),
              error: (error, stackTrace) {
                debugPrint('Messages stream error: $error');

                return const Center(
                  child: Text('Unable to load messages.'),
                );
              },
              data: _buildMessagesContent,
            ),
          ),
          SafeArea(
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                border: Border(
                  top: BorderSide(color: Colors.grey.shade300),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildReplyPreview(),
                  _buildImagePreview(),
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Select image',
                        onPressed: _isPickingImage || _isSending
                            ? null
                            : _pickImage,
                        icon: _isPickingImage
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.image_outlined,
                                color: Colors.blue,
                                size: 28,
                              ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _messageController,
                          minLines: 1,
                          maxLines: 5,
                          onChanged: _handleTyping,
                          decoration: InputDecoration(
                            hintText: 'Type a message...',
                            filled: true,
                            fillColor: Colors.grey.shade100,
                            contentPadding:
                                const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(25),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          onSubmitted: (_) => _sendMessage(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      CircleAvatar(
                        backgroundColor: Colors.blue,
                        child: IconButton(
                          onPressed:
                              _isSending ? null : _sendMessage,
                          icon: _isSending
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.send,
                                  color: Colors.white,
                                  size: 20,
                                ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
