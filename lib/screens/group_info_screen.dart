
import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../services/chat_service.dart';
import '../services/user_service.dart';

class GroupInfoScreen extends StatefulWidget {
  final String chatId;

  const GroupInfoScreen({
    super.key,
    required this.chatId,
  });

  @override
  State<GroupInfoScreen> createState() => _GroupInfoScreenState();
}

class _GroupInfoScreenState extends State<GroupInfoScreen> {
  final ChatService _chatService = ChatService();
  final UserService _userService = UserService();

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

  void _showError(Object error) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Operation failed: $error')),
    );
  }

  Future<void> _renameGroup(String oldName) async {
    final controller = TextEditingController(text: oldName);

    final newName = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Change Group Name'),
        content: TextField(
          controller: controller,
          maxLength: 50,
          decoration: const InputDecoration(
            labelText: 'Group Name',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogContext, controller.text.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (newName == null || newName.isEmpty) return;

    if (newName.length > 50) {
      _showError('Group name cannot exceed 50 characters.');
      return;
    }

    try {
      await _chatService.updateGroupName(
        chatId: widget.chatId,
        groupName: newName,
      );
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _addMembers(List<String> currentMembers) async {
    final selectedUsers = <String>{};
    String searchText = '';
    bool loading = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Add Members'),
              content: SizedBox(
                width: 400,
                height: 400,
                child: Column(
                  children: [
                    TextField(
                      decoration: const InputDecoration(
                        hintText: 'Search users...',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (value) {
                        setDialogState(() {
                          searchText = value.trim();
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: StreamBuilder<
                          QuerySnapshot<Map<String, dynamic>>>(
                        stream: _userService.searchUsers(searchText),
                        builder: (context, snapshot) {
                          if (snapshot.hasError) {
                            return const Center(
                              child: Text('Unable to load users.'),
                            );
                          }

                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }

                          final users = snapshot.data?.docs ?? [];

                          final availableUsers = users.where((doc) {
                            return doc.id != _uid &&
                                !currentMembers.contains(doc.id);
                          }).toList();

                          if (availableUsers.isEmpty) {
                            return const Center(
                              child: Text('No new users found.'),
                            );
                          }

                          return ListView.builder(
                            itemCount: availableUsers.length,
                            itemBuilder: (context, index) {
                              final user = availableUsers[index];
                              final data = user.data();

                              final name =
                                  data['name']?.toString().trim().isNotEmpty ==
                                          true
                                      ? data['name'].toString()
                                      : 'Unknown User';

                              final photoUrl =
                                  data['photoUrl']?.toString() ?? '';

                              final isSelected =
                                  selectedUsers.contains(user.id);

                              return CheckboxListTile(
                                value: isSelected,
                                title: Text(name),
                                subtitle: Text(
                                  data['status']?.toString() ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                secondary: _buildAvatar(
                                  name: name,
                                  photoUrl: photoUrl,
                                  radius: 21,
                                ),
                                onChanged: loading
                                    ? null
                                    : (value) {
                                        setDialogState(() {
                                          if (value == true) {
                                            selectedUsers.add(user.id);
                                          } else {
                                            selectedUsers.remove(user.id);
                                          }
                                        });
                                      },
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: loading
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: loading || selectedUsers.isEmpty
                      ? null
                      : () async {
                          setDialogState(() => loading = true);

                          try {
                            await _chatService.addGroupMembers(
                              chatId: widget.chatId,
                              memberIds: selectedUsers.toList(),
                            );

                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext);
                            }
                          } catch (e) {
                            if (dialogContext.mounted) {
                              setDialogState(() => loading = false);
                            }
                            _showError(e);
                          }
                        },
                  child: loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : const Text('Add'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _removeMember(
    String memberId,
    String memberName,
    List<String> admins,
  ) async {
    if (admins.contains(memberId) && admins.length <= 1) {
      _showError('The last admin cannot be removed.');
      return;
    }

    final confirm = await _confirm(
      'Remove Member',
      'Remove $memberName from this group?',
    );

    if (!confirm) return;

    try {
      await _chatService.removeGroupMember(
        chatId: widget.chatId,
        memberId: memberId,
      );
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _changeAdminStatus(
    String memberId,
    String memberName,
    bool isCurrentlyAdmin,
    List<String> admins,
  ) async {
    if (isCurrentlyAdmin && admins.length <= 1) {
      _showError('A group must have at least one admin.');
      return;
    }

    final action = isCurrentlyAdmin ? 'Remove Admin' : 'Make Admin';

    final confirm = await _confirm(
      action,
      isCurrentlyAdmin
          ? 'Remove admin privileges from $memberName?'
          : 'Make $memberName a group admin?',
    );

    if (!confirm) return;

    try {
      if (isCurrentlyAdmin) {
        await _chatService.removeGroupAdmin(
          chatId: widget.chatId,
          memberId: memberId,
        );
      } else {
        await _chatService.makeGroupAdmin(
          chatId: widget.chatId,
          memberId: memberId,
        );
      }
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _leaveGroup(List<String> admins) async {
    if (admins.contains(_uid) && admins.length <= 1) {
      _showError(
        'You are the last admin. Make another member an admin before leaving.',
      );
      return;
    }

    final confirm = await _confirm(
      'Leave Group',
      'Are you sure you want to leave this group?',
    );

    if (!confirm) return;

    try {
      await _chatService.leaveGroup(widget.chatId);

      if (!mounted) return;

      Navigator.pop(context);
      Navigator.pop(context);
    } catch (e) {
      _showError(e);
    }
  }

  Future<bool> _confirm(String title, String message) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );

    return result == true;
  }

  Widget _buildAvatar({
    required String name,
    required String photoUrl,
    double radius = 24,
  }) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: Colors.blue.shade100,
      backgroundImage:
          photoUrl.startsWith('https://') ||
                  photoUrl.startsWith('http://')
              ? NetworkImage(photoUrl)
              : null,
      child: photoUrl.startsWith('https://') ||
              photoUrl.startsWith('http://')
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

  Widget _buildMemberTile(
    String memberId,
    List<String> admins,
    bool isAdmin,
  ) {
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: _userService.getPublicProfile(memberId),
      builder: (context, userSnapshot) {
        if (userSnapshot.connectionState == ConnectionState.waiting) {
          return const ListTile(
            leading: CircleAvatar(
              child: Icon(Icons.person),
            ),
            title: Text('Loading member...'),
          );
        }

        final userData = userSnapshot.data?.data() ?? {};

        final name = userData['name']?.toString().trim().isNotEmpty == true
            ? userData['name'].toString()
            : 'Unknown User';

        final photoUrl = userData['photoUrl']?.toString() ?? '';
        final memberIsAdmin = admins.contains(memberId);
        final isCurrentUser = memberId == _uid;

        return ListTile(
          leading: _buildAvatar(
            name: name,
            photoUrl: photoUrl,
          ),
          title: Text(name),
          subtitle: Text(
            memberIsAdmin
                ? 'Group Admin'
                : userData['status']?.toString().isNotEmpty == true
                    ? userData['status'].toString()
                    : 'Group Member',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: isAdmin && !isCurrentUser
              ? PopupMenuButton<String>(
                  onSelected: (action) {
                    if (action == 'admin') {
                      _changeAdminStatus(
                        memberId,
                        name,
                        memberIsAdmin,
                        admins,
                      );
                    } else if (action == 'remove') {
                      _removeMember(memberId, name, admins);
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem<String>(
                      value: 'admin',
                      child: Row(
                        children: [
                          Icon(
                            memberIsAdmin
                                ? Icons.remove_moderator
                                : Icons.admin_panel_settings,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            memberIsAdmin
                                ? 'Remove Admin'
                                : 'Make Admin',
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuItem<String>(
                      value: 'remove',
                      child: Row(
                        children: [
                          Icon(
                            Icons.person_remove,
                            color: Colors.red,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Remove Member',
                            style: TextStyle(color: Colors.red),
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : isCurrentUser
                  ? const Text('You')
                  : null,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Group Information'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('chats')
            .doc(widget.chatId)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Text('Unable to load group information.'),
            );
          }

          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          final document = snapshot.data;

          if (document == null || !document.exists) {
            return const Center(
              child: Text('Group not found.'),
            );
          }

          final data = document.data() ?? {};

          final groupName =
              data['groupName']?.toString() ?? 'Unnamed Group';

          final members = List<String>.from(data['members'] ?? []);
          final admins = List<String>.from(data['admins'] ?? []);

          final isAdmin = admins.contains(_uid);

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const CircleAvatar(
                radius: 42,
                backgroundColor: Colors.blue,
                child: Icon(
                  Icons.groups,
                  size: 45,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: Text(
                  groupName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Center(
                child: Text(
                  '${members.length} members',
                  style: const TextStyle(color: Colors.grey),
                ),
              ),
              if (isAdmin) ...[
                const SizedBox(height: 12),
                Center(
                  child: TextButton.icon(
                    onPressed: () => _renameGroup(groupName),
                    icon: const Icon(Icons.edit),
                    label: const Text('Change Group Name'),
                  ),
                ),
              ],
              const Divider(height: 30),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Members',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (isAdmin)
                    IconButton(
                      onPressed: () => _addMembers(members),
                      icon: const Icon(
                        Icons.person_add,
                        color: Colors.blue,
                      ),
                      tooltip: 'Add Members',
                    ),
                ],
              ),
              ...members.map(
                (memberId) => _buildMemberTile(
                  memberId,
                  admins,
                  isAdmin,
                ),
              ),
              const Divider(height: 30),
              ListTile(
                leading: const Icon(
                  Icons.logout,
                  color: Colors.red,
                ),
                title: const Text(
                  'Leave Group',
                  style: TextStyle(color: Colors.red),
                ),
                onTap: () => _leaveGroup(admins),
              ),
            ],
          );
        },
      ),
    );
  }
}
