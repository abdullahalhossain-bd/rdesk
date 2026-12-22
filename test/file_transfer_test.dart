import 'package:flutter_test/flutter_test.dart';
import 'package:rdesk_app/file_transfer.dart';

void main() {
  group('file transfer input limits', () {
    test('caps in-memory transfers at 200 MiB', () {
      expect(maxFileBytes, 200 * 1024 * 1024);
    });

    test('strips path components from received filenames', () {
      expect(safeFileName('../../private.txt'), 'private.txt');
      expect(safeFileName(r'..\private.txt'), 'private.txt');
    });

    test('removes leading dots and unsafe filename characters', () {
      expect(safeFileName('...'), 'file');
      expect(safeFileName('report?.txt'), 'report_.txt');
    });
  });
}
