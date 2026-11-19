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

  /// Moves a recorded video next to the reports and returns its file name and
  /// SHA-256, which go into the report body so the video is covered by the chain.
  Future<({String name, String sha256})> addVideo(
    String path,
    String name,
  ) async {
    await dir.create(recursive: true);
    final dst = await File(path).copy('${dir.path}/$name');
    await File(path).delete();
    final digest = await sha256.bind(dst.openRead()).first;
    return (name: name, sha256: digest.toString());
  }

  /// A file in the report folder; [name] comes from report JSON, so refuse paths.
  File fileOf(String name) {
    if (name.isEmpty ||
        name.contains('/') ||
        name.contains('\\') ||
        name.contains('..')) {
      throw ArgumentError.value(name, 'name', 'not a plain file name');
    }
    return File('${dir.path}/$name');
  }

  /// Recomputes a stored video's hash; false if missing, changed or a bad name.
  Future<bool> verifyVideo(String name, String expectedSha256) async {
    final File f;
    try {
      f = fileOf(name);
    } on ArgumentError {
      return false;
    }
    if (!await f.exists()) return false;
    return (await sha256.bind(f.openRead()).first).toString() == expectedSha256;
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

  /// Re-checks the hash chain and every report's video SHA-256 (R-D-9).
  /// video is null for a report without a video.
  Future<List<({StoredReport report, bool? video})>> verifyAll() async {
    final out = <({StoredReport report, bool? video})>[];
    for (final r in await loadAll()) {
      final v = r.body['video'];
      bool? ok;
      if (v is Map && v['file'] is String && v['sha256'] is String) {
        ok = await verifyVideo(v['file'] as String, v['sha256'] as String);
      }
      out.add((report: r, video: ok));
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
