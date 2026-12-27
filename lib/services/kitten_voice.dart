/// Standard Lab uses Android TTS. The optional voice-build script replaces
/// this stub only in its separate working copy.
class KittenVoice {
  static const enabled = false;
  Future<bool> speak(String text, {bool next = false}) async => false;
  Future<void> stop() async {}
  void dispose() {}
}
