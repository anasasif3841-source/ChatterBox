
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../screens/chat_screen.dart';
import 'user_service.dart';

class NotificationService {
  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final UserService _userService = UserService();

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  bool _initialized = false;
  bool _isOpeningChat = false;

  Future<void> initialize() async {
    if (_initialized) return;

    try {
      final settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      debugPrint(
        'Notification permission: ${settings.authorizationStatus}',
      );

      if (settings.authorizationStatus ==
          AuthorizationStatus.denied) {
        _initialized = true;
        return;
      }

      final token = await _messaging.getToken(
        vapidKey: kIsWeb
            ? 'BBB75QkFkFvfaIZr3TS_-FsjbZ02wmxLVWMOs6WhPCEbHDP98gODBuDC9bpsa8BGGC6TmI4H7_AAzPw3-1rM_wg'
            : null,
      );

      final user = FirebaseAuth.instance.currentUser;

      if (user != null && token != null && token.isNotEmpty) {
        await _userService.saveFcmToken(user.uid, token);
        debugPrint('FCM token saved successfully.');
      }

      _messaging.onTokenRefresh.listen((newToken) async {
        final currentUser = FirebaseAuth.instance.currentUser;

        if (currentUser == null || newToken.isEmpty) return;

        try {
          await _userService.saveFcmToken(
            currentUser.uid,
            newToken,
          );
          debugPrint('FCM token refreshed successfully.');
        } catch (e) {
          debugPrint('FCM token refresh failed: $e');
        }
      });

      FirebaseMessaging.onMessage.listen((message) {
        debugPrint(
          'New notification: ${message.notification?.title}',
        );
      });

      FirebaseMessaging.onMessageOpenedApp.listen(
        _handleNotificationTap,
      );

      final initialMessage = await _messaging.getInitialMessage();

      if (initialMessage != null) {
        await _handleNotificationTap(initialMessage);
      }

      _initialized = true;
    } catch (e) {
      _initialized = false;
      debugPrint('Notification initialization error: $e');
    }
  }

  Future<void> _handleNotificationTap(RemoteMessage message) async {
    final chatId = message.data['chatId']?.toString();

    if (chatId == null || chatId.trim().isEmpty) {
      debugPrint('Chat ID missing in notification.');
      return;
    }

    await openChat(chatId);
  }

  Future<void> openChat(String chatId) async {
    if (_isOpeningChat) return;

    _isOpeningChat = true;

    try {
      final currentUser = FirebaseAuth.instance.currentUser;

      if (currentUser == null) {
        debugPrint('User is not logged in.');
        return;
      }

      final chatDoc = await FirebaseFirestore.instance
          .collection('chats')
          .doc(chatId)
          .get();

      if (!chatDoc.exists) {
        debugPrint('Chat not found.');
        return;
      }

      final data = chatDoc.data();

      if (data == null) {
        debugPrint('Chat data is empty.');
        return;
      }

      final members = List<String>.from(data['members'] ?? []);

      if (!members.contains(currentUser.uid)) {
        debugPrint('User is not a member of this chat.');
        return;
      }

      final isGroupChat = data['type'] == 'group';

      final otherMembers = members
          .where((uid) => uid != currentUser.uid)
          .toList();

      String otherUserId = currentUser.uid;
      String otherUserName;

      if (isGroupChat) {
        otherUserName = data['groupName']?.toString() ?? 'Group Chat';

        if (otherMembers.isNotEmpty) {
          otherUserId = otherMembers.first;
        }
      } else {
        if (otherMembers.isEmpty) {
          debugPrint('Other chat member not found.');
          return;
        }

        otherUserId = otherMembers.first;

        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(otherUserId)
            .get();

        otherUserName =
            userDoc.data()?['name']?.toString() ?? 'Unknown User';
      }

      final navigator = navigatorKey.currentState;

      if (navigator == null) {
        debugPrint('Navigator is not ready.');
        return;
      }

      await navigator.push(
        MaterialPageRoute(
          builder: (context) => ChatScreen(
            chatId: chatId,
            otherUserId: otherUserId,
            otherUserName: otherUserName,
            isGroupChat: isGroupChat,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Could not open chat: $e');
    } finally {
      _isOpeningChat = false;
    }
  }
}
