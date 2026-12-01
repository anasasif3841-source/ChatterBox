
import { readFileSync } from 'node:fs';
import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} from '@firebase/rules-unit-testing';

import {
  doc,
  getDoc,
  setDoc,
  updateDoc,
} from 'firebase/firestore';

import {
  before,
  after,
  test,
} from 'node:test';

const PROJECT_ID = 'chatterbox-10523';

let testEnv;

before(async () => {
  const rules = readFileSync('firestore.rules', 'utf8');

  testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,
    firestore: {
      host: '127.0.0.1',
      port: 8081,
      rules,
    },
  });

  // Test data setup without security restrictions.
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();

    await setDoc(doc(db, 'users/user1'), {
      uid: 'user1',
      email: 'user1@example.com',
    });

    await setDoc(doc(db, 'chats/group1'), {
      chatId: 'group1',
      type: 'group',
      groupName: 'Test Group',
      members: ['admin1', 'member1'],
      admins: ['admin1'],
      createdBy: 'admin1',
    });

    await setDoc(
      doc(db, 'chats/group1/messages/message1'),
      {
        messageId: 'message1',
        senderId: 'admin1',
        text: 'Hello',
        type: 'text',
        readBy: ['admin1'],
      }
    );
  });
});

after(async () => {
  if (testEnv) {
    await testEnv.cleanup();
  }
});

// TEST 1: Unauthenticated user cannot read private data.
test('Unauthenticated user cannot read private user data', async () => {
  const db = testEnv.unauthenticatedContext().firestore();

  await assertFails(
    getDoc(doc(db, 'users/user1'))
  );
});

// TEST 2: User can read their own private data.
test('User can read their own private data', async () => {
  const db = testEnv.authenticatedContext('user1').firestore();

  await assertSucceeds(
    getDoc(doc(db, 'users/user1'))
  );
});

// TEST 3: Non-member cannot read chat messages.
test('Non-member cannot read chat messages', async () => {
  const db = testEnv.authenticatedContext('outsider').firestore();

  await assertFails(
    getDoc(doc(db, 'chats/group1/messages/message1'))
  );
});

// TEST 4: Non-member cannot send messages.
test('Non-member cannot create chat messages', async () => {
  const db = testEnv.authenticatedContext('outsider').firestore();

  await assertFails(
    setDoc(doc(db, 'chats/group1/messages/outsiderMessage'), {
      messageId: 'outsiderMessage',
      senderId: 'outsider',
      text: 'Unauthorized message',
      type: 'text',
      readBy: ['outsider'],
    })
  );
});

// TEST 5: Group member cannot change group members.
test('Normal group member cannot change group members', async () => {
  const db = testEnv.authenticatedContext('member1').firestore();

  await assertFails(
    updateDoc(doc(db, 'chats/group1'), {
      members: ['admin1', 'member1', 'newUser'],
    })
  );
});

// TEST 6: Group member can read chat messages.
test('Group member can read chat messages', async () => {
  const db = testEnv.authenticatedContext('member1').firestore();

  await assertSucceeds(
    getDoc(doc(db, 'chats/group1/messages/message1'))
  );
});
