import 'dart:io';

/// Replace a file only after its complete contents have been flushed to disk.
Future<void> writeStringAtomically(File destination, String contents) async {
  await destination.parent.create(recursive: true);
  final directory = await destination.parent.createTemp('.xconnect-write-');
  try {
    final temporary = File('${directory.path}/content');
    await temporary.writeAsString(contents, flush: true);
    await temporary.rename(destination.path);
  } finally {
    if (await directory.exists()) await directory.delete(recursive: true);
  }
}
