
import { readFileSync } from "node:fs";
import { before, after, beforeEach, test } from "node:test";
import { initializeTestEnvironment, assertSucceeds, assertFails } from "@firebase/rules-unit-testing";
import {
  doc,
  getDoc,
  setDoc,
  updateDoc,
  collection,
  addDoc,
} from "firebase/firestore";

let testEnv;

before(async () => {
  const rules = readFileSync("firestore.rules", "utf8");

  testEnv = await initializeTestEnvironment({
    projectId: "chatterbox-10523",
    firestore: {
      host: "127.0.0.1",
      port: 8081,
      rules,
    },
  });
});

after(async () => {
  await testEnv.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();

    await setDoc(doc(db, "users/user1"), {
      uid: "user1",
      email: "user1@example.com",
    });

    await setDoc(doc(db, "users/admin1"), {
      uid: "admin1",
      email: "admin1@example.com",
    });

    await setDoc(doc(db, "users/member1"), {
      uid: "member1",
      email: "member1@example.com",
    });

    await setDoc(doc(db, "publicProfiles/admin1"), {
      uid: "admin1",
      name: "Admin",
    });

    await setDoc(doc(db, "publicProfiles/member1"), {
      uid: "member1",
      name: "Member",
    });

    await setDoc(doc(db, "chats/group1"), {
      type: "group",
      groupName: "Test Group",
      createdBy: "admin1",
      members: ["admin1", "member1"],
      admins: ["admin1"],
      unreadCounts: {
        admin1: 0,
        member1: 0,
      },
      typing: {
        admin1: false,
        member1: false,
      },
      lastMessage: "",
      lastMessageAt: new Date(),
      createdAt: new Date(),
      updatedAt: new Date(),
    });

    await setDoc(doc(db, "chats/group1/messages/message1"), {
      senderId: "admin1",
      text: "Hello",
      type: "text",
      readBy: ["admin1"],
      createdAt: new Date(),
    });
  });
});

// TEST 1: Unauthenticated user cannot read private user data.
test("unauthenticated cannot read private user data", async () => {
  const db = testEnv.unauthenticatedContext().firestore();

  await assertFails(getDoc(doc(db, "users/user1")));
});

// TEST 2: User can read own private data.
test("user can read own private data", async () => {
  const db = testEnv.authenticatedContext("user1").firestore();

  await assertSucceeds(getDoc(doc(db, "users/user1")));
});

// TEST 3: Non-member cannot read group message.
test("non-member cannot read group message", async () => {
  const db = testEnv.authenticatedContext("user1").firestore();

  await assertFails(
    getDoc(doc(db, "chats/group1/messages/message1"))
  );
});

// TEST 4: Non-member cannot create message.
test("non-member cannot create message", async () => {
  const db = testEnv.authenticatedContext("user1").firestore();

  await assertFails(
    addDoc(collection(db, "chats/group1/messages"), {
      senderId: "user1",
      text: "Not allowed",
      type: "text",
      readBy: ["user1"],
      createdAt: new Date(),
    })
  );
});

// TEST 5: Normal group member cannot change group members.
test("normal group member cannot change group members", async () => {
  const db = testEnv.authenticatedContext("member1").firestore();

  await assertFails(
    updateDoc(doc(db, "chats/group1"), {
      members: ["admin1", "member1", "user1"],
    })
  );
});

// TEST 6: Group member can read message.
test("group member can read message", async () => {
  const db = testEnv.authenticatedContext("member1").firestore();

  await assertSucceeds(
    getDoc(doc(db, "chats/group1/messages/message1"))
  );
});

// TEST 7: Group admin can add a member.
test("group admin can add group member", async () => {
  const db = testEnv.authenticatedContext("admin1").firestore();

  await assertSucceeds(
    updateDoc(doc(db, "chats/group1"), {
      members: ["admin1", "member1", "user1"],
      unreadCounts: {
        admin1: 0,
        member1: 0,
        user1: 0,
      },
      typing: {
        admin1: false,
        member1: false,
        user1: false,
      },
    })
  );
});

// TEST 8: Member can update own typing status.
test("member can update own typing status", async () => {
  const db = testEnv.authenticatedContext("member1").firestore();

  await assertSucceeds(
    updateDoc(doc(db, "chats/group1"), {
      typing: {
        admin1: false,
        member1: true,
      },
    })
  );
});

// TEST 9: Member cannot update another member typing status.
test("member cannot update another member typing status", async () => {
  const db = testEnv.authenticatedContext("member1").firestore();

  await assertFails(
    updateDoc(doc(db, "chats/group1"), {
      typing: {
        admin1: true,
        member1: false,
      },
    })
  );
});

// TEST 10: Member can add own reaction.
test("member can add own reaction", async () => {
  const db = testEnv.authenticatedContext("member1").firestore();

  await assertSucceeds(
    updateDoc(doc(db, "chats/group1/messages/message1"), {
      reactions: {
        member1: "👍",
      },
    })
  );
});

// TEST 11: Member cannot add reaction for another user.
test("member cannot add reaction for another user", async () => {
  const db = testEnv.authenticatedContext("member1").firestore();

  await assertFails(
    updateDoc(doc(db, "chats/group1/messages/message1"), {
      reactions: {
        admin1: "👍",
      },
    })
  );
});

// TEST 12: Empty group name is rejected.
test("empty group name is rejected", async () => {
  const db = testEnv.authenticatedContext("admin1").firestore();

  await assertFails(
    updateDoc(doc(db, "chats/group1"), {
      groupName: "",
    })
  );
});
