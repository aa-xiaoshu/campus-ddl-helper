import 'package:flutter/services.dart';

enum IncomingShareType { text, image }

class IncomingSharePayload {
  const IncomingSharePayload.text(this.text)
      : type = IncomingShareType.text,
        imagePath = null;

  const IncomingSharePayload.image(this.imagePath)
      : type = IncomingShareType.image,
        text = null;

  final IncomingShareType type;
  final String? text;
  final String? imagePath;

  static IncomingSharePayload? fromMap(Map<Object?, Object?>? raw) {
    if (raw == null) return null;
    final type = raw['type']?.toString();
    if (type == 'text') {
      final text = raw['text']?.toString().trim() ?? '';
      return text.isEmpty ? null : IncomingSharePayload.text(text);
    }
    if (type == 'image') {
      final path = raw['path']?.toString().trim() ?? '';
      return path.isEmpty ? null : IncomingSharePayload.image(path);
    }
    return null;
  }
}

/// 接收从微信 / QQ / 钉钉 / 相册通过系统分享直达的文字与图片。
/// - 严格保持本地优先：分享进来的图片先在手机本地离线 OCR 解析，绝不自动上传云端。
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
