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
await commit([complete, { update: { name: root + batch, fields: {
  name: item.fields.name, quantity: item.fields.quantity, unit: str('Grams'),
  category: str('Other'), location: str('Refrigerator'),
  dateAdded: {timestampValue:'2026-12-01T09:00:00Z'},
  expirationDate: {timestampValue:'2026-12-08T00:00:00Z'},
} } }]);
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


assert.equal(process.env.GCLOUD_PROJECT, 'demo-smart-pantry');
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, '127.0.0.1:19099');
assert.equal(process.env.FIRESTORE_EMULATOR_HOST, '127.0.0.1:18080');

const pending = async (id, name = 'Milk', unit = 'L') => {
  await checkInput(id, {name: str(name), unit: str(unit), quantity: {integerValue:'9'}}, 200);
  return {
    event: user + '/shoppingPurchaseEvents/' + id,
    path: user + '/pantryItems/purchase_' + id,
    id,
  };
};
const finish = ({event, id}) => ({
  ...structuredClone(complete),
  update: {name: root + event, fields: {
    status: str('completed'), pantryItemId: str('purchase_' + id),
  }},
});
const milk = {
  name:str('Milk'), quantity:{doubleValue:9}, unit:str('Liters'),
  category:str('Other'), location:str('Refrigerator'),
  dateAdded:{timestampValue:'2026-12-01T09:00:00Z'},
  expirationDate:{timestampValue:'2026-12-08T00:00:00Z'},
};
const save = (path, fields = milk) => ({update:{name:root+path,fields}});
const lookup = (path, token = owner.idToken) => request(api+path, token);
const verdict = (name) => console.log('PASS hardening:', name);

const current = await pending('current', '\u00a0Milk\uFEFF', ' l ');
const oldSnapshot = await read(current.event);
await commit([save(current.path)], 403);
await commit([finish(current)], 403);
await commit([finish(current), save(current.path+'_wrong')], 403);
verdict('nonatomic batch, event-only completion and wrong canonical ID denied');
for (const [field, wrong] of [
  ['quantity', {doubleValue:2}],
  ['unit', str('Pieces')],
  ['name', str('Oat milk')],
  ['expirationDate', str('invalid')],
]) {
  await commit([finish(current), save(current.path, {...milk,[field]:wrong})], 403);
  assert.deepEqual(await read(current.event), oldSnapshot);
  assert.equal((await lookup(current.path)).status, 404);
  verdict('invalid '+field+' denied with both documents unchanged');
}
assert.equal((await request(api+':commit',other.idToken,{writes:[finish(current),save(current.path)]})).status,403);
const foreignPath = current.path.replace(owner.localId, other.localId);
assert.equal((await request(api+':commit',other.idToken,{writes:[save(foreignPath)]})).status,403);
verdict('different UID cannot complete or link to this event');
await commit([finish(current), save(current.path)]);
assert.equal((await read(current.path)).fields.quantity.doubleValue, 9);
assert.equal((await read(current.path)).fields.unit.stringValue, 'Liters');
assert.equal((await read(current.event)).fields.status.stringValue, 'completed');
verdict('valid current-client completion uses committed quantity and normalized unit');

// Model a lost response by retrying from the authoritative record.
const acknowledged = await read(current.event);
await commit([finish(current), save(current.path)], 403);
assert.deepEqual(await read(current.event), acknowledged);
verdict('lost-response retry sees terminal event and cannot write a second transfer');

await commit([save(current.path, {...milk,quantity:{doubleValue:3}})]);
assert.equal((await read(current.path)).fields.quantity.doubleValue, 3);
await commit([{delete:root+current.path}]);
await commit([save(current.path)],403);
await commit([finish(current),save(current.path)],403);
assert.equal((await lookup(current.path)).status,404);
verdict('ordinary batch edit/delete works; a completed event cannot recreate deleted stock');

const historical = await pending('historical');
const beforeHistory = await read(historical.event);
assert.equal((await lookup(historical.path)).status, 404);
assert.equal(beforeHistory.fields.status.stringValue, 'pending');
await commit([finish(historical)],403);
verdict('ambiguous missing historical event remains pending without a batch');

const historicalEdit = await pending('edited-history');
const edited = {...milk,name:str('Consumed some'),quantity:{doubleValue:3},unit:str('Cans')};
// Seed a pre-rollout historical document through the emulator admin fixture API.
const fixture = await request(api+':commit','owner',{writes:[save(historicalEdit.path,edited)]});
assert.equal(fixture.status,200);
const beforeEdit = await read(historicalEdit.path);
await commit([finish(historicalEdit),save(historicalEdit.path,milk)],403);
assert.deepEqual(await read(historicalEdit.path),beforeEdit);
await commit([finish(historicalEdit)]);
assert.deepEqual(await read(historicalEdit.path),beforeEdit);
verdict('existing edited historical batch reconciles without modifying its contents');

const concurrent = await pending('parallel');
const version = (await read(concurrent.event)).updateTime;
const results = await Promise.all([1,2].map(async () => (await post('commit',{writes:[
  {...finish(concurrent),currentDocument:{updateTime:version}},
  {...save(concurrent.path),currentDocument:{exists:false}},
]})).status));
assert.equal(results.filter(code=>code===200).length,1);
assert.ok(results.every(code=>[200,403,409,412].includes(code)));
assert.equal((await read(concurrent.event)).fields.status.stringValue,'completed');
assert.equal((await read(concurrent.path)).fields.quantity.doubleValue,9);
verdict('concurrent requests commit once ('+results.join(', ')+')');

const units = [
  [' g ', 'Grams'], ['kilogram','Kilograms'], ['ML','Milliliters'],
  ['liter','Liters'], ['pcs','Pieces'], ['packs','Packs'],
  ['bottles','Bottles'], ['cans','Cans'], ['\u00a0Irish Tbsp\uFEFF','Irish Tbsp'],
];
for (const [i,[unit,expected]] of units.entries()) {
  const transfer=await pending('unit-alias-'+i,'Milk',unit);
  await commit([finish(transfer),save(transfer.path,{...milk,unit:str(expected)})]);
  assert.equal((await read(transfer.path)).fields.unit.stringValue,expected);
}
verdict('eight canonical unit families and custom unit match Flutter');

const manual=user+'/pantryItems/manual-fixture';
await commit([save(manual)]);
assert.equal((await lookup(manual)).status,200);
await commit([save(manual,{...milk,quantity:{doubleValue:4}})]);
assert.equal((await read(manual)).fields.quantity.doubleValue,4);
assert.equal((await lookup(manual,other.idToken)).status,403);
await commit([{delete:root+manual}]);
assert.equal((await lookup(manual)).status,404);
verdict('manual Pantry CRUD and owner isolation');
