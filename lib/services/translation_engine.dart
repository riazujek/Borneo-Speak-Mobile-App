import 'dart:convert';


import 'package:flutter/services.dart';
import 'package:onnxruntime/onnxruntime.dart';
// Use your SentencePiece package ONLY for splitting into string pieces.
import 'package:dart_sentencepiece_tokenizer/dart_sentencepiece_tokenizer.dart';

class BorneoSpeakNMT {
  late OrtSession _encoder;
  late OrtSession _decoder;
  late SentencePieceTokenizer _srcSpm;
  late Map<String, int> _vocab; // piece -> id
  late Map<int, String> _idToPiece; // id -> piece

  // Read these from models/iban_nmt_v1/config.json
  static const int eosId = 0;
  static const int unkId = 1;
  static const int padId =
      54795; // = vocab_size - 1 for opus-mt-id-en; CHECK config.json
  static const int maxLen = 128;
  List<int> debugEncode(String text) => _encodeToIds(text);

  Future<void> initializeEngine() async {
    OrtEnv.instance.init();
    final opts = OrtSessionOptions();

    final enc = await rootBundle.load('assets/models/encoder_model.onnx');
    _encoder = OrtSession.fromBuffer(enc.buffer.asUint8List(), opts);

    final dec = await rootBundle.load('assets/models/decoder_model.onnx');
    _decoder = OrtSession.fromBuffer(dec.buffer.asUint8List(), opts);

    final spm = await rootBundle.load('assets/models/source.spm');
    _srcSpm = SentencePieceTokenizer.fromBytes(spm.buffer.asUint8List());

    final vocabJson = json.decode(
      await rootBundle.loadString('assets/models/vocab.json'),
    ) as Map<String, dynamic>;
    _vocab = vocabJson.map((k, v) => MapEntry(k, v as int));
    _idToPiece = {for (final e in _vocab.entries) e.value: e.key};
  }

  List<int> _encodeToIds(String text) {
    // addSpecialTokens: false so the package doesn't add its own <s>/</s>
    final encoding = _srcSpm.encode(text, addSpecialTokens: false);
    final List<String> pieces = encoding.tokens; // e.g. [▁Aku, ▁nyadi, ...]
    final ids = pieces.map((p) => _vocab[p] ?? unkId).toList();
    ids.add(eosId);
    return ids;
  }

  String _decodeIds(List<int> ids) {
    final pieces = ids
        .where((i) => i != eosId && i != padId)
        .map((i) => _idToPiece[i] ?? '')
        .join();
    return pieces.replaceAll('▁', ' ').trim(); // SentencePiece detokenization
  }

  Future<String> translateSentence(String ibanText) async {
    final runOpts = OrtRunOptions();
    final inputIds = _encodeToIds(ibanText);
    final srcLen = inputIds.length;

    // Encoder
    final idsTensor = OrtValueTensor.createTensorWithDataList(inputIds, [
      1,
      srcLen,
    ]);
    final maskTensor = OrtValueTensor.createTensorWithDataList(
      List<int>.filled(srcLen, 1),
      [1, srcLen],
    );

    // CHANGED TO: await _encoder.runAsync
    final encOut = await _encoder.runAsync(runOpts, {
      'input_ids': idsTensor,
      'attention_mask': maskTensor,
    });
    final hidden = encOut?[0]!; // Added null safety check for async return

    // Greedy decoder loop
    final generated = <int>[padId];
    for (int step = 0; step < maxLen; step++) {
      final decIds = OrtValueTensor.createTensorWithDataList(generated, [
        1,
        generated.length,
      ]);

      // CHANGED TO: await _decoder.runAsync
      final decOut = await _decoder.runAsync(runOpts, {
        'input_ids': decIds,
        'encoder_hidden_states': hidden!,
        'encoder_attention_mask': maskTensor,
      });

      final logits = decOut?[0]!.value as List<List<List<double>>>;
      final next = _argmax(logits[0].last);

      decIds.release();
      if (decOut != null) {
        for (final o in decOut) {
          o?.release();
        }
      }

      if (next == eosId) break;
      generated.add(next);
    }

    idsTensor.release();
    maskTensor.release();
    if (encOut != null) {
      for (final o in encOut) {
        o?.release();
      }
    }
    runOpts.release();

    return _decodeIds(generated.sublist(1));
  }

  int _argmax(List<double> probs) {
    int best = 0;
    double bestVal = double.negativeInfinity;
    for (int i = 0; i < probs.length; i++) {
      if (i == padId) continue; // never generate pad
      if (probs[i] > bestVal) {
        bestVal = probs[i];
        best = i;
      }
    }
    return best;
  }
}
