
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class UserService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Private user information
  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  // Public profile information
  CollectionReference<Map<String, dynamic>> get _publicProfiles =>
      _firestore.collection('publicProfiles');

  // Verify currently signed-in user
  User _requireCurrentUser(String uid) {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw Exception('User is not logged in.');
    }

    if (user.uid != uid) {
      throw Exception('You can only update your own profile.');
    }

    return user;
  }

  // Save or update user profile
  Future<void> saveUserProfile(User user, {String? name}) async {
    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null || currentUser.uid != user.uid) {
      throw Exception('You can only save your own profile.');
    }

    final privateRef = _users.doc(user.uid);
    final publicRef = _publicProfiles.doc(user.uid);

    final results = await Future.wait([
      privateRef.get(),
      publicRef.get(),
    ]);

    final privateDoc = results[0];
    final publicDoc = results[1];

    final privateData = privateDoc.data() ?? {};
    final publicData = publicDoc.data() ?? {};

    // Preserve existing profile information
    final existingPublicName =
        publicData['name'] is String ? publicData['name'] as String : '';

    final existingPrivateName =
        privateData['name'] is String ? privateData['name'] as String : '';

    final existingPublicPhoto =
        publicData['photoUrl'] is String
            ? publicData['photoUrl'] as String
            : '';

    final existingPrivatePhoto =
        privateData['photoUrl'] is String
            ? privateData['photoUrl'] as String
            : '';

    final userName = name?.trim().isNotEmpty == true
        ? name!.trim()
        : user.displayName?.trim().isNotEmpty == true
            ? user.displayName!.trim()
            : existingPublicName.isNotEmpty
                ? existingPublicName
                : existingPrivateName;

    final photoUrl = user.photoURL?.isNotEmpty == true
        ? user.photoURL!
        : existingPublicPhoto.isNotEmpty
            ? existingPublicPhoto
            : existingPrivatePhoto;

    final existingStatus = publicData['status'] ??
        privateData['status'] ??
        'Hey there! I am using ChatterBox.';

    // Create/update public profile FIRST
    await publicRef.set({
      'uid': user.uid,
      'name': userName,
      'photoUrl': photoUrl,
      'status': existingStatus,
      'isOnline': true,
      'updatedAt': FieldValue.serverTimestamp(),
      if (!publicDoc.exists)
        'createdAt': FieldValue.serverTimestamp(),
      if (publicData['lastSeen'] != null)
        'lastSeen': publicData['lastSeen']
      else if (privateData['lastSeen'] != null)
        'lastSeen': privateData['lastSeen'],
    }, SetOptions(merge: true));

    // Save private information
    await privateRef.set({
      'uid': user.uid,
      'email': user.email ?? privateData['email'] ?? '',
      'updatedAt': FieldValue.serverTimestamp(),
      if (!privateDoc.exists)
        'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // NEW: Save Firebase Installation ID (FID)
  Future<void> saveFcmInstallationId(
    String uid,
    String installationId,
  ) async {
    final cleanId = installationId.trim();

    if (cleanId.isEmpty) return;

    final user = _requireCurrentUser(uid);
    final privateRef = _users.doc(uid);
    final privateDoc = await privateRef.get();

    if (!privateDoc.exists) {
      await saveUserProfile(user);
    }

    await privateRef.set({
      'fcmInstallationId': cleanId,
      'installationIdUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // OLD: Save FCM token privately (kept for compatibility)
  Future<void> saveFcmToken(String uid, String token) async {
    if (token.trim().isEmpty) return;

    final user = _requireCurrentUser(uid);
    final privateRef = _users.doc(uid);
    final privateDoc = await privateRef.get();

    if (!privateDoc.exists) {
      await saveUserProfile(user);
    }

    await privateRef.set({
      'fcmToken': token,
      'tokenUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // NEW: Update profile picture URL in public profile
  Future<void> updateProfilePhoto(String uid, String photoUrl) async {
    final user = _requireCurrentUser(uid);

    final cleanUrl = photoUrl.trim();

    if (!cleanUrl.startsWith('https://')) {
      throw Exception('Invalid profile picture URL.');
    }

    await _ensurePublicProfile(user);

    await _publicProfiles.doc(uid).update({
      'photoUrl': cleanUrl,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  // Ensure public profile exists before updating
  Future<void> _ensurePublicProfile(User user) async {
    final profileRef = _publicProfiles.doc(user.uid);
    final profileDoc = await profileRef.get();

    if (!profileDoc.exists) {
      await saveUserProfile(user);
    }
  }

  // Update user's status
  Future<void> updateUserStatus(String uid, String status) async {
    final user = _requireCurrentUser(uid);
    final cleanStatus = status.trim();

    if (cleanStatus.length > 100) {
      throw Exception('Status cannot exceed 100 characters.');
    }

    await _ensurePublicProfile(user);

    await _publicProfiles.doc(uid).update({
      'status': cleanStatus,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  // Update online/offline status
  Future<void> updateOnlineStatus(String uid, bool isOnline) async {
    final user = _requireCurrentUser(uid);

    await _ensurePublicProfile(user);

    final data = <String, dynamic>{
      'isOnline': isOnline,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (!isOnline) {
      data['lastSeen'] = FieldValue.serverTimestamp();
    }

    await _publicProfiles.doc(uid).update(data);
  }

  // Set user online
  Future<void> setOnline(String uid) async {
    await updateOnlineStatus(uid, true);
  }

  // Set user offline
  Future<void> setOffline(String uid) async {
    await updateOnlineStatus(uid, false);
  }

  // Get private user document
  Future<DocumentSnapshot<Map<String, dynamic>>> getUser(String uid) {
    return _users.doc(uid).get();
  }

  // Get public profile document
  Future<DocumentSnapshot<Map<String, dynamic>>> getPublicProfile(String uid) {
    return _publicProfiles.doc(uid).get();
  }

  // Search public profiles
  Stream<QuerySnapshot<Map<String, dynamic>>> searchUsers(String searchText) {
    final query = searchText.trim();

    if (query.isEmpty) {
      return _publicProfiles.snapshots();
    }

    return _publicProfiles
        .orderBy('name')
        .startAt([query])
        .endAt(['$query\uf8ff'])
        .snapshots();
  }
}
