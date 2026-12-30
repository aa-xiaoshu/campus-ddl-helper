import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../core/models/task_item.dart';
import 'ai_notice_extractor.dart';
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
  Future<OfflineOcrResult> recognizeImageFile(
    String filePath, {
    TaskKind? defaultKind,
  }) async {
    final trimmedPath = filePath.trim();
    if (trimmedPath.isEmpty) {
      return const OfflineOcrResult(rawRows: [], drafts: []);
    }

    final inputImage = InputImage.fromFilePath(trimmedPath);
    final recognizer = TextRecognizer(script: TextRecognitionScript.chinese);

    try {
      final recognized = await recognizer.processImage(inputImage);
      final blocks = <OcrTextBlock>[];
      for (final block in recognized.blocks) {
        for (final line in block.lines) {
          final cleanedText = AiNoticeExtractor.normalizeSimplifiedAndClean(
            line.text.replaceAll(RegExp(r'\s+'), ' '),
          );
          if (cleanedText.isEmpty) continue;

          final box = line.boundingBox;
          if (!box.left.isFinite ||
              !box.top.isFinite ||
              !box.right.isFinite ||
              !box.bottom.isFinite) {
            continue;
          }

          blocks.add(
            OcrTextBlock(
              text: cleanedText,
              left: box.left,
              top: box.top,
              right: box.right,
              bottom: box.bottom,
            ),
          );
        }
      }

      if (blocks.isEmpty) {
        return const OfflineOcrResult(rawRows: [], drafts: []);
      }

      // 确定性排序，避免不同设备 MLKit 返回顺序抖动导致行聚类不稳定
      blocks.sort((a, b) {
        final topCmp = a.top.compareTo(b.top);
        if (topCmp != 0) return topCmp;
        final leftCmp = a.left.compareTo(b.left);
        if (leftCmp != 0) return leftCmp;
        final bottomCmp = a.bottom.compareTo(b.bottom);
        if (bottomCmp != 0) return bottomCmp;
        return a.text.compareTo(b.text);
      });

      final rows = ChineseNoticeParser.clusterBlocksIntoRows(blocks);
      if (rows.isEmpty) {
        return const OfflineOcrResult(rawRows: [], drafts: []);
      }
      final drafts = ChineseNoticeParser.parseMultiLineText(
        rows.join('\n'),
        defaultKind: defaultKind,
      );
      return OfflineOcrResult(rawRows: rows, drafts: drafts);
    } finally {
      await recognizer.close();
    }
  }
}
