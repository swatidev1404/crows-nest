import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crows_nest/services/redscarf_voice.dart';
import 'package:crows_nest/services/voice_cache.dart';

void main() {
  final data = Uint8List.fromList([1,2,3]);
  final catalog = {for (final k in ['a','b','c','d'])
    k:(bytes:3,digest:sha256.convert(data).toString(),cue:'start',mood:'warm')};
  late Directory dir;
  late VoiceCache cache;
  var clock = DateTime(2027);
  Future<VoiceCache> open() => VoiceCache(dir,catalogue:catalog,regular:6,trial:6,clock:()=>clock).init();
  setUp(() async {
    dir = Directory.systemTemp.createTempSync();
    cache = await open();
  });
  tearDown(() => dir.deleteSync(recursive:true));
  test('Budget and actual shipped recording sizes', () {
    expect(VoiceCache.essentialLimit + VoiceCache.regularLimit + VoiceCache.trialLimit,30000000);
    final size = RedscarfVoice.essentials.fold<int>(0,(n,k) => n+File('assets/audio/rs_$k.mp3').lengthSync());
    expect(size,lessThanOrEqualTo(VoiceCache.essentialLimit));
    for (final pair in VoiceCache.extras.entries) {
      final bytes = File('voice-packs/redscarf/v1/${pair.key}.mp3').readAsBytesSync();
      expect(bytes.length,pair.value.bytes);
      expect(sha256.convert(bytes).toString(),pair.value.digest);
    }
  });
  test('Least recently used trials leave first and corrupt files are removed', () async {
    cache.install('a',data);
    clock = clock.add(const Duration(days:1));
    cache.install('b',data);
    cache.install('c',data);
    expect(cache.contains('a'),isFalse);
    expect(cache.bytes,6);
    File('${dir.path}/b.mp3').writeAsBytesSync([0,0,0]);
    cache = await open();
    expect(cache.count,1);
    expect(cache.read('c'),data);
    cache.clear();
    expect(cache.bytes,0);
  });
  test('Frequent clips survive restart but old favourites decay', () async {
    void promote(String k) {
      cache.install(k,data);
      cache.played(k);
      cache.played(k);
    }
    promote('a');
    for (var i=0;i<10;i++) { cache.played('a'); }
    promote('b');
    cache = await open();
    clock = clock.add(const Duration(hours:1));
    promote('c');
    expect(cache.contains('a'),isTrue);
    clock = clock.add(const Duration(days:180));
    cache.played('c');
    promote('d');
    expect(cache.contains('a'),isFalse);
    expect(cache.bytes,6);
  });
  test('Invalid downloads cannot evict a valid recording', () {
    cache.install('a',data);
    expect(()=>cache.install('b',Uint8List(3)),throwsFormatException);
    expect(cache.read('a'),data);
  });
  test('Spoken confirmations leave unique responses to Android', () {
    expect(RedscarfVoice.cue('Saved to calendar.'),'saved');
    expect(RedscarfVoice.cue('Reading paused. 20 min so far.'),'pause');
    expect(RedscarfVoice.cue('Meet Sam tomorrow at 8'),isNull);
  });
}
