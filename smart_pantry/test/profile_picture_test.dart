import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:smart_pantry/app.dart';
import 'package:smart_pantry/features/authentication/profile_avatar.dart';
import 'package:smart_pantry/features/authentication/profile_picture_image.dart';
import 'package:smart_pantry/features/authentication/profile_picture_store.dart';
import 'package:smart_pantry/providers/firebase_providers.dart';

class _User extends Fake implements User {
  _User(this.uid, this.displayName);
  @override
  final String uid;
  @override
  final String displayName;
  @override
  String get email => '$uid@example.test';
}

class _Auth extends Fake implements FirebaseAuth {
  @override
  User? currentUser = _User('owner', 'Owner Account');

  final sessions = StreamController<User?>.broadcast();

  @override
  Stream<User?> authStateChanges() async* {
    yield currentUser;
    yield* sessions.stream;
  }

  @override
  Stream<User?> userChanges() => Stream.value(currentUser);

  void switchTo(User user) {
    currentUser = user;
    sessions.add(user);
  }
}

class _Pictures extends Fake implements ProfilePictureStore {
  final streams = <String, StreamController<Uint8List?>>{};
  final watched = <String>[];
  final writes = <String>[];
  Completer<void>? pending;
  FirebaseException? saveFailure;
  FirebaseException? removeFailure;

  StreamController<Uint8List?> stream(String uid) =>
      streams.putIfAbsent(uid, StreamController<Uint8List?>.broadcast);

  @override
  Stream<Uint8List?> watch(String uid) {
    watched.add(uid);
    return stream(uid).stream;
  }

  @override
  Future<void> save(String uid, Uint8List thumbnail) async {
    writes.add('save:$uid');
    await pending?.future;
    if (saveFailure case final error?) throw error;
    stream(uid).add(thumbnail);
  }

  @override
  Future<void> remove(String uid) async {
    writes.add('remove:$uid');
    if (removeFailure case final error?) throw error;
    stream(uid).add(null);
  }

  Future<void> close() async {
    for (final stream in streams.values) {
      await stream.close();
    }
  }
}

