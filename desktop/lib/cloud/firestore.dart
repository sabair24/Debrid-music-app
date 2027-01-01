/// Firestore over its REST API.
///
/// Firestore's wire format types every value — `{"stringValue": "x"}`, `{"integerValue": "3"}` —
/// so the whole job of this file is turning that into ordinary Dart maps and back. It is tedious
/// and it is the entire reason this is one file with no other responsibilities.
///
/// No realtime listeners: REST has none, so callers poll. That is not the compromise it sounds
/// like — this app already polls the catalogue every fifteen seconds, and the two things being
/// watched here (has the PC come online, is there a new download request) are both fine at that
/// pace.
library;

import 'dart:convert';
import 'dart:io' show HttpDate;
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../haperlog.dart';
import 'config.dart';

/// Vanaf deze grootte wordt een antwoord buiten de tekendraad omgezet ([_jsonInIsolate]).
const int kGrootCloudAntwoord = 256 * 1024;

/// JSON uit [bytes], in een eigen isolate. Op het hoogste niveau, zodat de closure alleen [bytes] meeneemt (zie
/// isolate-closure in het geheugen van dit project: een closure in een methode nam `this` mee).
Future<Object?> _jsonInIsolate(Uint8List bytes) => Isolate.run(() => jsonDecode(utf8.decode(bytes)));

class FirestoreException implements Exception {
  const FirestoreException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  /// The session expired, or the rules said no. The caller signs in again rather than retrying.
  bool get isUnauthorized => statusCode == 401 || statusCode == 403;

  /// De dagelijkse gratis limiet van de accountdatabase is op. Niets aan de hand met je muziek.
  bool get isQuotaOp => statusCode == 429;

  @override
  String toString() => message;
}

/// De zin die bij [status] op het scherm hoort, in gewone taal.
///
/// **Waarvoor dit bestaat.** Op 31-08-2026 stond er op het inlogscherm: *"Firestore antwoordde met
/// 429: Quota exceeded.."* — een merknaam, een getal en twee Engelse woorden. Wie dat leest weet
/// niet of zijn muziek weg is, of zijn account, of dat hij iets fout deed. Geen van drieën.
///
/// 429 is bijzonder genoeg om apart te noemen: het gaat vanzelf over, en er is intussen een weg om
/// je pc wél te bereiken. Dat hoort erbij te staan, want anders zit je te wachten zonder te weten
/// waarop.
String firestoreUitleg(int status, String bericht) => switch (status) {
      401 || 403 => 'Je sessie is verlopen of de toegang is geweigerd.',
      429 => 'De accountdatabase heeft zijn daglimiet bereikt. Je muziek en je account zijn in orde '
          '— dit gaat vannacht vanzelf over. Wil je er nu bij: kies "Koppelen met een code", dan '
          'gaat het rechtstreeks naar je pc over je eigen netwerk.',
      >= 500 => 'De accountdatabase is even onbereikbaar ($status). Probeer het zo nog eens.',
      _ => 'Firestore antwoordde met $status${bericht.isEmpty ? '' : ': $bericht'}.',
    };

/// One document: its id and its fields, already flattened to plain Dart.
class FirestoreDoc {
  const FirestoreDoc(this.id, this.data, {this.updateTime, this.serverTijd});
  final String id;
  final Map<String, dynamic> data;
  final DateTime? updateTime;

  /// "Nu" volgens Firestore: de `Date`-kop van het antwoord waarin dit document zat. Samen met
  /// [updateTime] geeft dat de leeftijd van het document met één klok — die van de server. De klok
  /// van dit toestel kan een uur verkeerd staan; zie `lan/verbindingsstand.dart`.
  final DateTime? serverTijd;
}

class Firestore {
  Firestore({required this.token, CloudConfig? config, http.Client? client})
      : config = config ?? CloudConfig.current,
        _http = client ?? http.Client();

  /// The Firebase ID token. Short-lived by design; the caller refreshes it and builds a new
  /// [Firestore] rather than this class knowing about auth.
  final String token;
  final CloudConfig config;
  final http.Client _http;

