
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class UserService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  Future<void> saveUserProfile(User user, {String? name}) async {
    final userRef = _users.doc(user.uid);
    final userDoc = await userRef.get();

    final existingData = userDoc.data() ?? {};

    final userName = name?.trim().isNotEmpty == true
        ? name!.trim()
        : user.displayName?.trim().isNotEmpty == true
            ? user.displayName!.trim()
            : (existingData['name'] as String?) ?? '';

    final data = <String, dynamic>{
      'uid': user.uid,
      'name': userName,
      'email': user.email ?? existingData['email'] ?? '',
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (user.photoURL != null && user.photoURL!.isNotEmpty) {
      data['photoUrl'] = user.photoURL;
    } else if (!userDoc.exists) {
      data['photoUrl'] = '';
    }

    if (!userDoc.exists) {
      data['status'] = 'Hey there! I am using ChatterBox.';
      data['isOnline'] = true;
      data['createdAt'] = FieldValue.serverTimestamp();
    }

    await userRef.set(data, SetOptions(merge: true));
  }

  Future<void> updateUserStatus(String uid, String status) async {
    final cleanStatus = status.trim();

    if (cleanStatus.length > 100) {
      throw Exception('Status cannot exceed 100 characters.');
    }

    await _users.doc(uid).update({
      'status': cleanStatus,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateOnlineStatus(String uid, bool isOnline) async {
    final data = <String, dynamic>{
      'isOnline': isOnline,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (!isOnline) {
      data['lastSeen'] = FieldValue.serverTimestamp();
    }

    await _users.doc(uid).update(data);
  }

  Future<void> setOnline(String uid) async {
    await updateOnlineStatus(uid, true);
  }

  Future<void> setOffline(String uid) async {
    await updateOnlineStatus(uid, false);
  }

  Future<void> saveFcmToken(String uid, String token) async {
    if (token.trim().isEmpty) return;

    await _users.doc(uid).set({
      'fcmToken': token,
      'tokenUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<DocumentSnapshot<Map<String, dynamic>>> getUser(String uid) {
    return _users.doc(uid).get();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> searchUsers(
    String searchText,
  ) {
    final query = searchText.trim();

    if (query.isEmpty) {
      return _users.snapshots();
    }

    return _users
        .orderBy('name')
        .startAt([query])
        .endAt(['$query\uf8ff'])
        .snapshots();
  }
}
