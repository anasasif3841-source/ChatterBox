
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared UserService provider for the entire app.
final userServiceProvider = Provider<UserService>((ref) {
  return UserService();
});

class UserService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  CollectionReference<Map<String, dynamic>> get _publicProfiles =>
      _firestore.collection('publicProfiles');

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

    await publicRef.set({
      'uid': user.uid,
      'name': userName,
      'photoUrl': photoUrl,
      'status': existingStatus,
      'isOnline': publicData['isOnline'] ?? true,
      'updatedAt': FieldValue.serverTimestamp(),
      if (!publicDoc.exists)
        'createdAt': FieldValue.serverTimestamp(),
      if (publicData['lastSeen'] != null)
        'lastSeen': publicData['lastSeen']
      else if (privateData['lastSeen'] != null)
        'lastSeen': privateData['lastSeen'],
    }, SetOptions(merge: true));

    await privateRef.set({
      'uid': user.uid,
      'email': user.email ?? privateData['email'] ?? '',
      'updatedAt': FieldValue.serverTimestamp(),
      if (!privateDoc.exists)
        'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Update name and description in the public profile.
  /// This avoids writing to the private users collection during profile editing.
  Future<void> updateProfileDetails(
    String uid, {
    required String name,
    required String status,
  }) async {
    _requireCurrentUser(uid);

    final cleanName = name.trim();
    final cleanStatus = status.trim();

    if (cleanName.isEmpty) {
      throw Exception('Name cannot be empty.');
    }

    if (cleanName.length > 50) {
      throw Exception('Name cannot exceed 50 characters.');
    }

    if (cleanStatus.length > 100) {
      throw Exception('Status cannot exceed 100 characters.');
    }

    await _publicProfiles.doc(uid).set({
      'uid': uid,
      'name': cleanName,
      'status': cleanStatus,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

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

  Future<void> updateProfilePhoto(String uid, String photoUrl) async {
    final user = _requireCurrentUser(uid);
    final cleanUrl = photoUrl.trim();

    if (!cleanUrl.startsWith('https://')) {
      throw Exception('Invalid profile picture URL.');
    }

    await _ensurePublicProfile(user);

    await _publicProfiles.doc(uid).set({
      'photoUrl': cleanUrl,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> _ensurePublicProfile(User user) async {
    final profileRef = _publicProfiles.doc(user.uid);
    final profileDoc = await profileRef.get();

    if (!profileDoc.exists) {
      await saveUserProfile(user);
    }
  }

  Future<void> updateUserStatus(String uid, String status) async {
    final user = _requireCurrentUser(uid);
    final cleanStatus = status.trim();

    if (cleanStatus.length > 100) {
      throw Exception('Status cannot exceed 100 characters.');
    }

    await _ensurePublicProfile(user);

    await _publicProfiles.doc(uid).set({
      'status': cleanStatus,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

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

    await _publicProfiles.doc(uid).set(
      data,
      SetOptions(merge: true),
    );
  }

  Future<void> setOnline(String uid) async {
    await updateOnlineStatus(uid, true);
  }

  Future<void> setOffline(String uid) async {
    await updateOnlineStatus(uid, false);
  }

  Future<DocumentSnapshot<Map<String, dynamic>>> getUser(String uid) {
    return _users.doc(uid).get();
  }

  Future<DocumentSnapshot<Map<String, dynamic>>> getPublicProfile(String uid) {
    return _publicProfiles.doc(uid).get();
  }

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