  static const _timeout = Duration(seconds: 25);

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };

  /// One document, or null when it simply is not there — which is the ordinary case for "has my PC
  /// published itself yet", not an error worth throwing over.
  Future<FirestoreDoc?> get(String path) async {
    final res = await _send(() => _http.get(config.documentsUrl(path), headers: _headers));
    if (res.statusCode == 404) return null;
    final body = _decode(res);
    return _toDoc(body, serverTijd: _datum(res));
  }

  /// Every document in a collection. `pageSize` is generous because the collections here are
  /// small: a handful of devices, a handful of servers, a queue of wishes. With [velden] only those fields come along.
  Future<List<FirestoreDoc>> list(String collectionPath, {int pageSize = 300, List<String>? velden}) async {
    final klok = Stopwatch()..start();
    final res = await _send(() => _http.get(
          config.documentsUrl(collectionPath, {'pageSize': '$pageSize', 'mask.fieldPaths': ?velden}),
          headers: _headers,
        ));
    if (res.statusCode == 404) return const [];
    // Een groot antwoord buiten de tekendraad omzetten. 28-10-2026: de pc hield om de 20,8 s ~150 ms de tekendraad vast,
    // met telkens ~100 MB geheugen erbij en meteen weer weg — precies het ritme van de cloudwachtrij (queue_worker.dart).
    final groot = res.bodyBytes.length >= kGrootCloudAntwoord && res.statusCode >= 200 && res.statusCode < 300;
    final body = groot
        ? switch (await _jsonInIsolate(res.bodyBytes)) {
            final Map<String, dynamic> m => m,
            _ => <String, dynamic>{},
          }
        : _decode(res);
    final docs = body['documents'];
    if (docs is! List) return const [];
    final uit = traagMeten('cloud ${collectionPath.split('/').last} omzetten', () => [
          for (final d in docs)
            if (d is Map<String, dynamic>) _toDoc(d, serverTijd: _datum(res)),
        ]);
    // Alleen de laatste naam van de verzameling: de rest van het pad draagt het account.
    if (groot || klok.elapsedMilliseconds >= 1000) {
      haperCloud('${collectionPath.split('/').last}: ${uit.length} stuks, ${res.bodyBytes.length ~/ 1024} KB, '
          '${klok.elapsedMilliseconds} ms');
    }
    return uit;
  }

  /// Create or overwrite. Only the named fields are touched — everything else in the document
  /// survives, which is what lets the PC write a token into a request the device created without
  /// clobbering what the device said about itself.
  Future<void> set(String path, Map<String, dynamic> fields, {bool merge = true}) async {
    // Firestore needs every merged field named explicitly, as a REPEATED query parameter — without
    // the mask a PATCH is a full replace and the other side's fields vanish. Repeated keys cannot
    // go through a Map, so this is built by hand rather than handed to Uri's queryParameters.
    final mask = merge
        ? fields.keys.map((k) => 'updateMask.fieldPaths=${Uri.encodeQueryComponent(k)}').join('&')
        : '';
    final base = config.documentsUrl(path);
    final url = mask.isEmpty ? base : Uri.parse('$base?$mask');

    final res = await _send(() => _http.patch(
          url,
          headers: _headers,
          body: jsonEncode({'fields': _encodeFields(fields)}),
        ));
    _decode(res);
  }

  Future<void> delete(String path) async {
    final res = await _send(() => _http.delete(config.documentsUrl(path), headers: _headers));
    if (res.statusCode == 404) return;
    _decode(res);
  }

  Future<http.Response> _send(Future<http.Response> Function() call) async {
    try {
      return await call().timeout(_timeout);
    } catch (e) {
      throw FirestoreException('Geen verbinding met Firestore: $e');
    }
  }

  Map<String, dynamic> _decode(http.Response res) {
    final decoded = res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
    final map = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    if (res.statusCode >= 200 && res.statusCode < 300) return map;
    final message = ((map['error'] as Map?)?['message'] ?? '').toString();
    throw FirestoreException(
      firestoreUitleg(res.statusCode, message),
      statusCode: res.statusCode,
    );
  }

  static DateTime? _datum(http.Response res) {
    final kop = res.headers['date'];
    if (kop == null || kop.isEmpty) return null;
    try {
      return HttpDate.parse(kop);
    } catch (_) {
      return null;
    }
  }

  FirestoreDoc _toDoc(Map<String, dynamic> raw, {DateTime? serverTijd}) {
    final name = (raw['name'] ?? '').toString();
    final id = name.contains('/') ? name.split('/').last : name;
    final fields = raw['fields'];
    return FirestoreDoc(
      id,
      fields is Map<String, dynamic> ? _decodeFields(fields) : const {},
      updateTime: DateTime.tryParse((raw['updateTime'] ?? '').toString()),
      serverTijd: serverTijd,
    );
  }

  // ── The typed wire format ──────────────────────────────────────────────────

  static Map<String, dynamic> _encodeFields(Map<String, dynamic> data) =>
      {for (final e in data.entries) e.key: _encodeValue(e.value)};

  static Map<String, dynamic> _encodeValue(Object? v) => switch (v) {
        null => {'nullValue': null},
        final bool b => {'booleanValue': b},
        // Integers go as strings on the wire — Firestore's int64 does not survive JSON's double.
        final int i => {'integerValue': '$i'},
        final double d => {'doubleValue': d},
        final String s => {'stringValue': s},
        final DateTime t => {'timestampValue': t.toUtc().toIso8601String()},
        final List<dynamic> l => {
            'arrayValue': {'values': [for (final e in l) _encodeValue(e)]}
          },
        final Map<dynamic, dynamic> m => {
            'mapValue': {
              'fields': {for (final e in m.entries) '${e.key}': _encodeValue(e.value)}
            }
          },
        _ => {'stringValue': '$v'},
      };

  static Map<String, dynamic> _decodeFields(Map<String, dynamic> fields) =>
      {for (final e in fields.entries) e.key: _decodeValue(e.value)};

  static Object? _decodeValue(Object? raw) {
    if (raw is! Map) return null;
    if (raw.containsKey('nullValue')) return null;
    if (raw.containsKey('booleanValue')) return raw['booleanValue'] == true;
    if (raw.containsKey('integerValue')) return int.tryParse('${raw['integerValue']}') ?? 0;
    if (raw.containsKey('doubleValue')) {
      return (raw['doubleValue'] as num?)?.toDouble() ?? 0.0;
    }
    if (raw.containsKey('stringValue')) return '${raw['stringValue']}';
    if (raw.containsKey('timestampValue')) return DateTime.tryParse('${raw['timestampValue']}');
    if (raw.containsKey('bytesValue')) return base64Decode('${raw['bytesValue']}');
    if (raw.containsKey('arrayValue')) {
      final values = (raw['arrayValue'] as Map?)?['values'];
      if (values is! List) return const [];
      return [for (final v in values) _decodeValue(v)];
    }
    if (raw.containsKey('mapValue')) {
      final f = (raw['mapValue'] as Map?)?['fields'];
      if (f is! Map) return <String, dynamic>{};
      return {for (final e in f.entries) '${e.key}': _decodeValue(e.value)};
    }
    return null;
  }

  void close() => _http.close();
}
