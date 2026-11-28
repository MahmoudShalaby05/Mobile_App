import assert from 'node:assert/strict';

// All destructive requests in this audit target identities created below.
const project = 'demo-smart-pantry';
assert.equal(process.env.GCLOUD_PROJECT, project);
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, '127.0.0.1:19099');
assert.equal(process.env.FIRESTORE_EMULATOR_HOST, '127.0.0.1:18080');

const auth = 'http://127.0.0.1:19099/identitytoolkit.googleapis.com/v1/accounts:';
const profiles =
  'http://127.0.0.1:18080/v1/projects/' + project +
  '/databases/(default)/documents/users/';
const suffix = Date.now().toString(36);
const password = 'LocalDeleteAudit!12';
const children = [
  'pantryItems/synthetic',
  'settings/notifications',
  'shoppingItems/synthetic',
  'mealPlans/synthetic',
];
const fields = {
  displayName: { stringValue: 'Synthetic account' },
  profilePictureThumbnail: { bytesValue: 'AQIDBA==' },
};

async function authRequest(action, body, expected = 200) {
  const response = await fetch(auth + action + '?key=demo-api-key', {
    method: 'POST',
    redirect: 'error',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  assert.equal(response.status, expected, action);
  return response.json();
}

async function document(method, path, token, expected, data) {
  const response = await fetch(profiles + path, {
    method,
    redirect: 'error',
    headers: {
      Authorization: 'Bearer ' + token,
      ...(data && { 'Content-Type': 'application/json' }),
    },
    ...(data && { body: JSON.stringify({ fields: data }) }),
  });
  assert.equal(response.status, expected, method + ' ' + path);
  return response.json();
}

async function createFixture(label) {
  const credentials = {
    email: 'deletion-audit-' + label + '-' + suffix + '@example.test',
    password,
    returnSecureToken: true,
  };
  const identity = await authRequest('signUp', credentials);
  await document('PATCH', identity.localId, identity.idToken, 200, fields);
  for (const child of children) {
    await document(
      'PATCH', identity.localId + '/' + child, identity.idToken, 200,
      { synthetic: { booleanValue: true } },
    );
  }
  return { credentials, ...identity };
}

const parentOnly = await createFixture('parent');
const authOnly = await createFixture('auth');
const control = await createFixture('control');
assert.equal(new Set([parentOnly.localId, authOnly.localId, control.localId]).size, 3);

// A different UID can neither delete the root nor remove a child of that root.
await document('DELETE', authOnly.localId, control.idToken, 403);
await document('DELETE', authOnly.localId + '/' + children[0], control.idToken, 403);

// Removing the profile document deletes its Blob but leaves every approved child.
await document('DELETE', parentOnly.localId, parentOnly.idToken, 200);
await document('GET', parentOnly.localId, parentOnly.idToken, 404);
for (const child of children) {
  await document('GET', parentOnly.localId + '/' + child, parentOnly.idToken, 200);
}
const parentLogin = await authRequest('signInWithPassword', parentOnly.credentials);
assert.equal(parentLogin.localId, parentOnly.localId);

// Re-sign in for the disposable Auth-only fixture. Its password now fails after deletion.
await authRequest('signInWithPassword', { ...authOnly.credentials, password: 'incorrect' }, 400);
const fresh = await authRequest('signInWithPassword', authOnly.credentials);
assert.equal(fresh.localId, authOnly.localId);
await authRequest('delete', { idToken: fresh.idToken });
await authRequest('signInWithPassword', authOnly.credentials, 400);

// "owner" is the Firestore emulator's test-only administrator token. It lets
// the audit inspect remnants even if the deleted identity's token is rejected.
const remaining = await document('GET', authOnly.localId, 'owner', 200);
assert.deepEqual(remaining.fields.profilePictureThumbnail, fields.profilePictureThumbnail);
for (const child of children) {
  await document('GET', authOnly.localId + '/' + child, 'owner', 200);
}

const controlLogin = await authRequest('signInWithPassword', control.credentials);
assert.equal(controlLogin.localId, control.localId);
assert.deepEqual((await document('GET', control.localId, controlLogin.idToken, 200)).fields, fields);
for (const child of children) {
  await document('GET', control.localId + '/' + child, controlLogin.idToken, 200);
}
console.log('Deletion feasibility audit passed: parent deletion left all four child paths, Auth deletion prevented sign-in but left the profile Blob and all four child paths, and the unrelated account was preserved.');
