import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

typedef FirestoreData = Map<String, dynamic>;

/// In-memory Firestore with optimistic transactions: a transaction whose reads
/// changed before it commits runs again, and one that throws writes nothing.
/// Documents are keyed by full path in [docs].
class FakeTransactionFirestore extends Fake implements FirebaseFirestore {
  final docs = <String, FirestoreData>{};
  int retries = 0;
  int _nextId = 0;

  void Function()? beforeTransaction;

  /// Throw here to interrupt a transaction before anything is written.
  void Function()? beforeCommit;

  /// Throw here to lose the acknowledgement of a committed transaction.
  void Function()? afterCommit;

  Completer<void>? _gate;
  int _waiting = 0;

  /// Makes [count] transactions read the same state before any commits.
  void holdFirst(int count) {
    _gate = Completer<void>();
    _waiting = count;
  }

  @override
  CollectionReference<FirestoreData> collection(String path) => _Collection(this, path);

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(Transaction) action, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    beforeTransaction?.call();
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      final transaction = _Transaction(Map.of(docs));
      final result = await action(transaction);
      final gate = _gate;
      if (gate != null && !gate.isCompleted) {
        if (--_waiting == 0) gate.complete();
        await gate.future.timeout(const Duration(seconds: 3));
      }
      beforeCommit?.call();
      if (transaction.reads.any(
        (path) => !identical(docs[path], transaction.snapshot[path]),
      )) {
        retries++;
        continue;
      }
      docs.addAll(transaction.writes);
      afterCommit?.call();
      return result;
    }
    throw StateError('Too many attempts');
  }
}

// FlutterFire seals its SDK interfaces. These test doubles expose only the
// calls Pantry and Shopping make during a purchase transfer.
// ignore: subtype_of_sealed_class
class _Collection extends Fake implements CollectionReference<FirestoreData> {
  _Collection(this._db, this.path);

  final FakeTransactionFirestore _db;

  @override
  final String path;

  @override
  DocumentReference<FirestoreData> doc([String? id]) =>
      _Document(_db, '$path/${id ?? 'auto${_db._nextId++}'}');

  @override
  Future<QuerySnapshot<FirestoreData>> get([GetOptions? options]) async => _Query([
    for (final entry in _db.docs.entries)
      if (entry.key.startsWith('$path/')) _Snapshot(entry.key, entry.value),
  ]);
}

// ignore: subtype_of_sealed_class
class _Document extends Fake implements DocumentReference<FirestoreData> {
  _Document(this._db, this.path);

  final FakeTransactionFirestore _db;

  @override
  final String path;

  @override
  String get id => path.split('/').last;

  @override
  CollectionReference<FirestoreData> collection(String name) =>
      _Collection(_db, '$path/$name');

  @override
  Future<DocumentSnapshot<FirestoreData>> get([GetOptions? options]) async =>
      _Snapshot(path, _db.docs[path]);

  @override
  Future<void> set(FirestoreData data, [SetOptions? options]) async =>
      _db.docs[path] = {...data};

  @override
  Future<void> delete() async => _db.docs.remove(path);
}

class _Metadata extends Fake implements SnapshotMetadata {
  @override
  bool get hasPendingWrites => false;

  @override
  bool get isFromCache => false;
}

class _Query extends Fake implements QuerySnapshot<FirestoreData> {
  _Query(this.docs);

  @override
  final List<QueryDocumentSnapshot<FirestoreData>> docs;
}

// ignore: subtype_of_sealed_class
class _Snapshot extends Fake implements QueryDocumentSnapshot<FirestoreData> {
  _Snapshot(this._path, this._data);

  final String _path;
  final FirestoreData? _data;

  @override
  String get id => _path.split('/').last;

  @override
  bool get exists => _data != null;

  @override
  SnapshotMetadata get metadata => _Metadata();

  // A missing document has null data, which the query type cannot express.
  @override
  FirestoreData data() => _data ?? const {};
}

class _Transaction extends Fake implements Transaction {
  _Transaction(this.snapshot);

  final Map<String, FirestoreData> snapshot;
  final reads = <String>{};
  final writes = <String, FirestoreData>{};

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> ref,
  ) async {
    expect(writes, isEmpty, reason: 'All reads must precede writes');
    reads.add(ref.path);
    return _Snapshot(ref.path, snapshot[ref.path]) as DocumentSnapshot<T>;
  }

  @override
  Transaction set<T>(DocumentReference<T> ref, T data, [SetOptions? options]) {
    writes[ref.path] = {...data as FirestoreData};
    return this;
  }

  @override
  Transaction update(DocumentReference ref, Map<Object, Object?> data) {
    final updated = {...snapshot[ref.path]!};
    for (final MapEntry(:key, :value) in data.entries) {
      if (value == FieldValue.serverTimestamp()) {
        updated[key as String] = Timestamp.now();
      } else if (value is FieldValue) {
        updated.remove(key);
      } else {
        updated[key as String] = value;
      }
    }
    writes[ref.path] = updated;
    return this;
  }
}
