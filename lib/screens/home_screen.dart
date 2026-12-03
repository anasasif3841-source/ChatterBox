
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../main.dart' show themeModeProvider;
import '../services/user_service.dart';
import '../services/notification_service.dart';
import 'chats_screen.dart';
import 'users_screen.dart';
import 'profile_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  final NotificationService _notificationService =
      NotificationService();

  int _selectedIndex = 0;

  bool _notificationChatHandled = false;
  bool _isLoggingOut = false;
  bool _isOpeningNotificationChat = false;

  final List<Widget> _screens = const [
    ChatsScreen(),
    UsersScreen(),
    ProfileScreen(),
  ];

  final List<String> _titles = const [
    'My Chats',
    'Find Users',
    'My Profile',
  ];

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _updatePresence(true);

    _notificationService.initialize();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openChatFromUrl();
    });
  }

  Future<void> _openChatFromUrl() async {
    if (_notificationChatHandled ||
        _isOpeningNotificationChat) {
      return;
    }

    final chatId = Uri.base.queryParameters['chatId'];

    if (chatId == null || chatId.trim().isEmpty) {
      return;
    }

    _notificationChatHandled = true;
    _isOpeningNotificationChat = true;

    try {
      await _notificationService.openChat(chatId);
    } catch (e) {
      debugPrint('Notification chat opening failed: $e');
    } finally {
      _isOpeningNotificationChat = false;
    }
  }

  Future<void> _updatePresence(bool online) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;

    if (uid == null) return;

    try {
      final userService = ref.read(userServiceProvider);
      await userService.updateOnlineStatus(uid, online);
    } catch (e) {
      debugPrint('Presence update failed: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _updatePresence(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _updatePresence(false);
    }
  }

  Future<void> _logout() async {
    if (_isLoggingOut) return;

    setState(() {
      _isLoggingOut = true;
    });

    final uid = FirebaseAuth.instance.currentUser?.uid;

    try {
      if (uid != null) {
        final userService = ref.read(userServiceProvider);
        await userService.updateOnlineStatus(uid, false);
      }
    } catch (e) {
      debugPrint('Could not update offline status: $e');
    }

    try {
      await FirebaseAuth.instance.signOut();
    } catch (e) {
      debugPrint('Logout failed: $e');

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Logout failed: $e'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoggingOut = false;
        });
      }
    }
  }

  void _changeTheme(ThemeMode mode) {
    final controller = ref.read(themeModeProvider.notifier);

    if (mode == ThemeMode.light) {
      controller.setLightMode();
    } else if (mode == ThemeMode.dark) {
      controller.setDarkMode();
    } else {
      controller.setSystemMode();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentTheme = ref.watch(themeModeProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_selectedIndex]),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
        actions: [
          PopupMenuButton<ThemeMode>(
            tooltip: 'Change Theme',
            initialValue: currentTheme,
            icon: Icon(
              isDark ? Icons.dark_mode : Icons.light_mode,
            ),
            onSelected: _changeTheme,
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: ThemeMode.light,
                child: Row(
                  children: [
                    Icon(Icons.light_mode),
                    SizedBox(width: 10),
                    Text('Light Mode'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: ThemeMode.dark,
                child: Row(
                  children: [
                    Icon(Icons.dark_mode),
                    SizedBox(width: 10),
                    Text('Dark Mode'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: ThemeMode.system,
                child: Row(
                  children: [
                    Icon(Icons.settings_brightness),
                    SizedBox(width: 10),
                    Text('System Default'),
                  ],
                ),
              ),
            ],
          ),

          IconButton(
            icon: _isLoggingOut
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: _isLoggingOut ? null : _logout,
          ),
        ],
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() {
            _selectedIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'Chats',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'Users',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
