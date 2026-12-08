/// Every model file removal is logged with its reason, companions go with
/// the model, and a verified model that vanished is noted once (#3331).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'package:whispaste/services/download_fragment_guard.dart';
import 'package:whispaste/services/file_verification_service.dart';
import 'package:whispaste/services/http_model_fetcher.dart';
import 'package:whispaste/services/model_file_removal.dart';

/// Reading the existing file fails, as on a locked or unreadable disk.
class _UnreadableVerifier extends FileVerificationService {
  const _UnreadableVerifier();

  @override
  Future<VerificationResult> verifyStamped(
    File file,
    String expectedHash,
  ) async => const VerificationIoError(error: 'read failed');
}

/// Fails every request: no download may start in these tests.
class _NoNetwork implements HttpClientAdapter {
  var calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    calls++;
    throw StateError('no network in this test');
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late Directory dir;
  late String model;
  late List<String> lines;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('wp_model_removal_');
    model = p.join(dir.path, 'model.gguf');
    Logger.root.level = Level.ALL;
    lines = <String>[];
    final sub = Logger.root.onRecord.listen((r) => lines.add(r.message));
    addTearDown(sub.cancel);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('the removal log names file, size and reason, no folder', () {
    File(model).writeAsBytesSync(List.filled(10, 1));
    logModelFileRemoval(model, ModelFileRemovalReason.userDeleted);

    final line = lines.singleWhere((l) => l.startsWith('Removing model'));
    expect(line, contains('model.gguf (10 B)'));
    expect(line, contains(ModelFileRemovalReason.userDeleted.why));
    expect(line, isNot(contains(dir.path)));
  });

  test('a label replaces the user-chosen name', () {
    logModelFileRemoval(
      p.join(dir.path, 'Mein Diktat-Modell'),
      ModelFileRemovalReason.userDeleted,
      label: 'imported model abc',
    );
    expect(lines.join('\n'), isNot(contains('Mein Diktat-Modell')));
    expect(lines.join('\n'), contains('imported model abc'));
  });

  test('stamp, lock, fragment and identity go with the model', () async {
    for (final path in modelCompanionPaths(model)) {
      File(path).writeAsStringSync('x');
    }
    final unrelated = File(p.join(dir.path, 'other.gguf.verified.json'))
      ..writeAsStringSync('x');

    await removeModelCompanions(model);

    for (final path in modelCompanionPaths(model)) {
      expect(File(path).existsSync(), isFalse, reason: path);
    }
    expect(unrelated.existsSync(), isTrue);
    expect(modelCompanionPaths(model), contains(verifiedStampPath(model)));
    expect(modelCompanionPaths(model), contains(downloadLockPath(model)));
  });

  group('vanished model', () {
    test('a stamp without its model is logged once and cleaned up', () async {
      File(verifiedStampPath(model)).writeAsStringSync('{}');

      expect(await noteVanishedModelFile(model), isTrue);
      expect(File(verifiedStampPath(model)).existsSync(), isFalse);
      expect(lines.where((l) => l.contains('is missing')), hasLength(1));

      expect(await noteVanishedModelFile(model), isFalse);
      expect(lines.where((l) => l.contains('is missing')), hasLength(1));
    });

    test('a present model keeps its stamp and logs nothing', () async {
      File(model).writeAsStringSync('m');
      File(verifiedStampPath(model)).writeAsStringSync('{}');

      expect(await noteVanishedModelFile(model), isFalse);
      expect(File(verifiedStampPath(model)).existsSync(), isTrue);
      expect(lines.where((l) => l.contains('is missing')), isEmpty);
    });
  });

  group('fetchVerified with an existing file', () {
    test('an unreadable file of the right size is kept, not deleted', () async {
      final bytes = List<int>.filled(32, 3);
      File(model).writeAsBytesSync(bytes);
      final adapter = _NoNetwork();
      final fetcher = HttpModelFetcher(
        dio: Dio()..httpClientAdapter = adapter,
        retryBackoff: const [],
      );

      await expectLater(
        fetcher.fetchVerified(
          sources: const ['https://huggingface.co/org/repo/resolve/a/m.gguf'],
          destPath: model,
          expectedSize: bytes.length,
          expectedSha256: 'f' * 64,
          verifier: const _UnreadableVerifier(),
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(File(model).lengthSync(), bytes.length);
      expect(adapter.calls, 0);
      expect(lines.where((l) => l.startsWith('Removing model')), isEmpty);
    });

    test('a file of the wrong size is removed with its reason', () async {
      File(model).writeAsBytesSync(List.filled(5, 1));
      final fetcher = HttpModelFetcher(
        dio: Dio()..httpClientAdapter = _NoNetwork(),
        retryBackoff: const [],
      );

      await expectLater(
        fetcher.fetchVerified(
          sources: const ['https://huggingface.co/org/repo/resolve/a/m.gguf'],
          destPath: model,
          expectedSize: 32,
          expectedSha256: 'f' * 64,
        ),
        throwsA(anything),
      );
      expect(File(model).existsSync(), isFalse);
      expect(
        lines.where((l) => l.startsWith('Removing model')).single,
        contains(ModelFileRemovalReason.sizeMismatch.why),
      );
    });
  });
}
