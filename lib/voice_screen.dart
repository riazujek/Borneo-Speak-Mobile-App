import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'services/asr_engine.dart';

const Color _accent = Color(0xFFC06C50);

/// Short English meanings for the 10 words the voice model knows.
const Map<String, String> _fallbackMeaning = {
  'makai': 'eat',
  'ngirup': 'drink',
  'tinduk': 'sleep',
  'bejalai': 'to travel, to go on a journey',
  'manah': 'good',
  'rumah': 'house',
  'ai': 'water',
  'pagi': 'morning',
  'gari': 'clothes',
  'terima_kasih': 'thank you',
};

enum _Phase { loading, idle, listening, done, error }

class VoiceTranslationScreen extends StatefulWidget {
  const VoiceTranslationScreen({Key? key}) : super(key: key);

  @override
  State<VoiceTranslationScreen> createState() => _VoiceTranslationScreenState();
}

class _VoiceTranslationScreenState extends State<VoiceTranslationScreen> {
  final BorneoSpeakASR _asr = BorneoSpeakASR();

  _Phase _phase = _Phase.loading;
  AsrResult? _result;
  String? _meaning;
  String? _error;
  DateTime? _lastFinished;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    // Let the page transition finish before loading the model.
    await Future.delayed(const Duration(milliseconds: 400));
    try {
      await _asr.initialize();
      if (mounted) setState(() => _phase = _Phase.idle);
    } catch (e) {
      debugPrint('ASR boot error: $e');
      if (mounted) {
        setState(() {
          _phase = _Phase.error;
          _error = 'The voice engine could not start.\n$e';
        });
      }
    }
  }

  Future<void> _listen() async {
    if (_phase == _Phase.listening || !_asr.isReady) return;
    // Back-to-back guard: let the mic and the room settle after the last try.
    final last = _lastFinished;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(milliseconds: 700)) {
      return;
    }
    // No vibration here on purpose: the mic would record the buzz.
    setState(() {
      _phase = _Phase.listening;
      _result = null;
      _meaning = null;
      _error = null;
    });

    try {
      final r = await _asr.listenOnce();
      String? meaning;
      if (r.word != null) meaning = _meaningFor(r.word!);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _result = r;
        _meaning = meaning;
        _phase = _Phase.done;
        _lastFinished = DateTime.now();
      });
    } on StateError catch (e) {
      if (!mounted) return;
      final denied = e.message.toLowerCase().contains('permission');
      setState(() {
        _phase = _Phase.error;
        _error = denied
            ? 'Microphone access is off.\nTurn it on in Settings > Apps > '
                'BorneoSpeak > Permissions, then come back.'
            : e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.error;
        _error = 'Something went wrong while listening.\n$e';
      });
    }
  }

  /// Short built-in meaning. The dictionary is not used here because its
  /// entries are long and can hold several senses (for "ai" it returned a bird).
  String _meaningFor(String word) =>
      _fallbackMeaning[word] ?? 'No definition available.';

  Future<void> _runSelfTest() async {
    final report = await _asr.selfTest();
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Voice engine self-test'),
        content: Text(report, style: const TextStyle(fontFamily: 'monospace')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _asr.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final ready = _asr.isReady;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          // Long-press the chip to run the Dart-vs-Python self-test.
          GestureDetector(
            onLongPress: ready ? _runSelfTest : null,
            child: Container(
              margin: const EdgeInsets.only(right: 16, top: 12, bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: ready ? _accent.withAlpha(51) : Colors.grey.withAlpha(51),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: ready ? _accent : Colors.grey),
              ),
              child: Center(
                child: Text(
                  ready ? 'Voice Engine Active' : 'Booting Engine...',
                  style: TextStyle(
                    color: ready ? _accent : Colors.grey,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Tap the microphone and say one Iban word.',
              style: TextStyle(color: Colors.grey, fontSize: 18),
            ),
            const SizedBox(height: 24),
            Expanded(child: Center(child: _buildResultArea())),
            const SizedBox(height: 16),
            _buildMicButton(),
            const SizedBox(height: 12),
            Text(
              _statusLabel(),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 24),
            _buildWordChips(),
          ],
        ),
      ),
    );
  }

  String _statusLabel() {
    switch (_phase) {
      case _Phase.loading:
        return 'Starting the voice engine...';
      case _Phase.listening:
        return 'Listening... say the word now';
      case _Phase.error:
        return 'Tap the microphone to try again';
      case _Phase.idle:
      case _Phase.done:
        return 'Tap to speak';
    }
  }

  Widget _buildResultArea() {
    switch (_phase) {
      case _Phase.loading:
        return const CircularProgressIndicator(color: _accent);
      case _Phase.idle:
      case _Phase.listening:
        return const SizedBox.shrink();
      case _Phase.error:
        return Text(
          _error ?? 'Unknown error',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.redAccent, fontSize: 16),
        );
      case _Phase.done:
        final r = _result!;
        if (!r.accepted) return _buildRejected(r);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              r.word!.replaceAll('_', ' '),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 16),
            const Icon(Icons.arrow_downward, color: _accent),
            const SizedBox(height: 16),
            Text(
              _meaning ?? '',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 26, color: _accent),
            ),
            const SizedBox(height: 20),
            Text(
              'Confidence ${(r.confidence * 100).round()}%',
              style: const TextStyle(color: Colors.grey),
            ),
          ],
        );
    }
  }

  Widget _buildRejected(AsrResult r) {
    final String hint;
    switch (r.rejectReason) {
      case 'too_quiet':
      case 'silence':
        hint = 'I could not hear anything. Move closer to the microphone.';
        break;
      default:
        hint = 'I am not sure which word that was. Try again, a little clearer.';
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.hearing_disabled, size: 48, color: Colors.grey),
        const SizedBox(height: 16),
        const Text(
          "Didn't catch that",
          style: TextStyle(fontSize: 32, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        Text(
          hint,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.grey, fontSize: 16),
        ),
        if (r.rejectReason == 'low_confidence') ...[
          const SizedBox(height: 12),
          Text(
            'Best guess: ${r.topLabel.replaceAll('_', ' ')} '
            '(${(r.confidence * 100).round()}%)',
            style: const TextStyle(color: Colors.grey, fontSize: 13),
          ),
        ],
      ],
    );
  }

  Widget _buildMicButton() {
    final listening = _phase == _Phase.listening;
    final enabled = _asr.isReady && !listening;
    return Center(
      child: SizedBox(
        width: 140,
        height: 140,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (listening)
              SizedBox(
                width: 140,
                height: 140,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: BorneoSpeakASR.recordFor,
                  builder: (context, v, _) => CircularProgressIndicator(
                    value: v,
                    strokeWidth: 4,
                    color: _accent,
                    backgroundColor: Colors.grey.withAlpha(51),
                  ),
                ),
              ),
            GestureDetector(
              onTap: enabled ? _listen : null,
              child: Container(
                width: 108,
                height: 108,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: enabled ? _accent : _accent.withAlpha(110),
                ),
                child: Icon(
                  listening ? Icons.graphic_eq : Icons.mic,
                  size: 52,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWordChips() {
    final words = _fallbackMeaning.keys.map((w) => w.replaceAll('_', ' '));
    return Column(
      children: [
        const Text(
          'Words I can hear',
          style: TextStyle(color: Colors.grey, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final w in words)
              Chip(
                label: Text(w, style: const TextStyle(fontSize: 12)),
                backgroundColor: Colors.grey.withAlpha(40),
                side: BorderSide.none,
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
      ],
    );
  }
}
