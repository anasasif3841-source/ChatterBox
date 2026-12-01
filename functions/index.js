
const admin = require("firebase-admin");
const http = require("node:http");

// Firebase credentials from Back4App Environment
const projectId = process.env.FIREBASE_PROJECT_ID;
const clientEmail = process.env.FIREBASE_CLIENT_EMAIL;

const privateKeyParts = [
  process.env.FIREBASE_PRIVATE_KEY_1,
  process.env.FIREBASE_PRIVATE_KEY_2,
  process.env.FIREBASE_PRIVATE_KEY_3,
];

if (!projectId || !clientEmail || privateKeyParts.some((part) => !part)) {
  console.error("Firebase credentials are missing.");
  process.exit(1);
}

const privateKey = privateKeyParts.join("").replace(/\\n/g, "\n");

try {
  admin.initializeApp({
    credential: admin.credential.cert({
      projectId,
      clientEmail,
      privateKey,
    }),
  });
} catch (error) {
  console.error("Firebase initialization failed:", error.message);
  process.exit(1);
}

const db = admin.firestore();
const messaging = admin.messaging();

const PORT = process.env.PORT || 8080;

const server = http.createServer((req, res) => {
  if (req.url === "/" || req.url === "/health") {
    res.writeHead(200, { "Content-Type": "application/json" });
    res.end(JSON.stringify({
      status: "running",
      service: "ChatterBox Notification Server",
    }));
    return;
  }

  res.writeHead(404);
  res.end("Not Found");
});

server.listen(PORT, "0.0.0.0", () => {
  console.log(`ChatterBox server running on port ${PORT}`);
});

let firstSnapshotReceived = false;

const unsubscribe = db.collectionGroup("messages").onSnapshot(
  async (snapshot) => {
    if (!firstSnapshotReceived) {
      firstSnapshotReceived = true;
      console.log("Firestore listener connected successfully.");
      return;
    }

    const newMessages = snapshot.docChanges()
      .filter((change) => change.type === "added");

    for (const change of newMessages) {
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

async function sendMessageNotification(messageDoc) {
  const messageData = messageDoc.data();

  if (!messageData || !messageData.senderId) return;

  const chatDocRef = messageDoc.ref.parent.parent;
  if (!chatDocRef) return;

  const chatSnapshot = await chatDocRef.get();
  if (!chatSnapshot.exists) return;

  const chatData = chatSnapshot.data();
  const senderId = messageData.senderId;
  const chatId = chatSnapshot.id;

  const members = Array.isArray(chatData.members)
    ? chatData.members
    : [];

  const recipients = members.filter((uid) => uid !== senderId);
  if (recipients.length === 0) return;

  const senderDoc = await db.collection("users").doc(senderId).get();
  const senderName = senderDoc.data()?.name || "Someone";

  const recipientDocs = await Promise.all(
    recipients.map((uid) => db.collection("users").doc(uid).get())
  );

  const tokens = [];
  const tokenOwners = [];

  recipientDocs.forEach((doc, index) => {
    const token = doc.data()?.fcmToken;
    if (token) {
      tokens.push(token);
      tokenOwners.push(recipients[index]);
    }
  });

  if (tokens.length === 0) return;

  let body = messageData.text?.trim() || "";

  if (!body && messageData.type === "image") {
    body = "📷 Sent you a photo.";
  }

  if (!body) body = "Sent you a message.";
  if (body.length > 150) body = body.substring(0, 150) + "...";

  const response = await messaging.sendEachForMulticast({
    tokens,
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
  });

  console.log(
    `Notifications: ${response.successCount} sent, ${response.failureCount} failed.`
  );

  const cleanupTasks = [];

  response.responses.forEach((result, index) => {
    if (!result.success) {
      const code = result.error?.code;

      if (
        code === "messaging/registration-token-not-registered" ||
        code === "messaging/invalid-registration-token"
      ) {
        cleanupTasks.push(
          db.collection("users").doc(tokenOwners[index]).update({
            fcmToken: admin.firestore.FieldValue.delete(),
          })
        );
      }

      console.error(
        `Notification failed for ${tokenOwners[index]}:`,
        result.error?.message
      );
    }
  });

  await Promise.all(cleanupTasks);
}

process.on("SIGTERM", () => {
  console.log("Stopping ChatterBox server...");
  unsubscribe();
  server.close(() => process.exit(0));
});