Uint8List _jpeg(int red, {int width = 24, int height = 16}) {
  final pixels = image.Image(width: width, height: height);
  image.fill(pixels, color: image.ColorRgb8(red, 65, 41));
  return image.encodeJpg(pixels);
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

ProfileAvatar _avatar(WidgetTester tester) =>
    tester.widget<ProfileAvatar>(find.byType(ProfileAvatar));

Future<void> _mount(
  WidgetTester tester,
  _Auth auth,
  _Pictures pictures,
  Future<Uint8List?> Function() pick,
) async {
  addTearDown(auth.sessions.close);
  addTearDown(pictures.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        firebaseAuthProvider.overrideWithValue(auth),
        profilePictureStoreProvider.overrideWithValue(pictures),
        pickProfilePictureProvider.overrideWithValue(pick),
      ],
      child: const SmartPantryApp(authenticationEnabled: true),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Large synthetic image becomes a proportional, clean JPEG thumbnail',
    () async {
      final source = image.Image(width: 640, height: 320);
      image.fill(source, color: image.ColorRgb8(31, 90, 130));
      source.exif.imageIfd['ImageDescription'] = 'Synthetic test metadata';
      final encoded = image.encodeJpg(source);
      expect(image.decodeJpg(encoded)!.exif.isEmpty, isFalse);

      final thumbnail = await prepareProfilePicture(encoded);
      expect(thumbnail.length, lessThanOrEqualTo(maxProfilePictureBytes));
      expect(isProfileThumbnail(thumbnail), isTrue);
      final decoded = image.decodeJpg(thumbnail)!;
      expect((decoded.width, decoded.height), (256, 128));
      expect(decoded.exif.isEmpty, isTrue);

      final smallPng = image.encodePng(image.Image(width: 15, height: 20));
      final small = image.decodeJpg(await prepareProfilePicture(smallPng))!;
      expect((small.width, small.height), (15, 20));
    },
  );

  test('Unsupported, corrupt and oversized input is rejected', () async {
    final invalid = [
      Uint8List.fromList([1, 2, 3]),
      Uint8List.fromList([0xff, 0xd8, ...List.filled(14, 0)]),
      Uint8List(maxProfileSourceBytes + 1),
    ];
    for (final source in invalid) {
      await expectLater(prepareProfilePicture(source), throwsFormatException);
    }
    expect(isProfileThumbnail(Uint8List(maxProfilePictureBytes + 1)), isFalse);
    expect(isProfileThumbnail(_jpeg(12, width: 257)), isFalse);
    expect(isProfileThumbnail(_jpeg(12)), isTrue);
  });

  testWidgets(
    'Loading and picker or preview cancellation preserve the initials',
    (tester) async {
      final auth = _Auth();
      final pictures = _Pictures();
      Uint8List? selected;
      await _mount(tester, auth, pictures, () async => selected);
      expect(_avatar(tester).initials, 'OA');
      await _tap(tester, find.byTooltip('Account'));
      expect(find.text('Loading profile picture…'), findsOneWidget);
      pictures.stream('owner').add(null);
      await tester.pumpAndSettle();
      expect(find.text('Loading profile picture…'), findsNothing);

      await _tap(tester, find.text('Choose picture'));
      expect(find.text('Preview profile picture'), findsNothing);
      selected = _jpeg(60);
      await _tap(tester, find.text('Choose picture'));
      expect(find.text('Preview profile picture'), findsOneWidget);
      await _tap(tester, find.text('Cancel'));
      expect(pictures.writes, isEmpty);
      expect(_avatar(tester).picture, isNull);
      expect(find.text('OA'), findsOneWidget);
      expect(pictures.watched, ['owner']);
    },
  );

  testWidgets('Save, replace and remove synchronize Account and Home', (
    tester,
  ) async {
    final auth = _Auth();
    final pictures = _Pictures();
    var selected = _jpeg(30);
    await _mount(tester, auth, pictures, () async => selected);
    pictures.stream('owner').add(null);
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('Account'));
    await _tap(tester, find.text('Choose picture'));
    pictures.pending = Completer();
    await _tap(tester, find.text('Save picture'));
    expect(find.text('Waiting for Firebase to save…'), findsOneWidget);
    final choose = find.widgetWithText(OutlinedButton, 'Choose picture');
    expect(tester.widget<OutlinedButton>(choose).onPressed, isNull);
    expect(_avatar(tester).picture, isNull);
    pictures.pending!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Profile picture saved.'), findsOneWidget);
    expect(_avatar(tester).picture, selected);
    await _tap(tester, find.byType(BackButton));
    expect(_avatar(tester).picture, selected);

    selected = _jpeg(180);
    await _tap(tester, find.byTooltip('Account'));
    await _tap(tester, find.text('Replace picture'));
    await _tap(tester, find.text('Save picture'));
    expect(_avatar(tester).picture, selected);
    await _tap(tester, find.text('Remove picture'));
    await _tap(tester, find.text('Cancel'));
    expect(_avatar(tester).picture, selected);
    await _tap(tester, find.text('Remove picture'));
    await _tap(tester, find.text('Remove'));
    expect(find.text('Profile picture removed.'), findsOneWidget);
    expect(_avatar(tester).picture, isNull);
    await _tap(tester, find.byType(BackButton));
    expect(_avatar(tester).picture, isNull);
    expect(pictures.writes, ['save:owner', 'save:owner', 'remove:owner']);
    expect(pictures.watched, ['owner']);
  });

  testWidgets('Gallery denial and failed writes retain the saved picture', (
    tester,
  ) async {
    final auth = _Auth();
    final pictures = _Pictures();
    final original = _jpeg(36);
    var denyGallery = true;
    await _mount(tester, auth, pictures, () async {
      if (denyGallery) {
        throw PlatformException(
          code: 'photo_access_denied',
          message: 'private',
        );
      }
      return _jpeg(85);
    });
    pictures.stream('owner').add(original);
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('Account'));
    await _tap(tester, find.text('Replace picture'));
    expect(find.textContaining('Photo access was denied'), findsOneWidget);
    expect(find.textContaining('private'), findsNothing);
    denyGallery = false;

    pictures.saveFailure = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
    );
    await _tap(tester, find.text('Replace picture'));
    await _tap(tester, find.text('Save picture'));
    expect(find.textContaining('Firebase denied'), findsOneWidget);
    expect(find.text('Profile picture saved.'), findsNothing);
    expect(_avatar(tester).picture, original);

    pictures.removeFailure = FirebaseException(
      plugin: 'cloud_firestore',
      code: 'unavailable',
    );
    await _tap(tester, find.text('Remove picture'));
    await _tap(tester, find.text('Remove'));
    expect(find.textContaining('Check your connection'), findsOneWidget);
    expect(find.text('Profile picture removed.'), findsNothing);
    expect(_avatar(tester).picture, original);
  });

  testWidgets('A replacement session never receives the previous UID image', (
    tester,
  ) async {
    final auth = _Auth();
    final pictures = _Pictures();
    final previous = _jpeg(105);
    await _mount(tester, auth, pictures, () async => null);
    pictures.stream('owner').add(previous);
    await tester.pumpAndSettle();
    expect(_avatar(tester).picture, previous);
    await _tap(tester, find.byTooltip('Account'));

    auth.switchTo(_User('other', 'Other Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Account'), findsNothing);
    expect(_avatar(tester).picture, isNull);
    expect(_avatar(tester).initials, 'OP');
    pictures.stream('owner').add(previous);
    await tester.pumpAndSettle();
    expect(_avatar(tester).picture, isNull);
    final current = _jpeg(185);
    pictures.stream('other').add(current);
    await tester.pumpAndSettle();
    expect(_avatar(tester).picture, current);
    expect(pictures.watched, ['owner', 'other']);
  });

  testWidgets('Unreadable avatar bytes show initials', (tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: ProfileAvatar(
            radius: 32,
            initials: 'OA',
            picture: Uint8List.fromList([0, 1, 2, 3]),
          ),
        ),
      );
      final provider = tester.widget<Image>(find.byType(Image)).image;
      final stream = provider.resolve(ImageConfiguration.empty);
      final decoded = Completer<void>();
      final listener = ImageStreamListener(
        (_, _) => decoded.complete(),
        onError: (_, _) => decoded.complete(),
      );
      stream.addListener(listener);
      try {
        await decoded.future;
      } finally {
        stream.removeListener(listener);
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('OA'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Controls and initials fit a narrow screen at double text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final auth = _Auth();
    final pictures = _Pictures();
    await _mount(tester, auth, pictures, () async => _jpeg(50));
    pictures.stream('owner').add(_jpeg(20));
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('Account'));
    await _tap(tester, find.text('Replace picture'));
    expect(find.text('Preview profile picture'), findsOneWidget);
    await _tap(tester, find.text('Cancel'));
    expect(tester.takeException(), isNull);
  });
}
