import assert from 'node:assert/strict';

// Run with the Auth and Firestore emulators in firebase.emulators.json.
const project = 'demo-smart-pantry';
assert.equal(process.env.GCLOUD_PROJECT, project);
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, '127.0.0.1:19099');
assert.equal(process.env.FIRESTORE_EMULATOR_HOST, '127.0.0.1:18080');

const auth = 'http://127.0.0.1:19099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo-api-key';
const docs = 'http://127.0.0.1:18080/v1/projects/' + project + '/databases/(default)/documents/users/';
const field = 'profilePictureThumbnail';
const stamp = Date.now().toString(36);
const otherField = { displayName: { stringValue: 'Synthetic profile' } };
const bytes = size => ({ [field]: { bytesValue: Buffer.alloc(size).toString('base64') } });
const malformed = { [field]: { stringValue: 'legacy synthetic value' } };

async function user(label) {
  const response = await fetch(auth, {
    method: 'POST', redirect: 'error', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      email: label + '-' + stamp + '@example.test',
      password: 'LocalRuleTest!23',
      returnSecureToken: true,
    }),
  });
  assert.equal(response.status, 200);
  return response.json();
}

let checks = 0;
async function request(method, uid, token, expected, fields, mask) {
  const url = new URL(docs + uid);
  if (mask) url.searchParams.set('updateMask.fieldPaths', mask);
  const headers = token ? { Authorization: 'Bearer ' + token } : {};
  if (fields !== undefined) headers['Content-Type'] = 'application/json';
  const response = await fetch(url, {
    method, headers, redirect: 'error',
    ...(fields === undefined ? {} : { body: JSON.stringify({ fields }) }),
  });
  const result = await response.json();
  assert.equal(response.status, expected, method + ' ' + (mask ?? 'full document'));
  checks++;
  return result;
}
const a = await user('picture-rules-a');
const b = await user('picture-rules-b');

// New profiles may omit the optional field or supply valid-sized Bytes.
await request('PATCH', a.localId, a.idToken, 403, malformed);
await request('PATCH', a.localId, a.idToken, 403, bytes(65537));
await request('PATCH', a.localId, a.idToken, 403, bytes(0));
await request('PATCH', a.localId, a.idToken, 200, otherField);
await request('PATCH', b.localId, b.idToken, 200, bytes(65536));

// The boundary is in raw bytes. These all-zero bytes intentionally pass to
// demonstrate that the rule cannot establish JPEG validity or dimensions.
await request('PATCH', a.localId, a.idToken, 200, bytes(65536), field);
const retained = await request('GET', a.localId, a.idToken, 200);
assert.deepEqual(retained.fields.displayName, otherField.displayName);
for (const invalid of [bytes(65537), bytes(0), malformed, { [field]: { nullValue: null } }]) {
  await request('PATCH', a.localId, a.idToken, 403, invalid, field);
}
await request('PATCH', a.localId, a.idToken, 200, bytes(1), field);
for (const token of [b.idToken, null]) {
  await request('GET', a.localId, token, 403);
  await request('PATCH', a.localId, token, 403, bytes(1), field);
  await request('PATCH', a.localId, token, 403, {}, field);
  await request('DELETE', a.localId, token, 403);
}
await request('PATCH', a.localId, a.idToken, 200, {}, field);
assert.deepEqual((await request('GET', a.localId, a.idToken, 200)).fields, otherField);

// Emulator-only owner token seeds a legacy out-of-policy picture field.
await request('PATCH', a.localId, 'owner', 200, malformed, field);
await request('PATCH', a.localId, a.idToken, 200, otherField, 'displayName');
await request('PATCH', a.localId, a.idToken, 200, {}, field);
await request('DELETE', a.localId, a.idToken, 200);
assert.equal(checks, 26);
console.log(checks + ' profile-picture Firestore rule request assertions passed.');
