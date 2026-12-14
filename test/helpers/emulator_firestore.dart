// ignore_for_file: subtype_of_sealed_class

import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:cloud_firestore/cloud_firestore.dart';

/// Helper to generate an unsigned test JWT for the Firestore Emulator.
String makeEmulatorJwt(String uid, [Map<String, dynamic> claims = const {}]) {
  final header = base64Url
      .encode(utf8.encode(jsonEncode({'alg': 'none', 'typ': 'JWT'})))
      .replaceAll('=', '');
  final payloadMap = {
    'sub': uid,
    'user_id': uid,
    'uid': uid,
    ...claims,
  };
  final payload = base64Url
      .encode(utf8.encode(jsonEncode(payloadMap)))
      .replaceAll('=', '');
  return '$header.$payload.';
}

Map<String, dynamic> encodeFields(Map<String, dynamic> data) {
  final fields = <String, dynamic>{};
  for (final entry in data.entries) {
    fields[entry.key] = encodeValue(entry.value);
  }
  return fields;
}

Map<String, dynamic> encodeValue(dynamic value) {
  if (value == null) {
    return {'nullValue': null};
  } else if (value is bool) {
    return {'booleanValue': value};
  } else if (value is int) {
    return {'integerValue': value.toString()};
  } else if (value is double) {
    return {'doubleValue': value};
  } else if (value is String) {
    return {'stringValue': value};
  } else if (value is Timestamp) {
    return {'timestampValue': value.toDate().toUtc().toIso8601String()};
  } else if (value is DateTime) {
    return {'timestampValue': value.toUtc().toIso8601String()};
  } else if (value is List) {
    return {'arrayValue': {'values': value.map(encodeValue).toList()}};
  } else if (value is Map) {
    final sub = <String, dynamic>{};
    for (final e in value.entries) {
      sub[e.key.toString()] = encodeValue(e.value);
    }
    return {'mapValue': {'fields': sub}};
  }
  return {'stringValue': value.toString()};
}

Map<String, dynamic> decodeFields(Map<String, dynamic>? fields) {
  if (fields == null) return {};
  final result = <String, dynamic>{};
  for (final entry in fields.entries) {
    result[entry.key] = decodeValue(entry.value as Map<String, dynamic>);
  }
  return result;
}

dynamic decodeValue(Map<String, dynamic> val) {
  if (val.containsKey('stringValue')) return val['stringValue'];
  if (val.containsKey('integerValue')) {
    return int.tryParse(val['integerValue'].toString()) ?? 0;
  }
  if (val.containsKey('doubleValue')) return (val['doubleValue'] as num).toDouble();
  if (val.containsKey('booleanValue')) return val['booleanValue'] == true;
  if (val.containsKey('timestampValue')) {
    final dt = DateTime.parse(val['timestampValue'] as String);
    return Timestamp.fromDate(dt);
  }
  if (val.containsKey('nullValue')) return null;
  if (val.containsKey('arrayValue')) {
    final list = val['arrayValue']?['values'] as List? ?? [];
    return list.map((item) => decodeValue(item as Map<String, dynamic>)).toList();
  }
  if (val.containsKey('mapValue')) {
    final subFields = val['mapValue']?['fields'] as Map<String, dynamic>? ?? {};
    return decodeFields(subFields);
  }
  return null;
}

/// A real HTTP-backed [FirebaseFirestore] that communicates with the local Firestore Emulator
/// (127.0.0.1:8080) and enforces security rules, schema parsing, and query filters.
class EmulatorFirestore implements FirebaseFirestore {
  final String host;
  final String projectId;
  String? activeAuthUid;
  bool simulateNetworkError = false;

  EmulatorFirestore({
    this.host = '127.0.0.1:8080',
    this.projectId = 'ryubreedacedemia',
    this.activeAuthUid,
  });

  String get baseUrl =>
      'http://$host/v1/projects/$projectId/databases/(default)/documents';

