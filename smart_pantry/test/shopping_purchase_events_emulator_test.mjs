// Run with firebase emulators:exec --config firebase.emulators.json --only auth,firestore --project demo-smart-pantry "node test/shopping_purchase_events_emulator_test.mjs"
// Exercise event permissions and atomic commits on a disposable emulator account.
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

const event = user + '/shoppingPurchaseEvents/event1';
const batch = user + '/pantryItems/purchase_event1';
const str = stringValue => ({ stringValue });
const stamp = fieldPath => [{ fieldPath, setToServerValue: 'REQUEST_TIME' }];
const item = { name: root + items + '/rice', fields: {
  name: str('Rice'), unit: str('g'), quantity: { doubleValue: 1 },
  isPurchased: { booleanValue: false },
} };
const purchase = { update: { name: item.name, fields: {
  ...item.fields, isPurchased: { booleanValue: true }, purchaseId: str('event1'),
} } };
const create = { update: { name: root + event, fields: {
  schemaVersion: { integerValue: '1' }, shoppingItemId: str('rice'),
  name: item.fields.name, unit: item.fields.unit, quantity: item.fields.quantity,
  status: str('pending'),
} }, updateTransforms: stamp('createdAt') };
const release = { delete: root + reservation };
const commit = async (writes, status = 200) =>
  assert.equal((await post('commit', { writes })).status, status);
const read = async path => (await request(api + path, owner.idToken)).json();
await commit([{ update: item }, { update: { name: root + reservation, fields: {
  itemId: str('rice'), normalizedName: str('rice'), normalizedUnit: str('g'),
} } }]);
const bad = structuredClone(create);
bad.update.fields.quantity = { doubleValue: 42 };
await commit([purchase, release, bad], 403);
assert.equal((await read(reservation)).name, root + reservation);
assert.equal((await read(items + '/rice')).fields.isPurchased.booleanValue, false);
await commit([purchase, release, create]);
assert.equal((await request(api + reservation, owner.idToken)).status, 404);
assert.equal((await request(api + event, other.idToken)).status, 403);
assert.equal((await request(api + event, null)).status, 403);
const failure = { update: { name: root + event, fields: {
  status: str('retryableFailure'), lastErrorCode: str('timeout'),
} }, updateMask: { fieldPaths: ['status', 'lastErrorCode'] } };
assert.equal((await request(api + ':commit', other.idToken, { writes: [failure] })).status, 403);
await commit([failure]);
const complete = { update: { name: root + event, fields: {
  status: str('completed'), pantryItemId: str('purchase_event1'),
} }, updateMask: { fieldPaths: ['status', 'lastErrorCode', 'pantryItemId'] },
updateTransforms: stamp('completedAt') };
await commit([complete], 403);
await commit([complete, { update: { name: root + batch, fields: { name: item.fields.name } } }]);
await commit([{ delete: root + batch }, { delete: item.name }]);
await commit([failure], 403);
await commit([{ delete: root + event }], 403);
assert.equal((await read(event)).fields.status.stringValue, 'completed');
console.log('Purchase rollback, owner isolation, retry, atomic completion and durable terminal state passed.');

// Keep the candidate and event identical so the original-item comparison
// cannot mask missing input validation. REST encodes nonfinite doubles as
// strings because JSON.stringify would otherwise turn them into null.
async function checkInput(label, fields, expected) {
  const itemPath = items + '/' + label;
  const eventPath = user + '/shoppingPurchaseEvents/' + label;
  const identity = [fields.name.stringValue, fields.unit.stringValue]
    .map(value => value.trim().toLowerCase().replace(/\s+/gu, ' '));
  const hash = createHash('sha256').update(JSON.stringify(identity)).digest('hex');
  const keyPath = user + '/shoppingPendingKeys/' + hash;
  const pending = { name: root + itemPath, fields: {
    ...fields, isPurchased: { booleanValue: false },
  } };
  await commit([{ update: pending }, { update: { name: root + keyPath, fields: {
    itemId: str(label), normalizedName: str(identity[0]), normalizedUnit: str(identity[1]),
  } } }]);
  const before = await Promise.all([read(itemPath), read(keyPath)]);
  assert.deepEqual(before.map(doc => doc.name), [pending.name, root + keyPath]);
  const writes = [
    { update: { name: pending.name, fields: {
      ...fields, isPurchased: { booleanValue: true }, purchaseId: str(label),
    } } },
    { delete: root + keyPath },
    { update: { name: root + eventPath, fields: {
      ...fields, schemaVersion: { integerValue: '1' }, shoppingItemId: str(label),
      status: str('pending'),
    } }, updateTransforms: stamp('createdAt') },
  ];
  const response = await post('commit', { writes });
  assert.equal(response.status, expected, label);
  if (expected === 403) {
    assert.deepEqual(await Promise.all([read(itemPath), read(keyPath)]), before, label);
    assert.equal((await request(api + eventPath, owner.idToken)).status, 404, label);
  } else {
    const saved = (await read(eventPath)).fields;
    assert.deepEqual(saved.name, fields.name);
    assert.deepEqual(saved.unit, fields.unit);
    assert.deepEqual(saved.quantity, fields.quantity);
    assert.equal(saved.status.stringValue, 'pending');
    assert.equal((await read(itemPath)).fields.purchaseId.stringValue, label);
    assert.equal((await request(api + keyPath, owner.idToken)).status, 404, label);
  }
  console.log('PASS', label, response.status, expected === 403 ? 'rolled back' : 'committed');
}

const valid = { name: str('Rice'), unit: str('g'), quantity: { integerValue: '2' } };
for (const field of ['name', 'unit']) {
  for (const [label, value] of [
    ['empty', ''], ['spaces', '   '], ['controls', '\t\n\v\f\r'],
    ['nel', '\u0085'], ['separators', '\u00a0\u1680\u2003\u2028\u2029\u202f\u205f\u3000'],
    ['bom', '\ufeff'],
  ]) {
    await checkInput(field + '-' + label, { ...valid, [field]: str(value) }, 403);
  }
}
for (const [label, value] of [
  ['positiveInfinity', 'Infinity'], ['negativeInfinity', '-Infinity'],
  ['nan', 'NaN'], ['zero', 0], ['negative', -1.5],
]) {
  await checkInput(label, { ...valid, quantity: { doubleValue: value } }, 403);
}
await checkInput('integer', valid, 200);
await checkInput('fraction', {
  name: str('  أرز بسمتي  '), unit: str('كوب صغير'), quantity: { doubleValue: 0.125 },
}, 200);
await checkInput('maxFinite', { ...valid, quantity: { doubleValue: Number.MAX_VALUE } }, 200);
