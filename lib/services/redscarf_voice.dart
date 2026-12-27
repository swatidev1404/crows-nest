import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'voice_cache.dart';

class RedscarfVoice {
  static const essentials = {'enable','start','pause','resume','log','done','saved','cancel'};
  static String? cue(String text) {
    if (text == 'Saved to calendar.') return 'saved';
    if (text == 'Cancelled.') return 'cancel';
    if (text == 'I’ll read my replies aloud.') return 'enable';
    if (text.startsWith('Started ') && text.endsWith('Say “Pause” or “Done”.')) return 'start';
    if (text.startsWith('Logged ')) return text.contains(', starting at ') ? 'done' : 'log';
    if (text.endsWith(' so far.')) {
      if (text.contains(' paused. ')) return 'pause';
      if (text.contains(' resumed. ')) return 'resume';
    }
    return null;
  }

  AudioPlayer? _player;
  int _generation = 0;
  final _alternate = <String>{};

  Future<bool> play(String text) async {
    final key = cue(text);
    if (key == null) return false;
    final token = ++_generation;
    try {
      String? extra;
      VoiceCache? cache;
      Uint8List? data;
      if (!_alternate.add(key)) {
        _alternate.remove(key);
        for (final entry in VoiceCache.extras.entries) {
          if (entry.value.cue != key) continue;
          try {
            cache = await VoiceCache.open();
            data = cache.read(entry.key);
            if (data != null) extra = entry.key;
          } catch (_) {}
          break;
        }
      }
      data ??= (await rootBundle.load('assets/audio/rs_$key.mp3')).buffer.asUint8List();
      if (token != _generation) return true;
      final player = _player ??= AudioPlayer();
      await player.play(BytesSource(data, mimeType:'audio/mpeg'));
      if (extra != null && token == _generation) {
        try { cache?.played(extra); } catch (_) {}
      }
      return true;
    } catch (_) { return token != _generation; }
  }

  Future<void> stop() async {
    ++_generation;
    try { await _player?.stop(); } catch (_) {}
  }

  void dispose() {
    ++_generation;
    _player?.dispose();
  }
}
