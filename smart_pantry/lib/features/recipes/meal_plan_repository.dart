import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

/// Calendar day keys stay stable across time zones and DST transitions.
DateTime mealPlanDay(DateTime date, [int offset = 0]) =>
    DateTime(date.year, date.month, date.day + offset);

DateTime mealPlanWeekStart(DateTime date) =>
    mealPlanDay(date, DateTime.monday - date.weekday);

String mealPlanDateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

class PlannedMeal {
  const PlannedMeal({required this.day, required this.recipeId});

  final DateTime day;
  final String recipeId;

  factory PlannedMeal.fromDocument(String id, Map<String, dynamic> data) {
    final date = DateTime.tryParse(id);
    final recipeId = data['recipeId'];
    if (date == null ||
        mealPlanDateKey(date) != id ||
        data['date'] != id ||
        recipeId is! String ||
        recipeId.trim().isEmpty) {
      throw FormatException('Invalid meal plan document: $id.');
    }
    return PlannedMeal(day: mealPlanDay(date), recipeId: recipeId);
  }
}

abstract interface class MealPlanRepository {
  Stream<List<PlannedMeal>> watchWeek(DateTime day);
  Future<void> save(DateTime day, String recipeId);
  Future<void> remove(DateTime day);
}

class FirestoreMealPlanRepository implements MealPlanRepository {
  FirestoreMealPlanRepository({
    required FirebaseFirestore firestore,
    required String uid,
    required this.isActive,
  }) : _plans = firestore.collection('users').doc(uid).collection('mealPlans');

  final CollectionReference<Map<String, dynamic>> _plans;
  final bool Function() isActive;

  void _requireActive() {
    if (!isActive()) throw StateError('The meal planning session has ended.');
  }

  @override
  Stream<List<PlannedMeal>> watchWeek(DateTime day) {
    _requireActive();
    final monday = mealPlanWeekStart(day);
    return _plans
        .orderBy(FieldPath.documentId)
        .startAt([mealPlanDateKey(monday)])
        .endBefore([mealPlanDateKey(mealPlanDay(monday, 7))])
        .snapshots()
        .map((snapshot) {
          _requireActive();
          return [
            for (final doc in snapshot.docs)
              PlannedMeal.fromDocument(doc.id, doc.data()),
          ];
        });
  }

  @override
  Future<void> save(DateTime day, String recipeId) async {
    _requireActive();
    if (recipeId.trim().isEmpty) {
      throw ArgumentError.value(recipeId, 'recipeId');
    }
    final key = mealPlanDateKey(day);
    await _plans.doc(key).set({'date': key, 'recipeId': recipeId});
    _requireActive();
  }

  @override
  Future<void> remove(DateTime day) async {
    _requireActive();
    await _plans.doc(mealPlanDateKey(day)).delete();
    _requireActive();
  }
}

/// A guest session owns this store and can dispose it when the session ends.
class MemoryMealPlanRepository implements MealPlanRepository {
  final _byDay = <String, PlannedMeal>{};
  final _changes = StreamController<void>.broadcast();

  @override
  Stream<List<PlannedMeal>> watchWeek(DateTime day) {
    final monday = mealPlanWeekStart(day);
    return Stream.multi((controller) {
      void publish() => controller.add([
        for (var index = 0; index < 7; index++)
          ?_byDay[mealPlanDateKey(mealPlanDay(monday, index))],
      ]);
      final subscription = _changes.stream.listen(
        (_) => publish(),
        onDone: controller.close,
      );
      controller.onCancel = subscription.cancel;
      publish();
    });
  }

  @override
  Future<void> save(DateTime day, String recipeId) async {
    if (recipeId.trim().isEmpty) {
      throw ArgumentError.value(recipeId, 'recipeId');
    }
    _byDay[mealPlanDateKey(day)] = PlannedMeal(
      day: mealPlanDay(day),
      recipeId: recipeId,
    );
    _changes.add(null);
  }

  @override
  Future<void> remove(DateTime day) async {
    _byDay.remove(mealPlanDateKey(day));
    _changes.add(null);
  }

  Future<void> dispose() => _changes.close();
}
