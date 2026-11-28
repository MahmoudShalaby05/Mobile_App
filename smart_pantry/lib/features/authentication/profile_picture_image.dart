import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as image;
import 'package:image_picker/image_picker.dart';

const maxProfilePictureBytes = 64 * 1024;
const maxProfilePictureDimension = 256;
const maxProfileSourceBytes = 16 * 1024 * 1024;
const maxProfileSourcePixels = 24000000;

final pickProfilePictureProvider = Provider<Future<Uint8List?> Function()>(
  (ref) => () async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    if (await file.length() > maxProfileSourceBytes) {
      throw const FormatException('Choose an image smaller than 16 MiB.');
    }
    return prepareProfilePicture(await file.readAsBytes());
  },
);

bool _isJpeg(Uint8List bytes) =>
    bytes.length >= 4 && bytes[0] == 0xff && bytes[1] == 0xd8;

bool _isSupportedSource(Uint8List bytes) {
  if (bytes.length < 12) return false;
  final png = listEquals(bytes.sublist(0, 8), const [
    137,
    80,
    78,
    71,
    13,
    10,
    26,
    10,
  ]);
  final webp =
      String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP';
  return _isJpeg(bytes) || png || webp;
}

/// Validate the small JPEG header before storing or handing bytes to the UI.
bool isProfileThumbnail(Uint8List bytes) {
  if (bytes.length > maxProfilePictureBytes || !_isJpeg(bytes)) return false;
  try {
    final info = image.JpegDecoder().startDecode(bytes);
    return info != null &&
        info.width > 0 &&
        info.height > 0 &&
        info.width <= maxProfilePictureDimension &&
        info.height <= maxProfilePictureDimension;
  } catch (_) {
    return false;
  }
}

Future<Uint8List> prepareProfilePicture(Uint8List source) async {
  if (source.length > maxProfileSourceBytes) {
    throw const FormatException('Choose an image smaller than 16 MiB.');
  }
  if (!_isSupportedSource(source)) {
    throw const FormatException('Choose a JPEG, PNG, or WebP image.');
  }

  final buffer = await ui.ImmutableBuffer.fromUint8List(source);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final width = descriptor.width;
      final height = descriptor.height;
      if (width <= 0 ||
          height <= 0 ||
          width * height > maxProfileSourcePixels) {
        throw const FormatException('Choose an image under 24 megapixels.');
      }
      final scale = math.min(
        1.0,
        maxProfilePictureDimension / math.max(width, height),
      );
      final codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (width * scale).round()),
        targetHeight: math.max(1, (height * scale).round()),
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          final pixels = await frame.image.toByteData(
            format: ui.ImageByteFormat.rawStraightRgba,
          );
          if (pixels == null) {
            throw const FormatException('Could not read this image.');
          }
          return await compute(_encodeThumbnail, (
            pixels,
            frame.image.width,
            frame.image.height,
          ));
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException(
      'Could not read this image. Choose another one.',
    );
  } finally {
    buffer.dispose();
  }
}

Uint8List _encodeThumbnail((ByteData, int, int) input) {
  final (pixels, width, height) = input;
  final rgba = image.Image.fromBytes(
    width: width,
    height: height,
    bytes: pixels.buffer,
    bytesOffset: pixels.offsetInBytes,
    numChannels: 4,
    order: image.ChannelOrder.rgba,
  );
  // Create a fresh pixel-only image, which carries no source EXIF metadata.
  final rgb = image.Image(width: width, height: height);
  image.fill(rgb, color: image.ColorRgb8(250, 248, 240));
  image.compositeImage(rgb, rgba);
  for (final quality in [85, 70, 55]) {
    final jpeg = image.encodeJpg(rgb, quality: quality);
    if (jpeg.length <= maxProfilePictureBytes) return jpeg;
  }
  throw const FormatException('This image could not fit within 64 KiB.');
}
