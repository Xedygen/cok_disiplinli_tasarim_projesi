// Camera glue: preview, recording, and ArUco detection on live frames.
// The math lives in tracking.dart; this file only moves pixels.

import 'dart:async';
import 'dart:ffi';

import 'package:camera/camera.dart';
import 'package:ffi/ffi.dart';
import 'package:opencv_dart/opencv_dart.dart' as cv;

import 'tracking.dart';

class Detection {
  final Duration t;
  final Corners? robot;
  final Corners? box;
  final Corners? station;
  const Detection(this.t, this.robot, this.box, [this.station]);
}

class MarkerCamera {
  final CameraController controller;
  final _detector = cv.ArucoDetector.create(
    cv.ArucoDictionary.predefined(cv.PredefinedDictionaryType.DICT_4X4_50),
    cv.ArucoDetectorParameters.empty(),
  );
  final _out = StreamController<Detection>.broadcast();
  final _clock = Stopwatch()..start();
  bool _busy = false;

  MarkerCamera._(this.controller);

  /// Opens the back camera. Throws [CameraException] if there is none or
  /// permission is denied; the caller shows that to the user.
  static Future<MarkerCamera> open() async {
    final cams = await availableCameras();
    if (cams.isEmpty) {
      throw CameraException('no_camera', 'This device has no camera');
    }
    final back = cams.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cams.first,
    );
    final c = CameraController(
      back,
      // 1080p: the 4.5 cm box marker is read reliably only up to ~1.5 m at 720p.
      ResolutionPreset.veryHigh,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );
    await c.initialize();
    final mc = MarkerCamera._(c);
    await c.startImageStream(mc._onFrame);
    return mc;
  }

  Stream<Detection> get detections => _out.stream;

  /// Elapsed time on the same clock the detections use.
  Duration get now => _clock.elapsed;

  Future<void> startRecording() async {
    await controller.stopImageStream();
    await controller.startVideoRecording(onAvailable: _onFrame);
  }

  Future<XFile> stopRecording() async {
    final f = await controller.stopVideoRecording();
    await controller.startImageStream(_onFrame);
    return f;
  }

  // Frames arrive faster than detection runs; drop frames while busy.
  void _onFrame(CameraImage img) {
    if (_busy) return;
    _busy = true;
    final t = _clock.elapsed;
    _detect(img)
        .then((d) {
          if (!_out.isClosed) {
            _out.add(
              Detection(
                t,
                d[robotMarkerId],
                d[boxMarkerId],
                d[stationMarkerId],
              ),
            );
          }
        })
        .catchError((Object e) {
          if (!_out.isClosed) _out.addError(e);
        })
        .whenComplete(() => _busy = false);
  }

  Future<Map<int, Corners>> _detect(CameraImage img) async {
    // Y plane of YUV420 is the grayscale image ArUco needs. Copy it into
    // native memory in one memcpy: a per-byte Dart copy of a 1280x720 frame
    // blocks the UI thread (which is the Android main thread) and causes an ANR.
    final y = img.planes.first;
    final stride = y.bytesPerRow;
    final h = img.height;
    final buf = calloc<Uint8>(stride * h);
    buf.asTypedList(stride * h).setRange(0, y.bytes.length, y.bytes);
    final full = cv.Mat.fromBuffer(h, stride, cv.MatType.CV_8UC1, buf.cast());
    final mat = full.region(cv.Rect(0, 0, img.width, h));
    try {
      final (corners, ids, rejected) = await _detector.detectMarkersAsync(mat);
      final out = <int, Corners>{};
      final idList = ids.toList();
      final cornerList = corners.toList();
      for (var i = 0; i < idList.length; i++) {
        out[idList[i]] = [for (final p in cornerList[i]) Pt(p.x, p.y)];
      }
      corners.dispose();
      ids.dispose();
      rejected.dispose();
      return out;
    } finally {
      mat.dispose();
      full.dispose();
      calloc.free(buf);
    }
  }

  Future<void> dispose() async {
    await _out.close();
    await controller.dispose();
    _detector.dispose();
  }
}
