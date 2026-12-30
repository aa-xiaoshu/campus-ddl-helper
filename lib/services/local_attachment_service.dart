import 'dart:io';

import 'package:flutter/services.dart';

class PickedAttachment {
  const PickedAttachment({
    required this.path,
    required this.name,
  });

  final String path;
  final String name;
}

/// 本地待办附件导入与打开桥接服务（基于 Android 系统 SAF + FileProvider，无需存储权限）。
/// 所选文件会复制到应用私有目录 `attachments/` 下，不担心微信/QQ 清理缓存导致打不开。
class LocalAttachmentService {
  static const MethodChannel _channel =
      MethodChannel('io.github.aaxiaoshu.campus_ddl/attachments');

  /// 打开系统文件选择器并导入一份附件到本机私有目录；用户取消时返回 null
  static Future<PickedAttachment?> pickAttachment() => _pickFile();

  /// 打开仅筛选 PDF / Word 文档的系统文件选择器，便于在「最近」中快速选中微信 / QQ 群文件
  static Future<PickedAttachment?> pickDocument() =>
      _pickFile(documentsOnly: true);

  static Future<PickedAttachment?> _pickFile({bool documentsOnly = false}) async {
    final res = await _channel.invokeMapMethod<Object?, Object?>(
      'pickFile',
      documentsOnly ? const {'documentsOnly': true} : null,
    );
    if (res == null) return null;
    final path = res['path']?.toString().trim() ?? '';
    final name = res['name']?.toString().trim() ?? '';
    if (path.isEmpty || name.isEmpty) return null;
    return PickedAttachment(path: path, name: name);
  }

  /// 调用系统已安装应用（WPS / PDF 阅读器 / 相册等）直接打开本地附件
  static Future<void> openAttachment(String path) async {
    await _channel.invokeMethod<bool>('openFile', {'path': path});
  }

  /// 删除本地任务时顺带清理应用私有目录下的附件副本
  static Future<void> deleteAttachmentFileIfPrivate(String? path) async {
    if (path == null || path.isEmpty) return;
    if (!path.contains('attachments')) return;
    try {
      final f = File(path);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }
}
