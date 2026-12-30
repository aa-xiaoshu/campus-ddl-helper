import 'package:flutter/services.dart';

import '../core/models/task_item.dart';
import 'chinese_notice_parser.dart';
import 'offline_ocr_service.dart';

enum ImportDocKind { pdf, docx, doc, unsupported }

class DocumentExtraction {
  const DocumentExtraction({
    required this.kind,
    required this.rawText,
    required this.drafts,
    this.renderedPageImages = const [],
    this.totalPages = 0,
    this.usedFallbackTitle = false,
    this.warning,
  });

  final ImportDocKind kind;
  final String rawText;
  final List<ParsedTaskDraft> drafts;

  /// PDF 本地渲染出的页面图片（用于离线 OCR，首页可在用户确认后交给云端视觉模型）
  final List<String> renderedPageImages;
  final int totalPages;

  /// 未能从正文识别出待办，按文件名兜底建卡
  final bool usedFallbackTitle;
  final String? warning;

  String? get firstPageImage =>
      renderedPageImages.isEmpty ? null : renderedPageImages.first;

  bool get pdfTruncated =>
      kind == ImportDocKind.pdf && totalPages > renderedPageImages.length;
}

typedef OcrPageRecognizer = Future<List<String>> Function(String imagePath);

/// 微信 / QQ 群文件（PDF、Word）本地导入：
/// - .docx：原生读取 word/document.xml，Dart 侧还原段落与表格行；
/// - .pdf：原生 PdfRenderer 渲染前几页，再走本地离线 OCR；
/// - .doc / 加密 PDF：按文件名兜底建卡。
/// 全程本地完成，不联网、不上传；原文件由调用方挂为待办附件。
class DocumentImportService {
  DocumentImportService({
    MethodChannel? channel,
    OcrPageRecognizer? ocrPage,
  })  : _channel = channel ??
            const MethodChannel('io.github.aaxiaoshu.campus_ddl/attachments'),
        _ocrPage = ocrPage;

  final MethodChannel _channel;
  final OcrPageRecognizer? _ocrPage;

  static const int maxParseChars = 4000;
  static const int maxPdfPages = 3;

  static ImportDocKind kindOf(String fileName) {
    final ext = fileName.trim().toLowerCase().split('.').last;
    switch (ext) {
      case 'pdf':
        return ImportDocKind.pdf;
      case 'docx':
        return ImportDocKind.docx;
      case 'doc':
        return ImportDocKind.doc;
      default:
        return ImportDocKind.unsupported;
    }
  }

  static bool isSupportedName(String fileName) =>
      kindOf(fileName) != ImportDocKind.unsupported;

  static final RegExp _docxTokenRe = RegExp(
    r'<(/?)(w:(?:tab|tbl|tc|tr|p|t|br|cr))(?=[\s/>])[^>]*?(/?)>|<[^>]*>|([^<]+)',
  );

  /// 将 word/document.xml 还原为纯文本：段落换行，表格同一行的单元格合并为一行（便于考表逐行解析）
  static String docxXmlToText(String xml) {
    if (xml.trim().isEmpty) return '';
    final sb = StringBuffer();
    var inText = false;
    var cellDepth = 0;

    for (final m in _docxTokenRe.allMatches(xml)) {
      final chunk = m.group(4);
      if (chunk != null) {
        if (inText) sb.write(decodeXmlEntities(chunk));
        continue;
      }
      final tag = m.group(2);
      if (tag == null) continue;
      final closing = m.group(1) == '/';
      final selfClosing = m.group(3) == '/';

      switch (tag) {
        case 'w:t':
          if (closing) {
            inText = false;
          } else if (!selfClosing) {
            inText = true;
          }
          break;
        case 'w:tab':
          sb.write(' ');
          break;
        case 'w:br':
        case 'w:cr':
          sb.write(cellDepth > 0 ? ' ' : '\n');
          break;
        case 'w:p':
          if (closing || selfClosing) {
            sb.write(cellDepth > 0 ? ' ' : '\n');
          }
          break;
        case 'w:tc':
          if (closing) {
            cellDepth = cellDepth > 0 ? cellDepth - 1 : 0;
            sb.write(' ');
          } else if (!selfClosing) {
            cellDepth++;
          }
          break;
        case 'w:tr':
        case 'w:tbl':
          if (closing) sb.write('\n');
          break;
      }
    }

    return sb
        .toString()
        .split('\n')
        .map((l) => l.replaceAll(RegExp(r'[ \t\u00A0\u3000]+'), ' ').trim())
        .where((l) => l.isNotEmpty)
        .join('\n');
  }

  static String decodeXmlEntities(String input) {
    return input.replaceAllMapped(
      RegExp(r'&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|apos);'),
      (m) {
        final body = m.group(1)!;
        switch (body) {
          case 'amp':
            return '&';
          case 'lt':
            return '<';
          case 'gt':
            return '>';
          case 'quot':
            return '"';
          case 'apos':
            return "'";
        }
        final code = body.startsWith('#x')
            ? int.tryParse(body.substring(2), radix: 16)
            : int.tryParse(body.substring(1));
        if (code == null || code <= 0 || code > 0x10FFFF) return m.group(0)!;
        return String.fromCharCode(code);
      },
    );
  }

