import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

class CapturePermissionDenied implements Exception {
  const CapturePermissionDenied(this.kind);
  final String kind;
}

abstract class CaptureDevice {
  Stream<double> get microphoneLevel;
  Future<void> startRecording();
  Future<String?> stopRecording();
  Future<void> play(String path);
  Future<void> stopPlayback();
  Future<String?> pickCamera();
  Future<String?> pickGallery();
  Future<void> speakTotal(int total);
  Future<List<String>> availableSpeechLanguages();
  Future<void> dispose();
}

class PhoneCaptureDevice implements CaptureDevice {
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _player = AudioPlayer();
  final ImagePicker _picker = ImagePicker();
  final FlutterTts _tts = FlutterTts();
  StreamSubscription<Amplitude>? _amplitudeSubscription;
  final StreamController<double> _levels = StreamController<double>.broadcast();

  @override
  Stream<double> get microphoneLevel => _levels.stream;

  @override
  Future<void> startRecording() async {
    // No permission is requested until the artisan taps Talk.
    final permission = await Permission.microphone.request();
    if (!permission.isGranted) {
      throw const CapturePermissionDenied('microphone');
    }
    final directory = await getTemporaryDirectory();
    final path =
        '${directory.path}/capture-${DateTime.now().microsecondsSinceEpoch}.m4a';
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        sampleRate: 44100,
        numChannels: 1,
      ),
      path: path,
    );
    _amplitudeSubscription = _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 100))
        .listen((amplitude) {
          // Convert dBFS to the 0–1 level used only by the orb painter.
          _levels.add(((amplitude.current + 60) / 60).clamp(0.0, 1.0));
        });
  }

  @override
  Future<String?> stopRecording() async {
    await _amplitudeSubscription?.cancel();
    _amplitudeSubscription = null;
    return _recorder.stop();
  }

  @override
  Future<void> play(String path) => _player.play(DeviceFileSource(path));
  @override
  Future<void> stopPlayback() => _player.stop();

  Future<String?> _pick(ImageSource source) async {
    // Gallery uses the Android photo picker; it needs no broad storage permission.
    if (source == ImageSource.camera) {
      final permission = await Permission.camera.request();
      if (!permission.isGranted) throw const CapturePermissionDenied('camera');
    }
    final selected = await _picker.pickImage(source: source);
    if (selected == null) return null;
    final directory = await getTemporaryDirectory();
    final target =
        '${directory.path}/capture-${DateTime.now().microsecondsSinceEpoch}.jpg';
    final compressed = await FlutterImageCompress.compressAndGetFile(
      selected.path,
      target,
      minWidth: 1800,
      minHeight: 1800,
      quality: 88,
      format: CompressFormat.jpeg,
      keepExif: false,
    );
    if (compressed == null) {
      throw const FileSystemException('Image preparation failed');
    }
    return compressed.path;
  }

  @override
  Future<String?> pickCamera() => _pick(ImageSource.camera);
  @override
  Future<String?> pickGallery() => _pick(ImageSource.gallery);

  @override
  Future<List<String>> availableSpeechLanguages() async {
    final values = await _tts.getLanguages;
    return values is List
        ? values.map((value) => value.toString()).toList()
        : [];
  }

  @override
  Future<void> speakTotal(int total) async {
    final available = await availableSpeechLanguages();
    final language = ['en-NG', 'en-GB', 'en-US']
        .where(
          (candidate) => available.any(
            (entry) => entry.toLowerCase() == candidate.toLowerCase(),
          ),
        )
        .firstOrNull;
    if (language == null) {
      throw StateError('No English speech voice is installed');
    }
    await _tts.setLanguage(language);
    await _tts.setSpeechRate(0.45);
    await _tts.speak('Total $total naira');
  }

  @override
  Future<void> dispose() async {
    await _amplitudeSubscription?.cancel();
    await _levels.close();
    await _recorder.dispose();
    await _player.dispose();
    await _tts.stop();
  }
}
