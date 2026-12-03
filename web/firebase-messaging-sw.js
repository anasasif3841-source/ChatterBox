
// Handle notification clicks before loading Firebase Messaging.
self.addEventListener('notificationclick', (event) => {
  event.notification.close();

  const chatId = event.notification.data?.chatId || '';

  const targetUrl = chatId
    ? `/?chatId=${encodeURIComponent(chatId)}`
    : '/';

  event.waitUntil(
    clients.matchAll({
      type: 'window',
      includeUncontrolled: true
    }).then((windowClients) => {
      for (const client of windowClients) {
        if ('focus' in client) {
          client.navigate(targetUrl);
          return client.focus();
        }
      }

      return clients.openWindow(targetUrl);
    })
  );
});

// Load Firebase scripts.
importScripts(
  'https://www.gstatic.com/firebasejs/13.3.0/firebase-app-compat.js'
);

importScripts(
  'https://www.gstatic.com/firebasejs/13.3.0/firebase-messaging-compat.js'
);

// Firebase configuration.
firebase.initializeApp({
  apiKey: "AIzaSyB5uYZ2D-3aV6Zq85JRpPowDi1hpREgDgY",
  appId: "1:168798752464:web:eb064e116c667fc2ac18d5",
  messagingSenderId: "168798752464",
  projectId: "chatterbox-10523",
  authDomain: "chatterbox-10523.firebaseapp.com",
  storageBucket: "chatterbox-10523.firebasestorage.app",
  measurementId: "G-59J68CFWX1"
});

const messaging = firebase.messaging();

// Display background notifications.
messaging.onBackgroundMessage((payload) => {
  console.log('Background message received:', payload);

  const notificationTitle =
    payload.notification?.title || 'New Message';

  const notificationOptions = {
    body:
      payload.notification?.body ||
      'You have received a new message.',
    icon: '/icons/Icon-192.png',
    data: {
      chatId: payload.data?.chatId || '',
      url: '/'
    }
  };

  return self.registration.showNotification(
    notificationTitle,
    notificationOptions
  );
});
