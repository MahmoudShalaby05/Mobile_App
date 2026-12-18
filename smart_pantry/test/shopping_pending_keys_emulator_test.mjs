// Run with firebase emulators:exec --config firebase.emulators.json --only auth,firestore --project demo-smart-pantry "node test/shopping_pending_keys_emulator_test.mjs"
// Exercises Firestore contention and rules. The Dart tests exercise repository retries.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { setTimeout as delay } from 'node:timers/promises';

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

async function transactionRequest(action, body) {
  const response = await post(action, body);
  const data = await response.json();
  if (!response.ok) {
    const error = new Error(action + ': ' + data.error.message);
    error.code = data.error.status;
    throw error;
  }
  return data;
}

async function prepare(id) {
  const { transaction } = await transactionRequest('beginTransaction', {});
  const item = root + items + '/' + id;
  const documents = [root + reservation, item];
  const rows = await transactionRequest('batchGet', { transaction, documents });
  assert.deepEqual(rows.map(row => row.missing ?? row.found.name).sort(), documents.sort());
  assert.ok(rows.some(row => row.missing === item), 'Target ID unexpectedly exists');
  const claim = rows.find(row => row.found?.name === root + reservation)?.found;
  if (claim) {
    const winner = claim.fields.itemId.stringValue;
    assert.equal(winner, id === 'a' ? 'b' : 'a');
    assert.equal(claim.fields.normalizedName.stringValue, 'rice');
    assert.equal(claim.fields.normalizedUnit.stringValue, 'g');
    const name = root + items + '/' + winner;
    const [row] = await transactionRequest('batchGet', { transaction, documents: [name] });
    assert.equal(row.found?.name, name);
    verifyPending(row.found);
    await transactionRequest('rollback', { transaction });
    return null;
  }
  assert.ok(rows.some(row => row.missing === root + reservation));
  return () => transactionRequest('commit', {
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

function verifyPending(doc) {
  assert.equal(doc.fields.name.stringValue, 'Rice');
  assert.equal(doc.fields.unit.stringValue, 'g');
  assert.equal(doc.fields.quantity.doubleValue, 1);
  assert.equal(doc.fields.isPurchased.booleanValue, false);
}

// Synchronize only the first pair of reads. Repeating this barrier on retry
// can keep two read locks waiting for each other to upgrade until both abort.
const ids = ['a', 'b'];
const initial = await Promise.allSettled(ids.map(prepare));
for (const result of initial) {
  if (result.status === 'fulfilled') assert.equal(typeof result.value, 'function');
}

async function add(id, firstAttempt) {
  const limit = 5;
  for (let attempt = 1; attempt <= limit; attempt++) {
    try {
      // A contention abort can also occur during the initial reads.
      if (attempt === 1 && firstAttempt.status === 'rejected') throw firstAttempt.reason;
      const commit = attempt === 1 ? firstAttempt.value : await prepare(id);
      if (!commit) return { id, outcome: 'duplicate', attempt };
      await commit();
      return { id, outcome: 'created', attempt };
    } catch (error) {
      if (error.code !== 'ABORTED' || attempt === limit) throw error;
      console.log(id, 'attempt', attempt, error.message);
      // Stagger independent retries so the competing client can make progress.
      await delay((id === 'a' ? 50 : 350) * 2 ** (attempt - 1));
    }
  }
}

const results = await Promise.all(ids.map((id, i) => add(id, initial[i])));
assert.deepEqual(results.map(r => r.outcome).sort(), ['created', 'duplicate']);
const winner = results.find(r => r.outcome === 'created').id;
const record = await (await request(api + reservation, owner.idToken)).json();
const list = await (await request(api + items, owner.idToken)).json();
assert.equal(record.fields.itemId.stringValue, winner);
assert.equal(record.fields.normalizedName.stringValue, 'rice');
assert.equal(record.fields.normalizedUnit.stringValue, 'g');
assert.ok(!list.nextPageToken);
assert.equal(list.documents.length, 1);
verifyPending(list.documents[0]);
assert.equal(list.documents[0].name, root + items + '/' + record.fields.itemId.stringValue);
assert.equal((await request(api + reservation, other.idToken)).status, 403);
assert.equal((await request(api + reservation, null)).status, 403);
const denied = await request(api + ':commit', other.idToken, {
  writes: [{ delete: root + reservation }],
});
assert.equal(denied.status, 403);
console.log('Claims verified', JSON.stringify(results), 'one pending item, matching owner, foreign and anonymous access denied.');
