// Tamper-evident report storage, R-D-9 and link L4 in docs/interfaces.md.
//
// Each report carries the SHA-256 of the previous one and its own hash over
// the canonical JSON body. Editing, deleting or reordering any report breaks
// verification of it and of every report after it. The result screen shows the
// short hash so the jury can write it on the evaluation form; that anchors the
// chain outside the phone, so recomputing all hashes after an edit is caught too.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

const _genesis =
    '0000000000000000000000000000000000000000000000000000000000000000';

class StoredReport {
  final String file;
  final Map<String, dynamic> body;
  final String hash;
  final bool valid;
  const StoredReport(this.file, this.body, this.hash, this.valid);
}

class ReportStore {
  final Directory dir;
  ReportStore(this.dir);

  /// Appends [body] to the chain and returns its hash.
  Future<String> append(Map<String, dynamic> body) async {
    await dir.create(recursive: true);
    final existing = await _files();
    final prevHash = existing.isEmpty
        ? _genesis
        : (jsonDecode(await existing.last.readAsString()) as Map)['hash']
              as String;
    final seq = existing.length + 1;
    final full = {...body, 'seq': seq, 'prev_hash': prevHash};
    final hash = hashBody(full);
    final name = 'report_${seq.toString().padLeft(5, '0')}.json';
    final f = File('${dir.path}/$name');
    // Never overwrite: an existing file means the chain is out of sync.
    if (await f.exists()) {
      throw FileSystemException(
        'report already exists, chain out of sync',
        f.path,
      );
    }
    await f.writeAsString(jsonEncode({...full, 'hash': hash}), flush: true);
    return hash;
  }

  /// Loads every report and checks the chain, oldest first.
  Future<List<StoredReport>> loadAll() async {
    final out = <StoredReport>[];
    var prev = _genesis;
    var chainOk = true;
    for (final f in await _files()) {
      Map<String, dynamic> j;
      try {
        j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      } on FormatException {
        chainOk = false;
        out.add(StoredReport(f.uri.pathSegments.last, const {}, '', false));
        continue;
      }
      final stored = j.remove('hash');
      final ok = chainOk && j['prev_hash'] == prev && stored == hashBody(j);
      chainOk = ok;
      prev = stored is String ? stored : '';
      out.add(StoredReport(f.uri.pathSegments.last, j, prev, ok));
    }
    return out;
  }

  Future<List<File>> _files() async {
    if (!await dir.exists()) return [];
    final files = await dir
        .list()
        .where((e) => e is File && e.path.endsWith('.json'))
        .cast<File>()
        .toList();
    files.sort((a, b) => a.path.compareTo(b.path));
    return files;
  }
}

/// SHA-256 over JSON with keys sorted at every level, so hashing does not
/// depend on map insertion order.
String hashBody(Map<String, dynamic> body) =>
    sha256.convert(utf8.encode(jsonEncode(_canonical(body)))).toString();

Object? _canonical(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => k.toString()).toList()..sort();
    return {for (final k in keys) k: _canonical(v[k])};
  }
  if (v is List) return v.map(_canonical).toList();
  return v;
}
