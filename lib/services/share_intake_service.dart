import 'package:flutter/services.dart';

enum IncomingShareType { text, image, document }

class IncomingSharePayload {
  const IncomingSharePayload.text(this.text, {this.source})
      : type = IncomingShareType.text,
        _singleImagePath = null,
        _imagePaths = const [],
        documentPath = null,
        documentName = null;

  const IncomingSharePayload.image(String? imagePath, {this.source})
      : type = IncomingShareType.image,
        text = null,
        _singleImagePath = imagePath,
        _imagePaths = const [],
        documentPath = null,
        documentName = null;

  const IncomingSharePayload.images(List<String> imagePaths, {this.source})
      : type = IncomingShareType.image,
        text = null,
        _singleImagePath = null,
        _imagePaths = imagePaths,
        documentPath = null,
        documentName = null;

  const IncomingSharePayload.document(
    this.documentPath,
    this.documentName, {
    this.source,
  })  : type = IncomingShareType.document,
        text = null,
        _singleImagePath = null,
        _imagePaths = const [];

  final IncomingShareType type;
  final String? text;
  final String? _singleImagePath;
  final List<String> _imagePaths;

  /// 已复制到应用私有 attachments/ 的 PDF / Word 文件路径与原始文件名
  final String? documentPath;
  final String? documentName;

  /// 来源动作标识（如 send / send_multiple / view / process_text）。
  final String? source;

  /// 分享进来的全部图片本地路径（单图分享也会以单元素列表返回）。
  List<String> get imagePaths {
    if (_imagePaths.isNotEmpty) return _imagePaths;
    final single = _singleImagePath;
    if (single != null && single.isNotEmpty) return <String>[single];
    return const [];
  }

  /// 首张图片路径（保留给单图调用方 100% 向后兼容）。
  String? get imagePath => imagePaths.isEmpty ? null : imagePaths.first;

  static IncomingSharePayload? fromMap(Map<Object?, Object?>? raw) {
    if (raw == null) return null;
    final type = raw['type']?.toString();
    final rawSource = raw['source']?.toString().trim();
    final source = (rawSource != null && rawSource.isNotEmpty) ? rawSource : null;
    if (type == 'text') {
      final text = raw['text']?.toString().trim() ?? '';
      return text.isEmpty ? null : IncomingSharePayload.text(text, source: source);
    }
    if (type == 'image') {
      final path = raw['path']?.toString().trim() ?? '';
      return path.isEmpty ? null : IncomingSharePayload.image(path, source: source);
    }
    if (type == 'images') {
      final rawPaths = raw['paths'];
      if (rawPaths is! List) return null;
      final paths = rawPaths
          .map((e) => e?.toString().trim() ?? '')
          .where((p) => p.isNotEmpty)
          .toList(growable: false);
      return paths.isEmpty
          ? null
          : IncomingSharePayload.images(paths, source: source);
    }
    if (type == 'document') {
      final path = raw['path']?.toString().trim() ?? '';
      if (path.isEmpty) return null;
      var name = raw['name']?.toString().trim() ?? '';
      if (name.isEmpty) {
        name = path.split(RegExp(r'[\\/]')).last;
      }
      return IncomingSharePayload.document(path, name, source: source);
    }
    return null;
  }
}

/// 接收从微信 / QQ / 钉钉 / 相册通过系统分享、其他应用打开或划词菜单直达的文字、图片与 PDF / Word 文档。
/// - 严格保持本地优先：分享进来的图片与文档先在手机本地解析，绝不自动上传云端。
class ShareIntakeService {
  ShareIntakeService._();

  static const MethodChannel _channel =
      MethodChannel('io.github.aaxiaoshu.campus_ddl/share_intake');

  static void listen(void Function(IncomingSharePayload payload) onShare) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onShareReceived' && call.arguments is Map) {
        final payload =
            IncomingSharePayload.fromMap(call.arguments as Map<Object?, Object?>);
        if (payload != null) {
          onShare(payload);
        }
      }
    });
  }

  static void clearListener() {
    _channel.setMethodCallHandler(null);
  }

  static Future<IncomingSharePayload?> consumeInitialShare() async {
    try {
      final raw = await _channel
          .invokeMapMethod<Object?, Object?>('getInitialShare');
      return IncomingSharePayload.fromMap(raw);
    } catch (_) {
      return null;
    }
  }
}
