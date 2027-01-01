import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:slipbook/data/storage/image_processor.dart';

Future<File> _writeJpeg(Directory dir, int width, int height) async {
  final image = img.Image(width: width, height: height);
  for (final pixel in image) {
    pixel.setRgb(pixel.x % 256, pixel.y % 256, (pixel.x * pixel.y) % 256);
  }
  final file = File(p.join(dir.path, 'photo_${width}x$height.jpg'));
  await file.writeAsBytes(img.encodeJpg(image, quality: 95));
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('只处理常见位图扩展名', () {
    expect(ImageProcessor.canProcess('a.JPG'), isTrue);
    expect(ImageProcessor.canProcess('a.jpeg'), isTrue);
    expect(ImageProcessor.canProcess('a.png'), isTrue);
    expect(ImageProcessor.canProcess('a.webp'), isTrue);
    expect(ImageProcessor.canProcess('a.pdf'), isFalse);
    expect(ImageProcessor.canProcess('a.docx'), isFalse);
    expect(ImageProcessor.canProcess('noext'), isFalse);
  });

  test('大图按长边压到 1600 且体积变小', () async {
    final temp = await Directory.systemTemp.createTemp('slipbook-img-');
    addTearDown(() => temp.delete(recursive: true));
    final source = await _writeJpeg(temp, 2400, 1600);
    final before = await source.length();
    expect(before, greaterThan(ImageProcessor.skipBelowBytes));

    final processor = ImageProcessor(temporaryRoot: temp.path);
    final result = await processor.compress(source.path);

    expect(result, isNotNull);
    expect(result!.ext, '.jpg');
    expect(result.bytes, lessThan(before));

    final decoded = img.decodeImage(await File(result.path).readAsBytes());
    expect(decoded, isNotNull);
    expect(decoded!.width, lessThanOrEqualTo(ImageProcessor.maxEdge));
    expect(decoded.height, lessThanOrEqualTo(ImageProcessor.maxEdge));
    expect(decoded.width, greaterThan(decoded.height));
  });

  test('小于 200 KB 的小图原样保留', () async {
    final temp = await Directory.systemTemp.createTemp('slipbook-small-');
    addTearDown(() => temp.delete(recursive: true));
    final source = await _writeJpeg(temp, 320, 200);
    expect(await source.length(), lessThanOrEqualTo(ImageProcessor.skipBelowBytes));

    final processor = ImageProcessor(temporaryRoot: temp.path);
    expect(await processor.compress(source.path), isNull);
  });

  test('非图片文件不处理', () async {
    final temp = await Directory.systemTemp.createTemp('slipbook-pdf-');
    addTearDown(() => temp.delete(recursive: true));
    final file = File(p.join(temp.path, 'note.pdf'));
    await file.writeAsBytes(List<int>.filled(400 * 1024, 7));

    final processor = ImageProcessor(temporaryRoot: temp.path);
    expect(await processor.compress(file.path), isNull);
  });

  test('带透明通道的大图也能压小（PNG 压不动时铺白底转 JPEG）', () async {
    final temp = await Directory.systemTemp.createTemp('slipbook-png-');
    addTearDown(() => temp.delete(recursive: true));
    final image = img.Image(width: 800, height: 800, numChannels: 4);
    final random = Random(7);
    for (final pixel in image) {
      pixel.setRgba(
        random.nextInt(256),
        random.nextInt(256),
        random.nextInt(256),
        random.nextInt(256),
      );
    }
    final source = File(p.join(temp.path, 'shot.png'));
    await source.writeAsBytes(img.encodePng(image, level: 1));
    final before = await source.length();
    expect(before, greaterThan(ImageProcessor.skipBelowBytes));

    final processor = ImageProcessor(temporaryRoot: temp.path);
    final result = await processor.compress(source.path);

    expect(result, isNotNull);
    expect(result!.bytes, lessThan(before));
    expect(['.png', '.jpg'], contains(result.ext));
    final decoded = img.decodeImage(await File(result.path).readAsBytes());
    expect(decoded!.width, lessThanOrEqualTo(ImageProcessor.maxEdge));
  });
}