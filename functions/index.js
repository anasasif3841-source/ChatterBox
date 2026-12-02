
const http = require("node:http");

const { initializeApp, cert } = require("firebase-admin/app");
const {
  getFirestore,
  FieldValue,
} = require("firebase-admin/firestore");
const { getMessaging } = require("firebase-admin/messaging");

// Firebase credentials from Back4App Environment
const projectId = process.env.FIREBASE_PROJECT_ID;
const clientEmail = process.env.FIREBASE_CLIENT_EMAIL;

const privateKeyParts = [
  process.env.FIREBASE_PRIVATE_KEY_1,
  process.env.FIREBASE_PRIVATE_KEY_2,
  process.env.FIREBASE_PRIVATE_KEY_3,
];

if (
  !projectId ||
  !clientEmail ||
  privateKeyParts.some((part) => !part)
) {
  console.error("Firebase credentials are missing.");
  process.exit(1);
}

const privateKey = privateKeyParts.join("").replace(/\\n/g, "\n");

// Initialize Firebase Admin SDK
try {
  initializeApp({
    credential: cert({
      projectId,
      clientEmail,
      privateKey,
    }),
  });
} catch (error) {
  console.error("Firebase initialization failed:", error.message);
  process.exit(1);
}

const db = getFirestore();
const messaging = getMessaging();

const PORT = process.env.PORT || 8080;

// HTTP health check server
const server = http.createServer((req, res) => {
  if (req.url === "/" || req.url === "/health") {
    res.writeHead(200, {
      "Content-Type": "application/json",
    });

    res.end(
      JSON.stringify({
        status: "running",
        service: "ChatterBox Notification Server",
      })
    );

    return;
  }

  res.writeHead(404);
  res.end("Not Found");
});

server.listen(PORT, "0.0.0.0", () => {
  console.log(`ChatterBox server running on port ${PORT}`);
});

// Prevent duplicate notifications during this server session
let firstSnapshotReceived = false;
const processedMessagePaths = new Set();

const unsubscribe = db.collectionGroup("messages").onSnapshot(
  async (snapshot) => {
    if (!firstSnapshotReceived) {
      firstSnapshotReceived = true;
      console.log("Firestore message listener connected successfully.");
      return;
    }

    const newMessages = snapshot.docChanges().filter(
      (change) => change.type === "added"
    );

    for (const change of newMessages) {
      const messagePath = change.doc.ref.path;

      if (processedMessagePaths.has(messagePath)) {
        continue;
      }

      processedMessagePaths.add(messagePath);

      // Keep memory usage limited
      if (processedMessagePaths.size > 5000) {
        const oldestPath = processedMessagePaths.values().next().value;
        processedMessagePaths.delete(oldestPath);
      }

      try {
        await sendMessageNotification(change.doc);
      } catch (error) {
        console.error("Notification error:", error.message);
      }
    }
  },
  (error) => {
    console.error("Firestore listener failed:", error.message);
  }
);

// Send notification for a new chat message
async function sendMessageNotification(messageDoc) {
  const messageData = messageDoc.data();

  if (!messageData || !messageData.senderId) {
    return;
  }

  const chatDocRef = messageDoc.ref.parent.parent;

  if (!chatDocRef) {
    return;
  }

  const chatSnapshot = await chatDocRef.get();

  if (!chatSnapshot.exists) {
    return;
  }

  const chatData = chatSnapshot.data();

  if (!chatData) {
    return;
  }

  const senderId = messageData.senderId;
  const chatId = chatSnapshot.id;

  const members = Array.isArray(chatData.members)
    ? chatData.members
    : [];

  const recipients = members.filter(
    (uid) => uid !== senderId
  );

  if (recipients.length === 0) {
    return;
  }

  // Get sender profile
  const senderDoc = await db
    .collection("users")
    .doc(senderId)
    .get();

  const publicSenderDoc = await db
    .collection("publicProfiles")
    .doc(senderId)
    .get();

  const senderName =
    senderDoc.data()?.name ||
    publicSenderDoc.data()?.name ||
    "Someone";

  // Get recipient accounts
  const recipientDocs = await Promise.all(
    recipients.map((uid) =>
      db.collection("users").doc(uid).get()
    )
  );

  let body = messageData.text?.trim() || "";

  if (!body && messageData.type === "image") {
    body = "📷 Sent you a photo.";
  }

  if (!body) {
    body = "Sent you a message.";
  }

  if (body.length > 150) {
    body = body.substring(0, 150) + "...";
  }

  const notificationPayload = {
    notification: {
      title: senderName,
      body,
    },

    data: {
      chatId: String(chatId),
      senderId: String(senderId),
      type: "chat_message",
    },

    webpush: {
      notification: {
        icon: "/icons/Icon-192.png",
      },

      fcmOptions: {
        link: `/?chatId=${encodeURIComponent(chatId)}`,
      },
    },
  };

  // Send to each recipient using FID or legacy token
  const sendTasks = recipientDocs.map(async (recipientDoc, index) => {
    const uid = recipients[index];

    if (!recipientDoc.exists) {
      return;
    }

    const recipientData = recipientDoc.data() || {};

    const fid = recipientData.fcmInstallationId;
    const token = recipientData.fcmToken;

    // Prefer FID for newly registered app instances.
    // Keep token support for existing Android installations.
    const target = fid
      ? { fid }
      : token
        ? { token }
        : null;

    if (!target) {
      console.log(`No notification registration found for ${uid}.`);
      return;
    }

    try {
      const response = await messaging.send({
        ...notificationPayload,
        ...target,
      });

      console.log(
        `Notification sent to ${uid}: ${response}`
      );
    } catch (error) {
      console.error(
        `Notification failed for ${uid}:`,
        error.message
      );

      const errorCode = error.code;

      // Remove invalid FID
      if (
        fid &&
        errorCode === "messaging/installation-id-not-registered"
      ) {
        await db.collection("users").doc(uid).update({
          fcmInstallationId: FieldValue.delete(),
          installationIdUpdatedAt: FieldValue.delete(),
        });

        console.log(`Invalid FID removed for ${uid}.`);
      }

      // Remove invalid legacy FCM token
      if (
        token &&
        (
          errorCode === "messaging/registration-token-not-registered" ||
          errorCode === "messaging/invalid-registration-token"
        )
      ) {
        await db.collection("users").doc(uid).update({
          fcmToken: FieldValue.delete(),
          tokenUpdatedAt: FieldValue.delete(),
        });

        console.log(`Invalid FCM token removed for ${uid}.`);
      }
    }
  });

  await Promise.all(sendTasks);
}

// Graceful shutdown
process.on("SIGTERM", () => {
  console.log("Stopping ChatterBox notification server...");

  unsubscribe();

  server.close(() => {
    process.exit(0);
  });
});
