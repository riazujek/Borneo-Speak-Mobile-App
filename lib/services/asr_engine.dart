import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:onnxruntime/onnxruntime.dart';
import 'package:record/record.dart';

/// Result of one listening attempt.
class AsrResult {
  /// The recognised word, or null when the app should say "didn't catch that".
  final String? word;

  /// Probability of the best label (0..1), even when rejected.
  final double confidence;

  /// Best label even if it was rejected (useful for debugging and demos).
  final String topLabel;

  /// Why the result was rejected, or null when [word] is set.
  final String? rejectReason;

  /// Probability of every label.
  final Map<String, double> probs;

  const AsrResult({
    required this.word,
    required this.confidence,
    required this.topLabel,
    required this.probs,
    this.rejectReason,
  });

  bool get accepted => word != null;
}

/// Offline 10-word Iban recogniser (proof of concept).
///
/// The ONNX model takes raw 16 kHz mono audio ([1, 32000] floats in [-1, 1])
/// and returns 11 logits (10 words + silence). Log-mel features and
/// normalisation happen inside the model, so no audio maths is needed here.
class BorneoSpeakASR {
  /// Below this top probability the answer is rejected.
  /// 0.5 gave about 96% accuracy on about 80% of utterances in cross-validation.
  static const double threshold = 0.5;

  /// Peak amplitude below this is treated as "nobody spoke". The model
  /// normalises the peak internally, so a silent room would otherwise be
  /// boosted into noise.
  static const double minPeak = 0.01;

  /// How long to record. The loudest 2 s of it is sent to the model.
  static const Duration recordFor = Duration(milliseconds: 3300);

  /// The first part of every recording is thrown away. It holds the sound of
  /// the finger tap on the screen, which can be louder than a quiet word.
  static const Duration skipStart = Duration(milliseconds: 300);

  late OrtSession _session;
  late List<String> _labels;
  late String _silenceLabel;
  late int _sampleRate;
  late int _window;
  late String _inputName;
  late String _outputName;

  final AudioRecorder _recorder = AudioRecorder();
  bool _ready = false;
  bool _busy = false;

  bool get isReady => _ready;
  List<String> get labels => List.unmodifiable(_labels);
  String get silenceLabel => _silenceLabel;

  Future<void> initialize() async {
    final meta = json.decode(
      await rootBundle.loadString('assets/asr/asr_labels.json'),
    ) as Map<String, dynamic>;
    _labels = (meta['labels'] as List).map((e) => e.toString()).toList();
    _silenceLabel = (meta['silence_label'] ?? '_silence').toString();
    _sampleRate = (meta['sample_rate'] as num?)?.toInt() ?? 16000;
    _window = (meta['window_samples'] as num?)?.toInt() ?? 32000;
    _inputName = (meta['input_name'] ?? 'audio').toString();
    _outputName = (meta['output_name'] ?? 'logits').toString();

    OrtEnv.instance.init();
    final opts = OrtSessionOptions();
    final bytes = await rootBundle.load('assets/asr/asr_model.onnx');
    _session = OrtSession.fromBuffer(bytes.buffer.asUint8List(), opts);
    _ready = true;
  }

  /// Ask for the microphone permission (shows the Android dialog if needed).
  Future<bool> ensurePermission() => _recorder.hasPermission();

