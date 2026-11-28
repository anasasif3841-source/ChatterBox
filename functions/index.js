
const { onDocumentCreated } = require("firebase-functions/v2/firestore");
const { setGlobalOptions } = require("firebase-functions");
const logger = require("firebase-functions/logger");
const admin = require("firebase-admin");

admin.initializeApp();

setGlobalOptions({
  maxInstances: 10,
  region: "asia-east1",
});

exports.sendMessageNotification = onDocumentCreated(
  "chats/{chatId}/messages/{messageId}",
  async (event) => {
    try {
      const messageData = event.data.data();
      const chatId = event.params.chatId;

      if (!messageData) {
        logger.warn("Message data is missing.");
        return;
      }

      const senderId = messageData.senderId;
      const messageText = messageData.text || "";

      if (!senderId) {
        logger.warn("Sender ID is missing.");
        return;
      }

      const chatDoc = await admin
        .firestore()
        .collection("chats")
        .doc(chatId)
        .get();

      if (!chatDoc.exists) {
        logger.warn("Chat document not found.");
        return;
      }

      const chatData = chatDoc.data();
      const members = chatData.members || [];

      const recipients = members.filter(
        (uid) => uid !== senderId
      );

      if (recipients.length === 0) {
        logger.info("No notification recipients.");
        return;
      }

      const senderDoc = await admin
        .firestore()
        .collection("users")
        .doc(senderId)
        .get();

      const senderName =
        senderDoc.data()?.name || "Someone";

      const recipientDocs = await Promise.all(
        recipients.map((uid) =>
          admin.firestore()
            .collection("users")
            .doc(uid)
            .get()
        )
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

      if (tokens.length === 0) {
        logger.info("No FCM tokens found.");
        return;
      }

      let notificationBody = messageText.trim();

      if (!notificationBody) {
        notificationBody = "Sent you a message.";
      }

      if (notificationBody.length > 150) {
        notificationBody =
          notificationBody.substring(0, 150) + "...";
      }

      const response = await admin.messaging().sendEachForMulticast({
        tokens: tokens,
        notification: {
          title: senderName,
          body: notificationBody,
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

      logger.info("Notifications sent", {
        successCount: response.successCount,
        failureCount: response.failureCount,
      });

      const cleanupTasks = [];

      response.responses.forEach((result, index) => {
        if (!result.success) {
          const errorCode = result.error?.code;

          if (
            errorCode === "messaging/registration-token-not-registered" ||
            errorCode === "messaging/invalid-registration-token"
          ) {
            const uid = tokenOwners[index];

            cleanupTasks.push(
              admin.firestore()
                .collection("users")
                .doc(uid)
                .update({
                  fcmToken: admin.firestore.FieldValue.delete(),
                })
            );
          }

          logger.error("Notification failed", {
            userId: tokenOwners[index],
            error: result.error?.message,
          });
        }
      });

      await Promise.all(cleanupTasks);
    } catch (error) {
      logger.error("Message notification function failed", error);
    }
  }
);
