import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'chinese_notice_parser.dart';

class OfflineOcrResult {
  const OfflineOcrResult({
    required this.rawRows,
    required this.drafts,
  });

  final List<String> rawRows;
  final List<ParsedTaskDraft> drafts;
}

/// 纯本地离线中文 OCR 服务（0 API Key、0 联网、不依赖 Google Play 服务）。
/// 使用 google_mlkit_text_recognition 内嵌中文模型 + 坐标分行聚类还原表格/通知结构。
class OfflineOcrService {
  Future<OfflineOcrResult> recognizeImageFile(String filePath) async {
    final inputImage = InputImage.fromFilePath(filePath);
    final recognizer = TextRecognizer(script: TextRecognitionScript.chinese);

    try {
      final recognized = await recognizer.processImage(inputImage);
      final blocks = <OcrTextBlock>[];
      for (final block in recognized.blocks) {
        for (final line in block.lines) {
          final box = line.boundingBox;
          blocks.add(
            OcrTextBlock(
              text: line.text,
              left: box.left,
              top: box.top,
              right: box.right,
              bottom: box.bottom,
            ),
          );
        }
      }

      final rows = ChineseNoticeParser.clusterBlocksIntoRows(blocks);
      final drafts = ChineseNoticeParser.parseFromOcrBlocks(blocks);
      return OfflineOcrResult(rawRows: rows, drafts: drafts);
    } finally {
      await recognizer.close();
    }
  }
}