  Map<String, String> getHeaders({bool isAdmin = false}) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
    };
    if (isAdmin) {
      headers['Authorization'] = 'Bearer owner';
    } else if (activeAuthUid != null) {
      headers['Authorization'] = 'Bearer ${makeEmulatorJwt(activeAuthUid!)}';
    }
    return headers;
  }

  /// Direct admin seeding that bypasses client security rules
  Future<void> adminSetDoc(String path, Map<String, dynamic> data) async {
    final cleanPath = path.startsWith('/') ? path.substring(1) : path;
    final url = Uri.parse('$baseUrl/$cleanPath');
    final res = await http.patch(
      url,
      headers: getHeaders(isAdmin: true),
      body: jsonEncode({'fields': encodeFields(data)}),
    );
    if (res.statusCode >= 400) {
      throw Exception('adminSetDoc failed on $path (${res.statusCode}): ${res.body}');
    }
    notifyPathChanged(cleanPath);
  }

  /// Direct admin delete that bypasses client security rules
  Future<void> adminDeleteDoc(String path) async {
    final cleanPath = path.startsWith('/') ? path.substring(1) : path;
    final url = Uri.parse('$baseUrl/$cleanPath');
    final res = await http.delete(url, headers: getHeaders(isAdmin: true));
    if (res.statusCode >= 400 && res.statusCode != 404) {
      throw Exception('adminDeleteDoc failed on $path (${res.statusCode}): ${res.body}');
    }
    notifyPathChanged(cleanPath);
  }

  final StreamController<String> _changeController = StreamController<String>.broadcast();
  Stream<String> get onPathChanged => _changeController.stream;

  void notifyPathChanged(String docOrColPath) {
    if (_changeController.isClosed) return;
    _changeController.add(docOrColPath);
  }

  /// Direct admin get that bypasses client security rules
  Future<Map<String, dynamic>?> adminGetDoc(String path) async {
    final cleanPath = path.startsWith('/') ? path.substring(1) : path;
    final url = Uri.parse('$baseUrl/$cleanPath');
    final res = await http.get(url, headers: getHeaders(isAdmin: true));
    if (res.statusCode == 404) return null;
    if (res.statusCode >= 400) {
      throw Exception('adminGetDoc failed on $path (${res.statusCode}): ${res.body}');
    }
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    return decodeFields(json['fields'] as Map<String, dynamic>?);
  }

  @override
  EmulatorCollectionReference collection(String collectionPath) {
    final cleanPath = collectionPath.startsWith('/')
        ? collectionPath.substring(1)
        : collectionPath;
    return EmulatorCollectionReference(this, cleanPath);
  }

  @override
  EmulatorWriteBatch batch() {
    return EmulatorWriteBatch(this);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class EmulatorCollectionReference
    implements CollectionReference<Map<String, dynamic>> {
  @override
  final EmulatorFirestore firestore;
  @override
  final String path;

  EmulatorCollectionReference(this.firestore, this.path);

  @override
  EmulatorDocumentReference doc([String? documentPath]) {
    final id = documentPath ?? 'auto_${DateTime.now().microsecondsSinceEpoch}';
    return EmulatorDocumentReference(firestore, '$path/$id', id);
  }

  @override
  EmulatorQuery where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) {
    return EmulatorQuery(
      firestore,
      path,
      field: field.toString(),
      isGreaterThanOrEqualTo: isGreaterThanOrEqualTo,
      isEqualTo: isEqualTo,
    );
  }

  @override
  Future<EmulatorQuerySnapshot> get([GetOptions? options]) async {
    return EmulatorQuery(firestore, path).get(options);
  }

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    var prevDocs = <String, EmulatorQueryDocumentSnapshot>{};
    Future<EmulatorQuerySnapshot> buildSnapshot() async {
      final snap = await get();
      final nextDocs = {for (final d in snap.docs) d.id: d};
      final changes = <DocumentChange<Map<String, dynamic>>>[];
      for (final d in snap.docs) {
        if (!prevDocs.containsKey(d.id)) {
          changes.add(EmulatorDocumentChange(DocumentChangeType.added, d));
        } else if (jsonEncode(prevDocs[d.id]!.data()) != jsonEncode(d.data())) {
          changes.add(EmulatorDocumentChange(DocumentChangeType.modified, d));
        }
      }
      for (final entry in prevDocs.entries) {
        if (!nextDocs.containsKey(entry.key)) {
          changes.add(EmulatorDocumentChange(DocumentChangeType.removed, entry.value));
        }
      }
      prevDocs = nextDocs;
      return EmulatorQuerySnapshot(snap.docs, changes);
    }

    StreamSubscription<String>? pathSub;
    late final StreamController<QuerySnapshot<Map<String, dynamic>>> controller;
    controller = StreamController<QuerySnapshot<Map<String, dynamic>>>(
      onListen: () async {
        pathSub = firestore.onPathChanged.listen((changed) async {
          if (changed == path || changed.startsWith('$path/')) {
            try {
              if (!controller.isClosed) controller.add(await buildSnapshot());
            } catch (e, st) {
              if (!controller.isClosed) controller.addError(e, st);
            }
          }
        });
        try {
          if (!controller.isClosed) controller.add(await buildSnapshot());
        } catch (e, st) {
          if (!controller.isClosed) controller.addError(e, st);
        }
      },
      onCancel: () async {
        await pathSub?.cancel();
        if (!controller.isClosed) await controller.close();
      },
    );
    return controller.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class EmulatorQuery implements Query<Map<String, dynamic>> {
  @override
  final EmulatorFirestore firestore;
  final String path;
  final String? field;
  final Object? isGreaterThanOrEqualTo;
  final Object? isEqualTo;

  EmulatorQuery(
    this.firestore,
    this.path, {
    this.field,
    this.isGreaterThanOrEqualTo,
    this.isEqualTo,
  });

  @override
  EmulatorQuery where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) {
    return EmulatorQuery(
      firestore,
      path,
      field: field.toString(),
      isGreaterThanOrEqualTo: isGreaterThanOrEqualTo,
      isEqualTo: isEqualTo,
    );
  }

  @override
  Future<EmulatorQuerySnapshot> get([GetOptions? options]) async {
    if (firestore.simulateNetworkError) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
        message: 'Simulated network offline',
      );
    }

    final url = Uri.parse('${firestore.baseUrl}/$path');
    final res = await http.get(url, headers: firestore.getHeaders());

    if (res.statusCode == 403) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Permission denied: ${res.body}',
      );
    }
    if (res.statusCode == 404) {
      return EmulatorQuerySnapshot([]);
    }
    if (res.statusCode >= 400) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'internal',
        message: 'Query failed (${res.statusCode}): ${res.body}',
      );
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final rawDocs = json['documents'] as List? ?? [];
    final docs = <EmulatorQueryDocumentSnapshot>[];

    for (final raw in rawDocs) {
      final docMap = raw as Map<String, dynamic>;
      final name = docMap['name'] as String? ?? '';
      final docId = name.split('/').last;
      final data = decodeFields(docMap['fields'] as Map<String, dynamic>?);

      // Apply in-memory where filter matching query parameters
      if (field != null) {
        final minVal = isGreaterThanOrEqualTo;
        if (minVal != null) {
          final val = data[field];
          if (val == null) continue;
          if (val is num && minVal is num) {
            if (val < minVal) continue;
          }
        }
        if (isEqualTo != null) {
          if (data[field] != isEqualTo) continue;
        }
      }

      docs.add(EmulatorQueryDocumentSnapshot(docId, '$path/$docId', data));
    }

    return EmulatorQuerySnapshot(docs);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class EmulatorDocumentReference
    implements DocumentReference<Map<String, dynamic>> {
  @override
  final EmulatorFirestore firestore;
  @override
  final String path;
  @override
  final String id;

  EmulatorDocumentReference(this.firestore, this.path, this.id);

  @override
  EmulatorCollectionReference collection(String collectionPath) {
    return EmulatorCollectionReference(firestore, '$path/$collectionPath');
  }

  @override
  Future<EmulatorDocumentSnapshot> get([GetOptions? options]) async {
    if (firestore.simulateNetworkError) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
        message: 'Simulated network offline',
      );
    }

    final url = Uri.parse('${firestore.baseUrl}/$path');
    final res = await http.get(url, headers: firestore.getHeaders());

    if (res.statusCode == 403) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Permission denied: ${res.body}',
      );
    }
    if (res.statusCode == 404) {
      return EmulatorDocumentSnapshot(id, path, null, exists: false);
    }
    if (res.statusCode >= 400) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'internal',
        message: 'Document get failed (${res.statusCode}): ${res.body}',
      );
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final data = decodeFields(json['fields'] as Map<String, dynamic>?);
    return EmulatorDocumentSnapshot(id, path, data, exists: true);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    if (firestore.simulateNetworkError) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
        message: 'Simulated network offline',
      );
    }

    final url = Uri.parse('${firestore.baseUrl}/$path');
    final res = await http.patch(
      url,
      headers: firestore.getHeaders(),
      body: jsonEncode({'fields': encodeFields(data)}),
    );

    if (res.statusCode == 403) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Permission denied: ${res.body}',
      );
    }
    if (res.statusCode >= 400) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'internal',
        message: 'Document set failed (${res.statusCode}): ${res.body}',
      );
    }
    firestore.notifyPathChanged(path);
  }

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    StreamSubscription<String>? pathSub;
    late final StreamController<DocumentSnapshot<Map<String, dynamic>>> controller;
    controller = StreamController<DocumentSnapshot<Map<String, dynamic>>>(
      onListen: () async {
        pathSub = firestore.onPathChanged.listen((changed) async {
          if (changed == path) {
            try {
              if (!controller.isClosed) controller.add(await get());
            } catch (e, st) {
              if (!controller.isClosed) controller.addError(e, st);
            }
          }
        });
        try {
          if (!controller.isClosed) controller.add(await get());
        } catch (e, st) {
          if (!controller.isClosed) controller.addError(e, st);
        }
      },
      onCancel: () async {
        await pathSub?.cancel();
        if (!controller.isClosed) await controller.close();
      },
    );
    return controller.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class EmulatorWriteBatch implements WriteBatch {
  final EmulatorFirestore firestore;
  final List<Future<void> Function()> _operations = [];

  EmulatorWriteBatch(this.firestore);

  @override
  void set<T>(
    DocumentReference<T> document,
    T data, [
    SetOptions? options,
  ]) {
    final docRef = document as EmulatorDocumentReference;
    final mapData = data as Map<String, dynamic>;
    _operations.add(() async {
      await docRef.set(mapData, options);
    });
  }

  @override
  Future<void> commit() async {
    if (firestore.simulateNetworkError) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
        message: 'Simulated network offline',
      );
    }
    for (final op in _operations) {
      await op();
    }
    _operations.clear();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class EmulatorDocumentChange
    implements DocumentChange<Map<String, dynamic>> {
  @override
  final DocumentChangeType type;
  @override
  final EmulatorQueryDocumentSnapshot doc;

  EmulatorDocumentChange(this.type, this.doc);

  @override
  int get newIndex => 0;

  @override
  int get oldIndex => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class EmulatorQuerySnapshot
    implements QuerySnapshot<Map<String, dynamic>> {
  @override
  final List<EmulatorQueryDocumentSnapshot> docs;
  @override
  final List<DocumentChange<Map<String, dynamic>>> docChanges;

  EmulatorQuerySnapshot(this.docs, [this.docChanges = const []]);

  @override
  int get size => docs.length;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class EmulatorQueryDocumentSnapshot
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  @override
  final String id;
  final String path;
  final Map<String, dynamic> _data;

  EmulatorQueryDocumentSnapshot(this.id, this.path, this._data);

  @override
  bool get exists => true;

  @override
  Map<String, dynamic> data() => _data;

  @override
  dynamic get(Object field) => _data[field.toString()];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class EmulatorDocumentSnapshot
    implements DocumentSnapshot<Map<String, dynamic>> {
  @override
  final String id;
  final String path;
  final Map<String, dynamic>? _data;
  @override
  final bool exists;

  EmulatorDocumentSnapshot(this.id, this.path, this._data, {required this.exists});

  @override
  Map<String, dynamic>? data() => _data;

  @override
  dynamic get(Object field) => _data?[field.toString()];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