  /// 文件名 → 兜底标题（去后缀、去时间戳前缀与多余符号）
  static String titleFromFileName(String fileName) {
    var name = fileName.trim();
    final dot = name.lastIndexOf('.');
    if (dot > 0) name = name.substring(0, dot);
    name = name.replaceFirst(RegExp(r'^\d{10,}_'), '');
    name = name.replaceAll(RegExp(r'[_]+'), ' ');
    name = name.replaceAll(RegExp(r'\s*[\(（]\d{1,2}[\)）]$'), '');
    name = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty) return '文档待办';
    return name.length > 30 ? '${name.substring(0, 30)}…' : name;
  }

  static List<ParsedTaskDraft> buildDrafts({
    required String rawText,
    required String fileName,
    TaskKind? defaultKind,
    DateTime? now,
  }) {
    final text = rawText.trim();
    final clipped =
        text.length > maxParseChars ? text.substring(0, maxParseChars) : text;
    final fileTitle = titleFromFileName(fileName);

    var drafts = clipped.isEmpty
        ? <ParsedTaskDraft>[]
        : ChineseNoticeParser.parseMultiLineText(
            clipped,
            now: now,
            defaultKind: defaultKind,
          ).where((d) => d.title.trim().isNotEmpty).toList();

    if (drafts.isEmpty) {
      return [
        ParsedTaskDraft(
          title: fileTitle,
          kind: defaultKind ?? TaskKind.assignment,
          note: '来自文件：$fileName',
        ),
      ];
    }

    // 整篇长文档只合出一条时，正文前 24 字往往不如文件名（如「计网实验三报告要求」）贴切
    if (drafts.length == 1) {
      final d = drafts.first;
      final weakTitle = d.title.endsWith('…') || d.title.trim().length < 2;
      if (weakTitle) {
        drafts = [
          ParsedTaskDraft(
            title: fileTitle,
            kind: d.kind == TaskKind.manual
                ? (defaultKind ?? TaskKind.assignment)
                : d.kind,
            courseName: d.courseName,
            deadline: d.deadline,
            location: d.location,
            seatNumber: d.seatNumber,
            note: d.note,
          ),
        ];
      }
    }
    return drafts;
  }

  Future<List<String>> _recognizePage(String imagePath) async {
    final custom = _ocrPage;
    if (custom != null) return custom(imagePath);
    final res = await OfflineOcrService().recognizeImageFile(imagePath);
    return res.rawRows;
  }

  Future<DocumentExtraction> extract({
    required String path,
    required String name,
    TaskKind? defaultKind,
    DateTime? now,
    void Function(String status)? onProgress,
  }) async {
    final kind = kindOf(name);
    var rawText = '';
    var pages = <String>[];
    var totalPages = 0;
    String? warning;

    switch (kind) {
      case ImportDocKind.unsupported:
        throw const FormatException('仅支持导入 PDF、Word（.docx / .doc）文档');
      case ImportDocKind.doc:
        warning = '旧版 .doc 暂不支持读取正文，已按文件名建卡并挂上原文件；'
            '在 WPS 里另存为 .docx 后重新导入可自动识别时间。';
        break;
      case ImportDocKind.docx:
        onProgress?.call('正在本地读取 Word 正文与表格…');
        try {
          final xml = await _channel
              .invokeMethod<String>('extractDocxXml', {'path': path});
          rawText = docxXmlToText(xml ?? '');
          if (rawText.isEmpty) {
            warning = '这份 Word 里没有可读取的文字（可能全是图片），已按文件名建卡。';
          }
        } on PlatformException catch (e) {
          warning = '${e.message ?? '读取 Word 失败'}，已按文件名建卡并挂上原文件。';
        }
        break;
      case ImportDocKind.pdf:
        onProgress?.call('正在本地渲染 PDF 页面…');
        try {
          final res = await _channel.invokeMapMethod<Object?, Object?>(
            'renderPdfPages',
            {'path': path, 'maxPages': maxPdfPages, 'targetWidth': 1600},
          );
          pages = ((res?['pages'] as List?) ?? const [])
              .map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList();
          totalPages = (res?['pageCount'] as num?)?.toInt() ?? pages.length;
        } on PlatformException catch (e) {
          warning = e.code == 'PDF_ENCRYPTED'
              ? '该 PDF 已加密，无法本地读取内容，已按文件名建卡并挂上原文件。'
              : '${e.message ?? '读取 PDF 失败'}，已按文件名建卡并挂上原文件。';
        }
        final buffer = <String>[];
        for (var i = 0; i < pages.length; i++) {
          onProgress?.call('正在本地离线识别 PDF 第 ${i + 1}/${pages.length} 页…');
          try {
            final rows = await _recognizePage(pages[i]);
            buffer.addAll(rows.where((r) => r.trim().isNotEmpty));
          } catch (_) {
            // 单页失败不影响其它页
          }
        }
        rawText = buffer.join('\n').trim();
        if (pages.isNotEmpty && rawText.isEmpty) {
          warning = 'PDF 页面里没识别到文字，已按文件名建卡；可点「云端识别」再试。';
        }
        break;
    }

    final drafts = buildDrafts(
      rawText: rawText,
      fileName: name,
      defaultKind: defaultKind,
      now: now,
    );
    final usedFallback = rawText.trim().isEmpty ||
        (drafts.length == 1 && drafts.first.note == '来自文件：$name');

    return DocumentExtraction(
      kind: kind,
      rawText: rawText,
      drafts: drafts,
      renderedPageImages: pages,
      totalPages: totalPages,
      usedFallbackTitle: usedFallback,
      warning: warning,
    );
  }
}
