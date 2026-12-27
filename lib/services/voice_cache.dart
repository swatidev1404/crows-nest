import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

typedef VoiceAsset = ({int bytes, String digest, String cue, String mood});

class VoiceCache {
  static const essentialLimit = 5000000;
  static const regularLimit = 20000000;
  static const trialLimit = 5000000;
  static const extras = <String,VoiceAsset>{
    'underway': (bytes:12033, digest:'545cc2751ed3c30b0c1320de18423b9375c5d024aa45d5184561ce824207ba3b', cue:'start', mood:'brisk'),
    'finished': (bytes:12033, digest:'f05e9f016195cb89793cb542edc2589a43bd3514cfb7be2402543b6faf62c69a', cue:'done', mood:'encouraging'),
  };
  static Future<VoiceCache>? _shared;
  static Future<VoiceCache> open() async {
    final root = await getApplicationSupportDirectory();
    return _shared ??= VoiceCache(Directory('${root.path}/redscarf-v1')).init();
  }

  final Directory dir;
  final Map<String,VoiceAsset> catalogue;
  final int regular, trial;
  final DateTime Function() now;
  VoiceCache(this.dir, {this.catalogue = extras, this.regular = regularLimit,
    this.trial = trialLimit, DateTime Function()? clock}) : now = clock ?? DateTime.now;

  final _stats = <String,Map<String,num>>{};
  File _file(String key) => File('${dir.path}/$key.mp3');
  File get _index => File('${dir.path}/usage.json');
  int get bytes => _stats.keys.fold<int>(0,(n,k) => n + catalogue[k]!.bytes);
  int get count => _stats.length;
  bool contains(String key) => _stats.containsKey(key);
  bool _valid(String k, Uint8List data) => data.length == catalogue[k]?.bytes &&
      sha256.convert(data).toString() == catalogue[k]!.digest;
  Map<String,num> _new() => {'last':now().millisecondsSinceEpoch, 'plays':0,'heat':0};

  Future<VoiceCache> init() async {
    await dir.create(recursive:true);
    Map previous = {};
    try { previous = jsonDecode(_index.readAsStringSync()) as Map; } catch (_) {}
    for (final file in dir.listSync(followLinks:false).whereType<File>()) {
      if (file.path == _index.path) continue;
      final name = file.uri.pathSegments.last;
      final key = name.split('.').first;
      if (!catalogue.containsKey(key) || name != '$key.mp3' ||
          file.lengthSync() != catalogue[key]!.bytes || !_valid(key,file.readAsBytesSync())) {
        file.deleteSync();
        continue;
      }
      _stats[key] = _new();
      try {
        final old = Map<String,num>.from(previous[key] as Map);
        if (_new().keys.every(old.containsKey)) _stats[key] = old;
      } catch (_) {}
    }
    _trim(false,0);
    _trim(true,0);
    _save();
    return this;
  }

  void _save() {
    final temp = File('${dir.path}/index.tmp');
    temp.writeAsStringSync(jsonEncode(_stats));
    temp.renameSync(_index.path);
  }

  double _score(String key) {
    final row = _stats[key]!;
    final age = max(0,now().millisecondsSinceEpoch - row['last']!);
    return ((1 + row['heat']!) * pow(0.5, age / (14 * Duration.millisecondsPerDay))).toDouble();
  }

  void _remove(String key) {
    final file = _file(key);
    if (file.existsSync()) file.deleteSync();
    _stats.remove(key);
  }

  void _trim(bool frequent,int incoming) {
    final keys = _stats.keys.where((k) => (_stats[k]!['plays']! >= 2) == frequent).toList()
      ..sort((a,b) => _score(a).compareTo(_score(b)));
    var total = keys.fold<int>(incoming,(n,k) => n + catalogue[k]!.bytes);
    for (final k in keys) {
      if (total <= (frequent ? regular : trial)) break;
      _remove(k);
      total -= catalogue[k]!.bytes;
    }
  }

  // No await between admission and rename. Temp files count against the limit.
  void install(String key, Uint8List data) {
    if (!_valid(key,data) || data.length > trial || data.length > regular) {
      throw const FormatException('Invalid recording');
    }
    if (contains(key)) return;
    _trim(false,data.length);
    final temp = File('${dir.path}/voice.tmp');
    try {
      temp.writeAsBytesSync(data,flush:true);
      temp.renameSync(_file(key).path);
    } finally {
      if (temp.existsSync()) temp.deleteSync();
    }
    _stats[key] = _new();
    _save();
  }

  Uint8List? read(String key) {
    if (!contains(key)) return null;
    final file = _file(key);
    if (file.existsSync() && file.lengthSync() == catalogue[key]!.bytes) {
      final data = file.readAsBytesSync();
      if (_valid(key,data)) return data;
    }
    _remove(key);
    _save();
    return null;
  }

  void played(String key) {
    final row = _stats[key];
    if (row == null) return;
    row['heat'] = min(32,_score(key));
    row['last'] = now().millisecondsSinceEpoch;
    row['plays'] = row['plays']! + 1;
    if (row['plays'] == 2) _trim(true,0);
    _save();
  }

  void clear() {
    for (final key in _stats.keys.toList()) { _remove(key); }
    _save();
  }

  // Only called from the explicit Settings action. No identifiers or chat data.
  Future<void> download() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds:10);
    try {
      for (final key in catalogue.keys) {
        if (read(key) != null) continue;
        final uri = Uri.https('raw.githubusercontent.com',
            '/swatidev1404/crows-nest/main/voice-packs/redscarf/v1/$key.mp3');
        final request = await client.getUrl(uri);
        request.followRedirects = false;
        final response = await request.close().timeout(const Duration(seconds:12));
        if (response.statusCode != 200) throw const HttpException('Voice download failed');
        final buffer = BytesBuilder();
        await for (final block in response.timeout(const Duration(seconds:10))) {
          if (buffer.length + block.length > catalogue[key]!.bytes) {
            throw const FormatException('Recording too large');
          }
          buffer.add(block);
        }
        install(key,buffer.takeBytes());
      }
    } finally { client.close(force:true); }
  }
}
