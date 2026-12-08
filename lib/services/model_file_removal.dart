/// One place that logs every removal of a model file, and the companion
/// files a model leaves next to it (#3331).
///
/// Anlass #3317: a verified Smart Mode model vanished and nothing in the log
/// said when or why, because the deletes wrote no line on success. Every code
/// path that removes a model file (speech, Parakeet, Smart Mode, imported
/// models) now names it here with a reason, so the next case is traceable.
///
/// The log line names the catalog file or a model id and the size, never a
/// user-chosen name or path inside the user's home: model files of the
/// catalog carry fixed names, imported models are logged by id.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/logging/app_logger.dart';
import 'download_fragment_guard.dart';
import 'file_verification_service.dart';

final _log = AppLogger('ModelFiles');

/// Why a model file is removed. [why] goes into the log as is.
enum ModelFileRemovalReason {
  /// The user deleted the model (library, settings), after a confirmation.
  userDeleted('deleted by the user'),

  /// An existing file failed its pinned SHA-256 before a new download.
  checksumMismatch('failed its pinned SHA-256'),

  /// An existing file does not have the catalog size.
  sizeMismatch('size differs from the catalog'),

  /// A finished download replaces the file at the destination.
  replacedByDownload('replaced by a finished download'),

  /// A damaged file is removed so it can be downloaded again.
  damaged('damaged, removed for a fresh download'),

  /// A retired model version is removed after the switch to its successor.
  retired('retired model version'),

  /// The factory reset removes all speech models.
  factoryReset('factory reset');

  const ModelFileRemovalReason(this.why);
  final String why;
}

/// Logs that [path] (or the model folder at [path]) is about to be removed
/// for [reason]. [label] replaces the file name in the log, for files whose
/// name the user chose (imported models: pass their id).
void logModelFileRemoval(
  String path,
  ModelFileRemovalReason reason, {
  String? label,
}) {
  final name = label ?? p.basename(path);
  int? bytes;
  try {
    final file = File(path);
    if (file.existsSync()) bytes = file.lengthSync();
  } on FileSystemException {
    bytes = null;
  }
  final size = bytes == null ? '' : ' ($bytes B)';
  _log.info('Removing model file $name$size: ${reason.why}');
}

/// The files WhisPaste keeps next to the model at [modelPath]: the
/// verification stamp, the download lock, a partial download and its
/// identity.
List<String> modelCompanionPaths(String modelPath) => [
  verifiedStampPath(modelPath),
  downloadLockPath(modelPath),
  '$modelPath.tmp',
  fragmentIdentityPath(modelPath),
];

/// Removes the companion files of the model at [modelPath] after the model
/// itself is gone, so no stamp or lock outlives it.
///
/// Call only while no download of [modelPath] runs: the lock is held by a
/// running download (see [DownloadFileLock]). Failures are logged, never
/// thrown; a leftover companion is harmless.
Future<void> removeModelCompanions(String modelPath) async {
  var removed = 0;
  for (final path in modelCompanionPaths(modelPath)) {
    final file = File(path);
    try {
      if (file.existsSync()) {
        await file.delete();
        removed++;
      }
    } on FileSystemException catch (e) {
      _log.warning('Could not remove ${p.basename(path)}: ${e.message}');
    }
  }
  if (removed > 0) {
    _log.info('Removed $removed companion file(s) of ${p.basename(modelPath)}');
  }
}

/// Notes a model that was verified once but is gone now: removed outside
/// WhisPaste (Finder, a cleaner, the system's storage recommendations) or by
/// a version before #3331 that did not log deletes. Logged once: the orphaned
/// stamp is removed with the note. Returns whether a stamp was found.
Future<bool> noteVanishedModelFile(String modelPath) async {
  final stamp = File(verifiedStampPath(modelPath));
  try {
    if (!stamp.existsSync() || File(modelPath).existsSync()) return false;
    final verifiedAt = stamp.lastModifiedSync().toUtc().toIso8601String();
    _log.warning(
      'Model file ${p.basename(modelPath)} is missing although it was '
      'verified at $verifiedAt; it was removed outside WhisPaste or before '
      'deletes were logged',
    );
    await stamp.delete();
    return true;
  } on FileSystemException catch (e) {
    _log.warning(
      'Could not check the stamp of ${p.basename(modelPath)}: ${e.message}',
    );
    return false;
  }
}
