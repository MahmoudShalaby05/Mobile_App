// Run with firebase emulators:exec --config firebase.emulators.json --only auth,firestore --project demo-smart-pantry "node test/shopping_pending_keys_emulator_test.mjs"
// Exercises Firestore contention and rules. The Dart tests exercise repository retries.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';

const auth = 'http://127.0.0.1:19099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo';
const root = 'projects/demo-smart-pantry/databases/(default)/documents';
const api = 'http://127.0.0.1:18080/v1/' + root;
const key = createHash('sha256').update(JSON.stringify(['rice', 'g'])).digest('hex');

async function request(url, token, body) {
  return fetch(url, {
    method: body ? 'POST' : 'GET',
    redirect: 'error',
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: 'Bearer ' + token } : {}),
    },
    body: JSON.stringify(body),
  });
}

async function account() {
  const response = await request(auth, null, { returnSecureToken: true });
  assert.equal(response.status, 200);
  return response.json();
}

const owner = await account();
const other = await account();
const user = '/users/' + owner.localId;
const reservation = user + '/shoppingPendingKeys/' + key;
const items = user + '/shoppingItems';
const post = (action, body) => request(api + ':' + action, owner.idToken, body);

async function prepare(id) {
  const start = await post('beginTransaction', {});
  assert.equal(start.status, 200);
  const { transaction } = await start.json();
  const item = root + items + '/' + id;
  const documents = [root + reservation, item];
  const read = await post('batchGet', { transaction, documents });
  assert.equal(read.status, 200);
  assert.deepEqual((await read.json()).map(row => row.missing).sort(), documents.sort());
  return () => post('commit', {
    transaction,
    writes: [
      { update: { name: root + reservation, fields: {
        itemId: { stringValue: id },
        normalizedName: { stringValue: 'rice' },
        normalizedUnit: { stringValue: 'g' },
      } } },
      { update: { name: item, fields: {
        name: { stringValue: 'Rice' },
        unit: { stringValue: 'g' },
        quantity: { doubleValue: 1 },
        isPurchased: { booleanValue: false },
      } } },
    ],
  });
}

// Both transactions read an absent key before either attempts a write.
const attempts = await Promise.all(['a', 'b'].map(prepare));
const results = await Promise.all(attempts.map(commit => commit()));
assert.equal(results.filter(result => result.ok).length, 1);
const loser = results.find(result => !result.ok);
assert.equal((await loser.json()).error.status, 'ABORTED');
const record = await (await request(api + reservation, owner.idToken)).json();
const list = await (await request(api + items, owner.idToken)).json();
assert.equal(list.documents.length, 1);
assert.equal(list.documents[0].name, root + items + '/' + record.fields.itemId.stringValue);
assert.equal((await request(api + reservation, other.idToken)).status, 403);
assert.equal((await request(api + reservation, null)).status, 403);
const denied = await request(api + ':commit', other.idToken, {
  writes: [{ delete: root + reservation }],
});
assert.equal(denied.status, 403);
console.log('One atomic winner, one aborted claim, matching owner, foreign and anonymous access denied.');
