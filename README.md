# ChatterBox – Real-Time Chat Application

ChatterBox is a real-time messaging application built with Flutter and Firebase. It allows users to communicate through private and group chats with instant message updates.

## Features

### Authentication and User Profiles
- Email and password authentication.
- User profile with name and email.
- Online and offline status.
- Last seen information.

### Private Chat
- Start one-to-one conversations.
- Send and receive messages in real time.
- Message timestamps.
- Read receipts.
- Unread message counts.

### Group Chat
- Create group conversations.
- Add and remove group members.
- Group administrator controls.
- Real-time group messaging.

### Additional Features
- Typing indicators.
- Message replies.
- Message reactions.
- Delete sent messages.
- Older message pagination.
- FCM token registration.

### Image Sharing
- Select images from the device.
- Preview selected images before sending.

**Note:** Image upload and sending are not fully implemented because Firebase Storage requires the paid Blaze plan for this project.

### Push Notifications
- Firebase Cloud Messaging integration.
- FCM token registration and storage in Firestore.
- Notification handling code.

**Note:** Automatic notifications for new messages require a backend service, such as Firebase Cloud Functions. This functionality is not fully deployed on the Firebase Spark free plan.

## Technology Stack

| Technology | Purpose |
|---|---|
| Flutter | Application development |
| Dart | Programming language |
| Firebase Authentication | User authentication |
| Cloud Firestore | Real-time database |
| Firebase Cloud Messaging | Push notification integration |
| Firebase Storage | Image upload integration |
| Riverpod | State management dependency |
| image_picker | Image selection |

## Project Architecture

```text
lib/
├── main.dart
├── firebase_options.dart
│
├── screens/
│   ├── home_screen.dart
│   ├── chats_screen.dart
│   ├── chat_screen.dart
│   ├── users_screen.dart
│   ├── profile_screen.dart
│   ├── create_group_screen.dart
│   └── group_info_screen.dart
│
└── services/
    ├── chat_service.dart
    ├── user_service.dart
    └── notification_service.dart

web/
└── firebase-messaging-sw.js
```

## Firebase Database Structure

The application uses Cloud Firestore with the following main collections:

```text
users/
  userId/
    name
    email
    photoUrl
    status
    isOnline
    lastSeen
    fcmToken

chats/
  chatId/
    members
    type
    groupName
    admins
    lastMessage
    lastMessageAt
    unreadCounts
    typing

    messages/
      messageId/
        senderId
        text
        createdAt
        readBy
        replyTo
        replyText
        reactions
```

## Installation and Setup

### Requirements
- Flutter SDK
- Dart SDK
- Android Studio or Android SDK
- Visual Studio Code
- Firebase account

### 1. Clone the Repository

```bash
git clone (https://github.com/anasasif3841-source/ChatterBox)
cd chatterbox
```

### 2. Install Dependencies

```bash
flutter pub get
```

### 3. Configure Firebase

Create a Firebase project and configure:

- Firebase Authentication
- Cloud Firestore
- Firebase Cloud Messaging

Generate Firebase configuration for your own project using FlutterFire CLI:

```bash
dart pub global activate flutterfire_cli
flutterfire configure
```

Make sure your Firestore security rules are configured before testing.

### 4. Run the Application

```bash
flutter run
```

To run on Chrome:

```bash
flutter run -d chrome
```

## Build Release APK

```bash
flutter build apk --release
```

The APK will be generated at:

```text
build/app/outputs/flutter-apk/app-release.apk
```

## Project Status

| Feature | Status |
|---|---|
| Email Authentication | Implemented |
| User Profiles | Implemented |
| Private Chat | Implemented |
| Group Chat | Implemented |
| Read Receipts | Implemented |
| Unread Counts | Implemented |
| Typing Indicator | Implemented |
| Online / Last Seen | Implemented |
| Message Replies | Implemented |
| Message Reactions | Implemented |
| Message Pagination | Implemented |
| Image Selection and Preview | Implemented |
| Image Upload and Sending | Pending |
| FCM Token Registration | Implemented |
| Automatic Push Notifications | Pending backend deployment |

## Security

- Firebase Authentication is used to identify users.
- Firestore security rules restrict chat access to chat members.
- Group administration permissions are controlled through Firestore rules.
- Never upload private service account keys or other secret credentials to GitHub.

## Future Improvements

- Complete image upload and sharing.
- Deploy a backend for automatic push notifications.
- Improve notification navigation.
- Complete final testing on Android devices.
- Add further user interface improvements.

## Firestore Security Rules Testing

Firestore Security Rules were tested using Firebase Emulator and
`@firebase/rules-unit-testing`.

**Test Results:**

| Test Case | Result |
|---|---|
| Unauthenticated user cannot read private data | PASS |
| User can read their own private data | PASS |
| Non-member cannot read chat messages | PASS |
| Non-member cannot create chat messages | PASS |
| Normal group member cannot change group members | PASS |
| Group member can read chat messages | PASS |

**Summary:**
- Total Tests: 6
- Passed: 6
- Failed: 0

**Testing Command:**

`firebase.cmd emulators:exec --only firestore --project chatterbox-10523 "node --test firestore.rules.test.mjs"`

All six automated tests completed successfully.
### Security Test Evidence

![Firestore Security Tests](screenshots/firestore-tests.png)
## 🎥 Demo Video

Watch the 2–3 minute demonstration of ChatterBox:

[▶ Watch ChatterBox Demo Video](https://drive.google.com/file/d/1ioEAd5Q9vbOGzyN0HnAxt2hzqlmvWu_u/view?usp=sharing)
## Author

**Muhammad Anas**

Flutter App Development Intern

## Acknowledgement

Developed as part of a software development internship project to practice Flutter, Firebase, real-time communication, and mobile application development.