  /// Record [recordFor], pick the loudest 2 s and classify it.
  /// Throws a [StateError] if the mic permission is missing.
  Future<AsrResult> listenOnce() async {
    if (!_ready) throw StateError('ASR engine not initialised');
    if (_busy) throw StateError('Already listening');
    _busy = true;
    try {
      if (!await _recorder.hasPermission()) {
        throw StateError('Microphone permission denied');
      }

      if (await _recorder.isRecording()) await _recorder.stop();

      final stream = await _recorder.startStream(
        RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: _sampleRate,
          numChannels: 1,
        ),
      );
      final builder = BytesBuilder(copy: false);
      final sub = stream.listen(builder.add);
      await Future.delayed(recordFor);
      await _recorder.stop();
      await sub.cancel();

      final all = _pcm16ToFloat(builder.takeBytes());
      final skip = (_sampleRate * skipStart.inMilliseconds / 1000).round();
      final samples =
          all.length > skip ? Float32List.sublistView(all, skip) : all;
      final window = _pickLoudestWindow(samples);
      return await classify(window);
    } finally {
      _busy = false;
    }
  }

  /// Classify exactly [_window] samples (raw audio in [-1, 1]).
  Future<AsrResult> classify(Float32List window) async {
    var peak = 0.0;
    for (final s in window) {
      final a = s.abs();
      if (a > peak) peak = a;
    }
    if (peak < minPeak) {
      return AsrResult(
        word: null,
        confidence: 0,
        topLabel: _silenceLabel,
        probs: const {},
        rejectReason: 'too_quiet',
      );
    }

    final logits = await _runModel(window);
    final probs = _softmax(logits);

    var best = 0;
    for (var i = 1; i < probs.length; i++) {
      if (probs[i] > probs[best]) best = i;
    }
    final top = _labels[best];
    final map = {for (var i = 0; i < _labels.length; i++) _labels[i]: probs[i]};

    String? reason;
    if (top == _silenceLabel) {
      reason = 'silence';
    } else if (probs[best] < threshold) {
      reason = 'low_confidence';
    }
    return AsrResult(
      word: reason == null ? top : null,
      confidence: probs[best],
      topLabel: top,
      probs: map,
      rejectReason: reason,
    );
  }

  /// Compare the Dart output with the Python output for the same input.
  /// Returns a human-readable report. Needs assets/asr/test_input.f32 and
  /// assets/asr/test_expected.json.
  Future<String> selfTest() async {
    if (!_ready) return 'Engine not initialised';
    final raw = await rootBundle.load('assets/asr/test_input.f32');
    final n = raw.lengthInBytes ~/ 4;
    if (n != _window) {
      return 'FAIL: test_input.f32 has $n samples, model expects $_window';
    }
    final input = Float32List(n);
    for (var i = 0; i < n; i++) {
      input[i] = raw.getFloat32(i * 4, Endian.little);
    }
    final expected = json.decode(
      await rootBundle.loadString('assets/asr/test_expected.json'),
    ) as Map<String, dynamic>;
    final expLogits =
        (expected['logits'] as List).map((e) => (e as num).toDouble()).toList();

    final got = await _runModel(input);
    var maxDiff = 0.0;
    for (var i = 0; i < expLogits.length && i < got.length; i++) {
      maxDiff = math.max(maxDiff, (expLogits[i] - got[i]).abs());
    }
    var gotBest = 0;
    var expBest = 0;
    for (var i = 1; i < got.length; i++) {
      if (got[i] > got[gotBest]) gotBest = i;
      if (expLogits[i] > expLogits[expBest]) expBest = i;
    }
    final ok = maxDiff < 1e-2 && gotBest == expBest;
    return '${ok ? 'PASS' : 'FAIL'}\n'
        'max logit difference: ${maxDiff.toStringAsExponential(2)}\n'
        'Dart predicts: ${_labels[gotBest]}\n'
        'Python predicts: ${_labels[expBest]}\n'
        'true label: ${expected['true_label']}';
  }

  Future<void> dispose() async {
    try {
      await _recorder.dispose();
    } catch (_) {}
    if (_ready) {
      _session.release();
      _ready = false;
    }
  }

  // ---------------------------------------------------------------------
  // internals
  // ---------------------------------------------------------------------

  Future<List<double>> _runModel(Float32List window) async {
    final input = OrtValueTensor.createTensorWithDataList(
      window,
      [1, _window],
    );
    final runOpts = OrtRunOptions();
    List<OrtValue?>? outputs;
    try {
      outputs = await _session.runAsync(runOpts, {_inputName: input});
      if (outputs == null || outputs.isEmpty) {
        throw StateError('Model returned no output');
      }
      final flat = _flatten(outputs[0]?.value);
      if (flat.length != _labels.length) {
        throw StateError(
          'Model returned ${flat.length} values, expected ${_labels.length}',
        );
      }
      return flat;
    } finally {
      input.release();
      runOpts.release();
      outputs?.forEach((o) => o?.release());
    }
  }

  static List<double> _flatten(Object? v) {
    if (v is List) {
      final out = <double>[];
      for (final e in v) {
        out.addAll(_flatten(e));
      }
      return out;
    }
    if (v is num) return [v.toDouble()];
    return const [];
  }

  static List<double> _softmax(List<double> logits) {
    final m = logits.reduce(math.max);
    final exps = logits.map((x) => math.exp(x - m)).toList();
    final sum = exps.fold<double>(0, (a, b) => a + b);
    return exps.map((e) => e / sum).toList();
  }

  static Float32List _pcm16ToFloat(Uint8List bytes) {
    final n = bytes.lengthInBytes ~/ 2;
    final bd = ByteData.sublistView(bytes);
    final out = Float32List(n);
    for (var i = 0; i < n; i++) {
      out[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return out;
  }

  /// Return exactly [_window] samples centred on the loudest 0.4 s.
  Float32List _pickLoudestWindow(Float32List x) {
    final out = Float32List(_window);
    if (x.length <= _window) {
      // Short recording: centre it in the window (rest stays zero).
      final off = (_window - x.length) ~/ 2;
      out.setRange(off, off + x.length, x);
      return out;
    }

    // Prefix sum of squared samples, so any block's energy is O(1).
    final cum = Float64List(x.length + 1);
    for (var i = 0; i < x.length; i++) {
      cum[i + 1] = cum[i] + x[i] * x[i];
    }
    final block = (_sampleRate * 0.4).round(); // 0.4 s
    final hop = (_sampleRate * 0.05).round(); // 50 ms
    var bestStart = 0;
    var bestEnergy = -1.0;
    for (var s = 0; s + block <= x.length; s += hop) {
      final e = cum[s + block] - cum[s];
      if (e > bestEnergy) {
        bestEnergy = e;
        bestStart = s;
      }
    }
    final centre = bestStart + block ~/ 2;
    final start =
        (centre - _window ~/ 2).clamp(0, x.length - _window).toInt();
    out.setRange(0, _window, x, start);
    return out;
  }
}
