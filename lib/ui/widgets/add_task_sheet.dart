import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/models/task_item.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../../services/chinese_notice_parser.dart';
import '../../services/cloud_ai_service.dart';
import '../../services/document_import_service.dart';
import '../../services/local_attachment_service.dart';
import '../../services/offline_ocr_service.dart';
import '../pages/ai_settings_page.dart';
import 'app_toast.dart';

class AddTaskSheet extends StatefulWidget {
  const AddTaskSheet({
    super.key,
    required this.controller,
    this.initialTabIndex = 0,
    this.initialKind = TaskKind.assignment,
    this.initialSharedText,
    this.initialSharedImagePath,
    this.initialSharedImagePaths,
    this.initialSharedDocumentPath,
    this.initialSharedDocumentName,
    this.ocrService,
    this.imagePicker,
    this.imagePickerOverride,
    this.multiImagePickerOverride,
  });

  final AppController controller;
  final int initialTabIndex;
  final TaskKind initialKind;
  final String? initialSharedText;
  final String? initialSharedImagePath;
  final List<String>? initialSharedImagePaths;
  final String? initialSharedDocumentPath;
  final String? initialSharedDocumentName;
  final OfflineOcrService? ocrService;
  final ImagePicker? imagePicker;
  final Future<String?> Function(ImageSource source)? imagePickerOverride;
  final Future<List<String>> Function()? multiImagePickerOverride;

  @override
  State<AddTaskSheet> createState() => _AddTaskSheetState();
}

class _AddTaskSheetState extends State<AddTaskSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  // Tab 1: 手动新建
  TaskKind _kind = TaskKind.assignment;
  final _titleCtrl = TextEditingController();
  final _courseCtrl = TextEditingController();
  final _locationCtrl = TextEditingController();
  final _seatCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  DateTime? _deadline;
  PickedAttachment? _manualAttachment;

  // Tab 2: 粘贴文字解析（不自动读取剪贴板）
  final _pasteCtrl = TextEditingController();
  bool _isRunningTextAi = false;
  String? _textStatus;
  String? _textError;
  List<_EditableDraft> _textDrafts = [];

  // 全弹窗共享的带入文档（微信/QQ 打开或文档导入后，在「手动新建」「粘贴文字」「识图建卡」三页签均可见且可附带）
  PickedAttachment? _pickedDocument;
  bool _attachDocumentOnImport = true;
  bool _documentSavedToTask = false;

  // Tab 3: 识图 / 文档建卡（离线 OCR + 本地 PDF/Word 解析 + 可选免费视觉 API）
  static const int _maxPickedImages = 9;
  late final OfflineOcrService _ocrService =
      widget.ocrService ?? OfflineOcrService();
  final _documentService = DocumentImportService();
  late final ImagePicker _imagePicker = widget.imagePicker ?? ImagePicker();
  final _ocrRawTextCtrl = TextEditingController();
  List<String> _pickedImagePaths = [];
  final Map<String, List<String>> _ocrRowsByImagePath = {};
  String? _documentFallbackImagePath;
  int _ocrJobSeq = 0;
  bool _isRunningOcr = false;
  String _ocrBusyLabel = '正在本地离线识图并还原表格行…';
  String? _ocrStatus;
  String? _ocrError;
  List<_EditableDraft> _ocrDrafts = [];

  PickedAttachment? get _effectiveSharedDocument =>
      _attachDocumentOnImport ? _pickedDocument : null;

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind;
    final safeIdx = widget.initialTabIndex.clamp(0, 2);
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: safeIdx,
    );
    final sharedText = widget.initialSharedText?.trim();
    if (sharedText != null && sharedText.isNotEmpty) {
      _pasteCtrl.text = sharedText;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _runLocalTextParse();
      });
    }
    final initialImages = <String>[
      if (widget.initialSharedImagePaths != null)
        ...widget.initialSharedImagePaths!
            .map((p) => p.trim())
            .where((p) => p.isNotEmpty),
      if (widget.initialSharedImagePath != null &&
          widget.initialSharedImagePath!.trim().isNotEmpty)
        widget.initialSharedImagePath!.trim(),
    ];
    final uniqueInitialImages = <String>[];
    for (final p in initialImages) {
      if (!uniqueInitialImages.contains(p)) {
        uniqueInitialImages.add(p);
      }
    }
    if (uniqueInitialImages.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _runLocalOcrOnPaths(uniqueInitialImages, append: false);
      });
    }
    final sharedDocPath = widget.initialSharedDocumentPath?.trim();
    if (sharedDocPath != null && sharedDocPath.isNotEmpty) {
      final sharedDocName =
          (widget.initialSharedDocumentName?.trim().isNotEmpty == true)
              ? widget.initialSharedDocumentName!.trim()
              : sharedDocPath.split(RegExp(r'[\\/]')).last;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _runLocalDocumentImport(sharedDocPath, sharedDocName);
      });
    }
  }

  @override
  void dispose() {
    if (_pickedDocument != null && !_documentSavedToTask) {
      LocalAttachmentService.deleteAttachmentFileIfPrivate(
        _pickedDocument!.path,
      );
    }
    _tabController.dispose();
    _titleCtrl.dispose();
    _courseCtrl.dispose();
    _locationCtrl.dispose();
    _seatCtrl.dispose();
    _noteCtrl.dispose();
    _pasteCtrl.dispose();
    _ocrRawTextCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime() async {
    final now = DateTime.now();
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _deadline ?? now,
      firstDate: now.subtract(const Duration(days: 30)),
      lastDate: now.add(const Duration(days: 365 * 2)),
    );
    if (pickedDate == null || !mounted) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: _deadline != null
          ? TimeOfDay.fromDateTime(_deadline!)
          : const TimeOfDay(hour: 23, minute: 59),
    );
    if (pickedTime == null || !mounted) return;
    setState(() {
      _deadline = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime.hour,
        pickedTime.minute,
      );
    });
  }

  Future<void> _pickManualAttachment() async {
    try {
      final picked = await LocalAttachmentService.pickAttachment();
      if (picked == null || !mounted) return;
      setState(() => _manualAttachment = picked);
    } catch (e) {
      if (!mounted) return;
      showAppToast(context, '导入文件失败：$e');
    }
  }

  Future<void> _discardPickedDocument() async {
    final doc = _pickedDocument;
    if (doc == null) return;
    setState(() {
      _pickedDocument = null;
      _attachDocumentOnImport = true;
    });
    if (!_documentSavedToTask) {
      await LocalAttachmentService.deleteAttachmentFileIfPrivate(doc.path);
    }
  }

  List<TaskItem> _collectAttachableExistingTasks() {
    final byId = <String, TaskItem>{};
    for (final t in widget.controller.visibleAgendaTasks) {
      byId[t.id] = t;
    }
    for (final t in widget.controller.visibleExamTasks) {
      byId.putIfAbsent(t.id, () => t);
    }
    final list = byId.values.toList()
      ..sort((a, b) {
        if (a.status.isDone != b.status.isDone) {
          return a.status.isDone ? 1 : -1;
        }
        if (a.deadline != null && b.deadline != null) {
          return a.deadline!.compareTo(b.deadline!);
        }
        if (a.deadline != null) return -1;
        if (b.deadline != null) return 1;
        return b.updatedAt.compareTo(a.updatedAt);
      });
    return list;
  }

  Future<void> _pickExistingTaskForDocument() async {
    final doc = _pickedDocument;
    if (doc == null) return;
    final candidates = _collectAttachableExistingTasks();
    if (candidates.isEmpty) {
      showAppToast(context, '当前还没有可挂载的已有待办，可直接新建一条');
      return;
    }

    final chosen = await showModalBottomSheet<TaskItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _ExistingTaskPickerSheet(
        documentName: doc.name,
        tasks: candidates,
      ),
    );
    if (chosen == null || !mounted) return;

    await widget.controller.setTaskAttachment(
      chosen,
      attachmentPath: doc.path,
      attachmentName: doc.name,
    );
    _documentSavedToTask = true;
    if (!mounted) return;
    if (Navigator.of(context).canPop()) {
      Navigator.pop(context);
    }
    showAppToast(context, '已将「${doc.name}」挂到「${chosen.title}」');
  }

  Future<void> _saveManual() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      showAppToast(context, '请先填写标题');
      return;
    }
    final effectiveAttachment = _manualAttachment ?? _effectiveSharedDocument;
    await widget.controller.addManualTask(
      title: title,
      kind: _kind,
      source: TaskSource.manual,
      courseName: _courseCtrl.text,
      deadline: _deadline,
      location: _locationCtrl.text,
      seatNumber: _seatCtrl.text,
      note: _noteCtrl.text,
      attachmentPath: effectiveAttachment?.path,
      attachmentName: effectiveAttachment?.name,
    );
    if (effectiveAttachment != null &&
        _pickedDocument != null &&
        effectiveAttachment.path == _pickedDocument!.path) {
      _documentSavedToTask = true;
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _openAiSettings() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AiSettingsPage(controller: widget.controller),
      ),
    );
    if (mounted) setState(() {});
  }

  TaskKind? get _preferredDefaultKind =>
      widget.initialKind == TaskKind.exam ? TaskKind.exam : null;

  void _runLocalTextParse() {
    final raw = _pasteCtrl.text.trim();
    if (raw.isEmpty) return;
    final drafts = CloudAiService.deduplicateDrafts(
      ChineseNoticeParser.parseMultiLineText(
        raw,
        defaultKind: _preferredDefaultKind,
      ),
    );
    setState(() {
      _textError = null;
      _textStatus = '本地规则解析完成，共 ${drafts.length} 条';
      _textDrafts = drafts.map((d) => _EditableDraft(draft: d)).toList();
    });
  }

  /// 仅在用户主动点击按钮时读取剪贴板，绝不在打开页面时自动读取
  Future<void> _pasteAndParseClipboard({required bool append}) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final clip = data?.text?.trim() ?? '';
    if (clip.isEmpty) {
      showAppToast(context, '剪贴板里还没有文字，请先复制群通知');
      return;
    }
    final existing = _pasteCtrl.text.trim();
    final nextText = (append && existing.isNotEmpty)
        ? '$existing\n$clip'
        : clip;
    _pasteCtrl.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
    _runLocalTextParse();
  }

  Future<void> _runCloudTextParse() async {
    final raw = _pasteCtrl.text.trim();
    if (raw.isEmpty) {
      showAppToast(context, '请先在上方粘贴通知文字');
      return;
    }
    if (!widget.controller.hasCloudAiKey) {
      showAppToast(context, '尚未配置官方 API Key，先带你去免费领取');
      await _openAiSettings();
      return;
    }
    final sw = Stopwatch()..start();
    setState(() {
      _isRunningTextAi = true;
      _textError = null;
      _textStatus = '正在调用云端 AI 提炼重点…';
    });
    try {
      final drafts = await widget.controller.extractWithCloudAiText(raw);
      if (!mounted) return;
      final sec = (sw.elapsedMilliseconds / 1000).toStringAsFixed(1);
      setState(() {
        _textDrafts = drafts.map((d) => _EditableDraft(draft: d)).toList();
        _textStatus = '云端 AI 提取完成（${sec}s），共 ${drafts.length} 条';
        if (drafts.isEmpty) {
          _textError = 'AI 未从文本中识别出明确的作业或考试，可补充时间后再试。';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _textStatus = null;
        _textError = e.toString();
      });
    } finally {
      if (mounted) setState(() => _isRunningTextAi = false);
    }
  }

  Future<List<String>> _pickGalleryImagePaths() async {
    if (widget.multiImagePickerOverride != null) {
      final list = await widget.multiImagePickerOverride!();
      return list.map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
    }
    if (widget.imagePickerOverride != null) {
      final single = await widget.imagePickerOverride!(ImageSource.gallery);
      final trimmed = single?.trim() ?? '';
      return trimmed.isEmpty ? const <String>[] : <String>[trimmed];
    }
    try {
      final picked = await _imagePicker.pickMultiImage(
        maxWidth: 1600,
        imageQuality: 85,
      );
      return picked
          .map((x) => x.path.trim())
          .where((p) => p.isNotEmpty)
          .toList();
    } on UnimplementedError {
      final single = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 85,
      );
      final trimmed = single?.path.trim() ?? '';
      return trimmed.isEmpty ? const <String>[] : <String>[trimmed];
    }
  }

  Future<void> _runOfflineOcrGallery({required bool append}) async {
    if (append && _pickedImagePaths.length >= _maxPickedImages) {
      showAppToast(context, '单次最多同时识别 $_maxPickedImages 张图片，可先移除部分图片');
      return;
    }
    try {
      final pickedPaths = await _pickGalleryImagePaths();
      if (pickedPaths.isEmpty || !mounted) return;
      await _runLocalOcrOnPaths(pickedPaths, append: append);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ocrError = '选图失败：$e';
      });
    }
  }

  Future<void> _runOfflineOcrCamera() async {
    try {
      final pickedPath = widget.imagePickerOverride != null
          ? await widget.imagePickerOverride!(ImageSource.camera)
          : (await _imagePicker.pickImage(
              source: ImageSource.camera,
              maxWidth: 1600,
              imageQuality: 85,
            ))
              ?.path;
      final trimmed = pickedPath?.trim() ?? '';
      if (trimmed.isEmpty || !mounted) return;
      await _runLocalOcrOnPaths([trimmed], append: false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ocrError = '选图失败：$e';
      });
    }
  }

  /// 对指定的一张或多张本地图片执行 100% 本地离线 OCR（供相册多选、拍照与微信/QQ/相册多图分享共用，绝不自动上传云端）。
  /// 保留已带入的 PDF/Word 文档（_pickedDocument），方便打开文档后继续选截图识图并一并附带原文件。
  Future<void> _runLocalOcrOnPaths(
    List<String> incomingPaths, {
    required bool append,
  }) async {
    final cleanedIncoming = incomingPaths
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (cleanedIncoming.isEmpty) return;

    final nextPaths = append
        ? List<String>.from(_pickedImagePaths)
        : <String>[];
    if (!append) {
      _ocrRowsByImagePath.clear();
    }

    var truncated = false;
    var newlyAdded = 0;
    for (final p in cleanedIncoming) {
      if (nextPaths.contains(p)) continue;
      if (nextPaths.length >= _maxPickedImages) {
        truncated = true;
        break;
      }
      nextPaths.add(p);
      newlyAdded++;
    }

    if (truncated && mounted) {
      showAppToast(
        context,
        '单次最多同时识别 $_maxPickedImages 张图片，已保留前 $_maxPickedImages 张',
      );
    }
    if (append && newlyAdded == 0) {
      if (mounted && !truncated) {
        showAppToast(context, '所选图片已在列表中');
      }
      return;
    }

    final jobId = ++_ocrJobSeq;
    _pickedImagePaths = nextPaths;
    final total = nextPaths.length;
    // 保存 Key 不表示授权上传新选中的图片。
    setState(() {
      _isRunningOcr = true;
      _ocrBusyLabel = total > 1
          ? '正在本地离线识别第 1/$total 张…'
          : '正在本地离线识图并还原表格行…';
      if (!append) {
        _ocrRawTextCtrl.clear();
        _ocrDrafts = [];
      }
      _ocrStatus = null;
      _ocrError = null;
    });

    Object? lastError;
    var failedCount = 0;
    try {
      for (var i = 0; i < nextPaths.length; i++) {
        final path = nextPaths[i];
        if (_ocrRowsByImagePath.containsKey(path)) continue;
        if (total > 1 && mounted && jobId == _ocrJobSeq) {
          setState(() {
            _ocrBusyLabel = '正在本地离线识别第 ${i + 1}/$total 张…';
          });
        }
        try {
          final res = await _ocrService.recognizeImageFile(
            path,
            defaultKind: _preferredDefaultKind,
          );
          if (!mounted || jobId != _ocrJobSeq) return;
          _ocrRowsByImagePath[path] = res.rawRows;
        } catch (e) {
          if (!mounted || jobId != _ocrJobSeq) return;
          lastError = e;
          failedCount++;
          _ocrRowsByImagePath[path] = const <String>[];
        }
      }

      if (!mounted || jobId != _ocrJobSeq) return;

      final mergedRows = <String>[];
      for (final p in _pickedImagePaths) {
        final rows = _ocrRowsByImagePath[p];
        if (rows != null && rows.isNotEmpty) {
          mergedRows.addAll(rows);
        }
      }
      final joinedRaw = mergedRows.join('\n').trim();
      _ocrRawTextCtrl.text = joinedRaw;

      if (failedCount == total && lastError != null) {
        setState(() {
          _ocrDrafts = [];
          _ocrStatus = null;
          _ocrError = '识图失败：$lastError';
        });
        return;
      }

      final drafts = joinedRaw.isEmpty
          ? const <ParsedTaskDraft>[]
          : CloudAiService.deduplicateDrafts(
              ChineseNoticeParser.parseMultiLineText(
                joinedRaw,
                defaultKind: _preferredDefaultKind,
              ),
            );

      setState(() {
        _ocrDrafts = drafts.map((d) => _EditableDraft(draft: d)).toList();
        _ocrStatus = total > 1
            ? '已本地离线识别 $total 张图片，共 ${drafts.length} 条（复杂图片可点下方「云端识别」）'
            : '离线识图完成，共 ${drafts.length} 条（复杂图片可点下方「云端识别」）';
        if (failedCount > 0 && joinedRaw.isNotEmpty) {
          _ocrError = '有 $failedCount 张图片离线识别异常，已保留其余图片结果。';
        } else if (joinedRaw.isEmpty) {
          _ocrError = '离线 OCR 未识别到文字，建议点下方「云端识别」直接解析原图。';
        } else if (_ocrDrafts.isEmpty) {
          _ocrError = '已识别出原文，可点下方「云端识别」或微调原文后重解析。';
        }
      });
    } catch (e) {
      if (!mounted || jobId != _ocrJobSeq) return;
      setState(() {
        _ocrError = '识图失败：$e';
      });
    } finally {
      if (mounted && jobId == _ocrJobSeq) {
        setState(() => _isRunningOcr = false);
      }
    }
  }

  void _removePickedImageAt(int index) {
    if (index < 0 || index >= _pickedImagePaths.length) return;
    final removed = _pickedImagePaths.removeAt(index);
    _ocrRowsByImagePath.remove(removed);
    if (_pickedImagePaths.isEmpty) {
      setState(() {
        _ocrRawTextCtrl.clear();
        _ocrDrafts = [];
        _ocrStatus = null;
        _ocrError = null;
      });
      return;
    }
    final mergedRows = <String>[];
    for (final p in _pickedImagePaths) {
      final rows = _ocrRowsByImagePath[p];
      if (rows != null && rows.isNotEmpty) {
        mergedRows.addAll(rows);
      }
    }
    final joinedRaw = mergedRows.join('\n').trim();
    _ocrRawTextCtrl.text = joinedRaw;
    final drafts = joinedRaw.isEmpty
        ? const <ParsedTaskDraft>[]
        : CloudAiService.deduplicateDrafts(
            ChineseNoticeParser.parseMultiLineText(
              joinedRaw,
              defaultKind: _preferredDefaultKind,
            ),
          );
    setState(() {
      _ocrDrafts = drafts.map((d) => _EditableDraft(draft: d)).toList();
      _ocrStatus = _pickedImagePaths.length > 1
          ? '已保留 ${_pickedImagePaths.length} 张图片，共 ${drafts.length} 条'
          : '离线识图完成，共 ${drafts.length} 条（复杂图片可点下方「云端识别」）';
      _ocrError = joinedRaw.isEmpty
          ? '剩余图片未识别到文字，可继续追加图片或点下方「云端识别」。'
          : null;
    });
  }

  void _clearPickedImages() {
    setState(() {
      _pickedImagePaths = [];
      _ocrRowsByImagePath.clear();
      _ocrRawTextCtrl.clear();
      _ocrDrafts = [];
      _ocrStatus = null;
      _ocrError = null;
    });
  }

  Future<void> _pickDocumentForImport() async {
    try {
      final picked = await LocalAttachmentService.pickDocument();
      if (picked == null || !mounted) return;
      if (!DocumentImportService.isSupportedName(picked.name)) {
        await LocalAttachmentService.deleteAttachmentFileIfPrivate(picked.path);
        if (!mounted) return;
        showAppToast(
          context,
          '仅支持导入 PDF、Word（.docx / .doc）文档；其它文件可在「手动新建」中作为附件添加',
        );
        return;
      }
      await _runLocalDocumentImport(picked.path, picked.name);
    } catch (e) {
      if (!mounted) return;
      setState(() => _ocrError = '选择文档失败：$e');
    }
  }

  /// 对本地 PDF / Word 文件执行 100% 本机离线提取（绝不自动上传云端），并默认作为全弹窗共享附件
  Future<void> _runLocalDocumentImport(String path, String name) async {
    final jobId = ++_ocrJobSeq;
    if (_pickedDocument != null &&
        _pickedDocument!.path != path &&
        !_documentSavedToTask) {
      await LocalAttachmentService.deleteAttachmentFileIfPrivate(
        _pickedDocument!.path,
      );
    }
    _pickedDocument = PickedAttachment(path: path, name: name);
    _attachDocumentOnImport = true;
    _documentSavedToTask = false;
    _pickedImagePaths = [];
    _ocrRowsByImagePath.clear();
    _documentFallbackImagePath = null;
    if (_titleCtrl.text.trim().isEmpty) {
      _titleCtrl.text = DocumentImportService.titleFromFileName(name);
    }

    setState(() {
      _isRunningOcr = true;
      _ocrBusyLabel = '正在本地读取文档内容…';
      _ocrRawTextCtrl.clear();
      _ocrDrafts = [];
      _ocrStatus = null;
      _ocrError = null;
    });

    try {
      final extraction = await _documentService.extract(
        path: path,
        name: name,
        defaultKind: _preferredDefaultKind,
        onProgress: (msg) {
          if (mounted && jobId == _ocrJobSeq) {
            setState(() => _ocrBusyLabel = msg);
          }
        },
      );
      if (!mounted || jobId != _ocrJobSeq) return;
      if (_pickedDocument?.path != path) return;
      _documentFallbackImagePath = extraction.firstPageImage;
      _ocrRawTextCtrl.text = extraction.rawText;

      final kindLabel = extraction.kind == ImportDocKind.pdf
          ? 'PDF'
          : (extraction.kind == ImportDocKind.docx ? 'Word(.docx)' : 'Word(.doc)');
      final truncateNote = extraction.pdfTruncated
          ? '（已识别前 ${extraction.renderedPageImages.length}/${extraction.totalPages} 页，完整文件将自动挂为附件）'
          : '（导入时将自动附带原文件）';

      setState(() {
        _ocrDrafts =
            extraction.drafts.map((d) => _EditableDraft(draft: d)).toList();
        _ocrStatus =
            '$kindLabel 本地解析完成，共 ${extraction.drafts.length} 条$truncateNote';
        _ocrError = extraction.warning;
      });
    } catch (e) {
      if (!mounted || jobId != _ocrJobSeq) return;
      setState(() {
        _ocrError = '文档解析失败：$e';
      });
    } finally {
      if (mounted && jobId == _ocrJobSeq) {
        setState(() => _isRunningOcr = false);
      }
    }
  }

  Future<void> _runCloudVisionParse() async {
    if (!widget.controller.hasCloudAiKey) {
      showAppToast(context, '尚未配置官方 API Key，先带你去免费领取');
      await _openAiSettings();
      return;
    }
    final targetImages = _pickedImagePaths.isNotEmpty
        ? List<String>.from(_pickedImagePaths)
        : (_documentFallbackImagePath != null &&
                _documentFallbackImagePath!.trim().isNotEmpty
            ? <String>[_documentFallbackImagePath!.trim()]
            : const <String>[]);
    if (targetImages.isEmpty && _ocrRawTextCtrl.text.trim().isEmpty) {
      showAppToast(context, '请先从相册选截图或拍照');
      return;
    }
    final config = widget.controller.cloudAiConfig;
    final supportsVision =
        targetImages.isNotEmpty && config.supportsDirectImage;
    final host = Uri.tryParse(config.effectiveBaseUrl)?.host ?? '';
    final payload = supportsVision
        ? (targetImages.length > 1
            ? ' ${targetImages.length} 张图片及识别文字'
            : '所选图片及识别文字')
        : '当前识别文字';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('将内容发给云端模型？'),
        content: Text('本次将把$payload发送至 ${host.isEmpty ? config.preset.name : host}。'
            '请先检查姓名、学号和聊天内容。取消后仍可使用本地结果。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('仅发送本次'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    final sw = Stopwatch()..start();
    setState(() {
      _isRunningOcr = true;
      _ocrBusyLabel = supportsVision
          ? (targetImages.length > 1
              ? '正在云端识别第 1/${targetImages.length} 张…'
              : '正在将截图直传官方视觉模型精准解析…')
          : '正在调用云端模型整理识图原文…';
      _ocrStatus = null;
      _ocrError = null;
    });
    try {
      String? fallbackNote;
      final perImageFallbacks = targetImages
          .map((p) => (_ocrRowsByImagePath[p] ?? const <String>[]).join('\n'))
          .toList();
      final rawDrafts = targetImages.length > 1
          ? await widget.controller.extractWithCloudAiImages(
              imagePaths: targetImages,
              fallbackOcrTexts: perImageFallbacks,
              fallbackOcrText: _ocrRawTextCtrl.text,
              onProgress: (msg) {
                if (msg.contains('备用') || msg.contains('改用')) {
                  fallbackNote = msg;
                }
                if (mounted) setState(() => _ocrBusyLabel = msg);
              },
            )
          : targetImages.length == 1
              ? await widget.controller.extractWithCloudAiImage(
                  imagePath: targetImages.first,
                  fallbackOcrText: _ocrRawTextCtrl.text,
                  onProgress: (msg) {
                    fallbackNote = msg;
                    if (mounted) setState(() => _ocrBusyLabel = msg);
                  },
                )
              : await widget.controller
                  .extractWithCloudAiText(_ocrRawTextCtrl.text);
      if (!mounted) return;
      final drafts = CloudAiService.deduplicateDrafts(
        rawDrafts.map((d) {
          if (widget.initialKind == TaskKind.exam &&
              d.kind == TaskKind.manual) {
            return ParsedTaskDraft(
              title: d.title,
              kind: TaskKind.exam,
              courseName: d.courseName,
              deadline: d.deadline,
              location: d.location,
              seatNumber: d.seatNumber,
              note: d.note,
            );
          }
          return d;
        }).toList(),
      );
      final sec = (sw.elapsedMilliseconds / 1000).toStringAsFixed(1);
      setState(() {
        _ocrDrafts = drafts.map((d) => _EditableDraft(draft: d)).toList();
        _ocrStatus = fallbackNote != null
            ? '已自动切换备用模型完成整理（${sec}s），共 ${drafts.length} 条'
            : (targetImages.length > 1
                ? 'AI 批量视觉整理完成（${targetImages.length} 张，${sec}s），共 ${drafts.length} 条'
                : 'AI 视觉整理完成（${sec}s），共 ${drafts.length} 条');
        if (drafts.isEmpty) {
          _ocrError = 'AI 未从图片中识别到有效作业或考试条目。';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ocrError = e.toString();
      });
    } finally {
      if (mounted) setState(() => _isRunningOcr = false);
    }
  }

  void _reparseOcrRawText() {
    final raw = _ocrRawTextCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _ocrDrafts = [];
        _ocrStatus = null;
        _ocrError = '识别原文为空，请先选图或在输入框内补充文字。';
      });
      return;
    }
    final drafts = CloudAiService.deduplicateDrafts(
      ChineseNoticeParser.parseMultiLineText(
        raw,
        defaultKind: _preferredDefaultKind,
      ),
    );
    setState(() {
      _ocrDrafts = drafts.map((d) => _EditableDraft(draft: d)).toList();
      _ocrStatus = drafts.isEmpty ? null : '本地规则重解析完成，共 ${drafts.length} 条';
      _ocrError = drafts.isEmpty
          ? '未能从当前文本解析出待办，可尝试点击上方 AI 整理或调整换行格式。'
          : null;
    });
  }

  Future<void> _importSelectedDrafts(
    List<_EditableDraft> list,
    TaskSource source, {
    PickedAttachment? attachment,
  }) async {
    final selected =
        list.where((e) => e.selected).map((e) => e.toDraft()).toList();
    if (selected.isEmpty) return;
    final res = await widget.controller.importDrafts(
      selected,
      source: source,
      attachmentPath: attachment?.path,
      attachmentName: attachment?.name,
    );
    if (attachment != null &&
        _pickedDocument != null &&
        attachment.path == _pickedDocument!.path &&
        (res.added > 0 || res.updated > 0)) {
      _documentSavedToTask = true;
    }
    if (!mounted) return;
    Navigator.pop(context);
    showAppToast(context, res.toToastMessage());
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.85,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppPalette.hairline,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 8),
            TabBar(
              controller: _tabController,
              labelColor: AppPalette.cobaltBrand,
              unselectedLabelColor: AppPalette.inkSecondary,
              indicatorColor: AppPalette.cobaltBrand,
              tabs: const [
                Tab(text: '手动新建'),
                Tab(text: '粘贴文字'),
                Tab(text: '识图建卡'),
              ],
            ),
            if (_pickedDocument != null) _buildSharedDocumentBar(),
            Expanded(
              child: ClipRect(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildManualTab(),
                    _buildPasteTab(),
                    _buildOcrTab(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSharedDocumentBar() {
    final doc = _pickedDocument!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
        decoration: BoxDecoration(
          color: AppPalette.cobaltSoft,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.attach_file_rounded,
                  size: 16,
                  color: AppPalette.cobaltBrand,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _attachDocumentOnImport
                        ? '已带入文件：${doc.name}（任意页签保存均附带）'
                        : '已暂停附带：${doc.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppPalette.cobaltBrand,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '移除带入文件',
                  onPressed: _discardPickedDocument,
                  icon: const Icon(
                    Icons.close,
                    size: 17,
                    color: AppPalette.inkSecondary,
                  ),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 2,
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: _pickExistingTaskForDocument,
                  icon: const Icon(Icons.link_rounded, size: 15),
                  label: const Text('挂到已有'),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: () => setState(
                    () => _attachDocumentOnImport = !_attachDocumentOnImport,
                  ),
                  child: Text(_attachDocumentOnImport ? '不附带' : '附带'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildManualTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<TaskKind>(
          segments: const [
            ButtonSegment(value: TaskKind.assignment, label: Text('作业')),
            ButtonSegment(value: TaskKind.exam, label: Text('考试')),
            ButtonSegment(value: TaskKind.manual, label: Text('一般待办')),
          ],
          selected: {_kind},
          onSelectionChanged: (v) => setState(() => _kind = v.first),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _titleCtrl,
          decoration: InputDecoration(
            labelText: _kind == TaskKind.exam ? '考试科目/名称 *' : '标题 *',
            hintText: _kind == TaskKind.exam
                ? '如：数学分析-1 期末考试'
                : '如：微信群布置的实验报告',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _courseCtrl,
          decoration: const InputDecoration(
            labelText: '所属课程 / 标签（可选）',
            hintText: '如：计算机系统导论 / 社团 / 竞赛',
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickDateTime,
                icon: const Icon(Icons.schedule, size: 18),
                label: Text(
                  _deadline == null
                      ? (_kind == TaskKind.exam ? '选择考试开始时间' : '选择截止时间（DDL）')
                      : '${_deadline!.year}-${_deadline!.month.toString().padLeft(2, '0')}-${_deadline!.day.toString().padLeft(2, '0')} '
                          '${_deadline!.hour.toString().padLeft(2, '0')}:${_deadline!.minute.toString().padLeft(2, '0')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (_deadline != null) ...[
              const SizedBox(width: 6),
              IconButton(
                tooltip: '清除时间',
                onPressed: () => setState(() => _deadline = null),
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ],
        ),
        if (_kind == TaskKind.exam) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _locationCtrl,
                  decoration: const InputDecoration(
                    labelText: '考场 / 教室',
                    hintText: '如：江安一教A座302',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _seatCtrl,
                  decoration: const InputDecoration(
                    labelText: '座位号',
                    hintText: '如：18号',
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _noteCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: '备注（可选）',
            hintText: '如：提交到班委邮箱 / 开卷可带纸质笔记',
          ),
        ),
        const SizedBox(height: 12),
        if (_manualAttachment != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppPalette.cobaltSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.attach_file_rounded,
                  size: 18,
                  color: AppPalette.cobaltBrand,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _manualAttachment!.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.cobaltBrand,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '移除附件',
                  onPressed: () => setState(() => _manualAttachment = null),
                  icon: const Icon(Icons.close, size: 18),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          )
        else if (_effectiveSharedDocument != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppPalette.cobaltSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.attach_file_rounded,
                  size: 18,
                  color: AppPalette.cobaltBrand,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '将附带已带入文件：${_effectiveSharedDocument!.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.cobaltBrand,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: _pickManualAttachment,
                  child: const Text('更换'),
                ),
              ],
            ),
          )
        else
          OutlinedButton.icon(
            onPressed: _pickManualAttachment,
            icon: const Icon(Icons.attach_file_rounded, size: 18),
            label: const Text('导入作业附件（PDF / Word / 图片等，可选）'),
          ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _saveManual,
          child: Text(
            (_manualAttachment != null || _effectiveSharedDocument != null)
                ? '保存到看板（含附件）'
                : '保存到看板',
          ),
        ),
      ],
    );
  }

  Widget _buildPasteTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          '把微信 / QQ / 钉钉群里的作业或考试通知粘贴到下方，自动识别时间、考场和课程。老师分多条发通知时，可复制一条点「粘贴并解析」，再复制下一条点「+ 追加下一条」合并识别。',
          style: TextStyle(
            fontSize: 12.5,
            color: AppPalette.inkSecondary,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: _isRunningTextAi
                  ? null
                  : () => _pasteAndParseClipboard(append: false),
              icon: const Icon(Icons.content_paste_go_rounded, size: 17),
              label: const Text('粘贴并解析'),
            ),
            OutlinedButton.icon(
              onPressed: _isRunningTextAi
                  ? null
                  : () => _pasteAndParseClipboard(append: true),
              icon: const Icon(Icons.playlist_add_rounded, size: 18),
              label: const Text('+ 追加下一条'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _pasteCtrl,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText:
                '示例：\n《数学分析-1》期末考试 2027-01-08 08:30-10:30 江安一教A座302 座位18号\n本周五晚23:59前交《计算机网络》实验报告\n\n老师分多条发通知时，可复制一条点「粘贴并解析」，再复制下一条点「+ 追加下一条」合并识别',
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: _isRunningTextAi ? null : _runLocalTextParse,
              icon: const Icon(Icons.auto_fix_high, size: 17),
              label: const Text('本地规则解析'),
            ),
            FilledButton.icon(
              onPressed: _isRunningTextAi ? null : _runCloudTextParse,
              icon: const Icon(Icons.auto_awesome, size: 17),
              label: Text(
                widget.controller.hasCloudAiKey ? 'AI 精简整理' : '免费 AI 整理',
              ),
            ),
            TextButton.icon(
              onPressed: _isRunningTextAi ? null : _openAiSettings,
              icon: const Icon(Icons.tune_rounded, size: 16),
              label: const Text('API 设置'),
            ),
          ],
        ),
        if (_isRunningTextAi) ...[
          const SizedBox(height: 14),
          const LinearProgressIndicator(),
        ],
        if (_textStatus != null) ...[
          const SizedBox(height: 10),
          Text(
            _textStatus!,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppPalette.cobaltBrand,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
        if (_textError != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppPalette.urgencyRedSoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              _textError!,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppPalette.urgencyRed,
              ),
            ),
          ),
        ],
        if (_textDrafts.isNotEmpty) ...[
          const SizedBox(height: 14),
          ..._textDrafts.map(
            (item) => _DraftPreviewCard(
              key: ObjectKey(item),
              item: item,
              onChanged: () => setState(() {}),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => _importSelectedDrafts(
              _textDrafts,
              TaskSource.textParse,
              attachment: _effectiveSharedDocument,
            ),
            child: Text(
              _effectiveSharedDocument != null
                  ? '导入选中的 ${_textDrafts.where((e) => e.selected).length} 条待办（含附件）'
                  : '导入选中的 ${_textDrafts.where((e) => e.selected).length} 条待办',
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildThumbPlaceholder(int index) {
    return Container(
      color: AppPalette.cobaltSoft,
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.image_outlined,
            size: 18,
            color: AppPalette.cobaltBrand,
          ),
          Text(
            '图${index + 1}',
            style: const TextStyle(
              fontSize: 10,
              color: AppPalette.cobaltBrand,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedPhotosBar() {
    final count = _pickedImagePaths.length;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 10),
      decoration: BoxDecoration(
        color: AppPalette.paperCanvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppPalette.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.collections_outlined,
                size: 16,
                color: AppPalette.cobaltBrand,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '已选 $count 张截图',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppPalette.inkPrimary,
                  ),
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                onPressed: (_isRunningOcr || count >= _maxPickedImages)
                    ? null
                    : () => _runOfflineOcrGallery(append: true),
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 15),
                label: const Text('+ 追加'),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  foregroundColor: AppPalette.inkSecondary,
                ),
                onPressed: _isRunningOcr ? null : _clearPickedImages,
                child: const Text('清空'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var index = 0; index < _pickedImagePaths.length; index++) ...[
                  if (index > 0) const SizedBox(width: 8),
                  _buildPhotoThumbnailItem(index),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotoThumbnailItem(int index) {
    final path = _pickedImagePaths[index];
    final file = File(path);
    final exists = file.existsSync();
    return SizedBox(
      width: 48,
      height: 48,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: exists
                  ? Image.file(
                      file,
                      fit: BoxFit.cover,
                      cacheWidth: 144,
                      errorBuilder: (_, __, ___) =>
                          _buildThumbPlaceholder(index),
                    )
                  : _buildThumbPlaceholder(index),
            ),
          ),
          Positioned(
            top: 2,
            right: 2,
            child: Semantics(
              button: true,
              label: '移除第 ${index + 1} 张截图',
              child: GestureDetector(
                onTap: _isRunningOcr ? null : () => _removePickedImageAt(index),
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: const BoxDecoration(
                    color: Color(0xA6000000),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.close,
                    size: 12,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOcrTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          '支持一次选多张截图或导入 PDF / Word，均先在本机离线解析。需要云端整理时请点下方按钮，确认后再发送。',
          style: TextStyle(fontSize: 12.5, color: AppPalette.inkSecondary, height: 1.4),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _isRunningOcr
                    ? null
                    : () => _runOfflineOcrGallery(append: false),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: const Text(
                  '从相册选截图',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _isRunningOcr ? null : _runOfflineOcrCamera,
                icon: const Icon(Icons.camera_alt_outlined, size: 18),
                label: const Text(
                  '拍照识别',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _isRunningOcr ? null : _pickDocumentForImport,
          icon: const Icon(Icons.description_outlined, size: 18),
          label: const Text('导入 PDF / Word 文档（.pdf / .docx）'),
        ),
        if (_pickedImagePaths.isNotEmpty) _buildSelectedPhotosBar(),
        if (_isRunningOcr) ...[
          const SizedBox(height: 20),
          const Center(child: CircularProgressIndicator()),
          const SizedBox(height: 8),
          Center(
            child: Text(
              _ocrBusyLabel,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppPalette.inkSecondary,
              ),
            ),
          ),
        ],
        if (_ocrStatus != null) ...[
          const SizedBox(height: 10),
          Text(
            _ocrStatus!,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppPalette.cobaltBrand,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _isRunningOcr ? null : _runCloudVisionParse,
              icon: const Icon(Icons.auto_awesome, size: 17),
              label: Text(
                widget.controller.hasCloudAiKey ? '云端识别' : '配置云端识别',
              ),
            ),
            TextButton.icon(
              onPressed: _isRunningOcr ? null : _openAiSettings,
              icon: const Icon(Icons.tune_rounded, size: 16),
              label: const Text('API 设置'),
            ),
          ],
        ),
        if (_ocrError != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppPalette.urgencyRedSoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              _ocrError!,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppPalette.urgencyRed,
              ),
            ),
          ),
        ],
        if (_ocrDrafts.isNotEmpty) ...[
          const SizedBox(height: 12),
          ..._ocrDrafts.map(
            (item) => _DraftPreviewCard(
              key: ObjectKey(item),
              item: item,
              onChanged: () => setState(() {}),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => _importSelectedDrafts(
              _ocrDrafts,
              TaskSource.ocrImport,
              attachment: _effectiveSharedDocument,
            ),
            child: Text(
              _effectiveSharedDocument != null
                  ? '一键导入选中的 ${_ocrDrafts.where((e) => e.selected).length} 条卡片（含附件）'
                  : '一键导入选中的 ${_ocrDrafts.where((e) => e.selected).length} 条卡片',
            ),
          ),
        ],
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppPalette.paperCanvas,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppPalette.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.text_snippet_outlined,
                    size: 16,
                    color: AppPalette.inkSecondary,
                  ),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '识别原文（可微调错字或日期后重解析）',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _ocrRawTextCtrl,
                minLines: 3,
                maxLines: 6,
                style: const TextStyle(fontSize: 13, height: 1.4),
                decoration: const InputDecoration(
                  hintText: '离线识图后的原文会显示在这里；若有个别错字（如 0/O 或日期断开），可直接修改后点击下方按钮重新解析…',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _isRunningOcr ? null : _reparseOcrRawText,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('重新解析文本'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EditableDraft {
  _EditableDraft({required ParsedTaskDraft draft})
      : title = draft.title,
        kind = draft.kind,
        courseName = draft.courseName,
        deadline = draft.deadline,
        location = draft.location,
        seatNumber = draft.seatNumber,
        note = draft.note;

  bool selected = true;
  String title;
  TaskKind kind;
  String? courseName;
  DateTime? deadline;
  String? location;
  String? seatNumber;
  String? note;

  ParsedTaskDraft toDraft() => ParsedTaskDraft(
        title: title,
        kind: kind,
        courseName: courseName,
        deadline: deadline,
        location: location,
        seatNumber: seatNumber,
        note: note,
      );
}

class _DraftPreviewCard extends StatelessWidget {
  const _DraftPreviewCard({
    super.key,
    required this.item,
    required this.onChanged,
  });

  final _EditableDraft item;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final due = item.deadline;
    final dueText = due == null
        ? '未识别到时间'
        : '${due.year}-${due.month.toString().padLeft(2, '0')}-${due.day.toString().padLeft(2, '0')} '
            '${due.hour.toString().padLeft(2, '0')}:${due.minute.toString().padLeft(2, '0')}';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 10, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: item.selected,
              visualDensity: VisualDensity.compact,
              onChanged: (v) {
                item.selected = v ?? false;
                onChanged();
              },
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    initialValue: item.title,
                    onChanged: (v) => item.title = v,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.inkPrimary,
                    ),
                    decoration: const InputDecoration(
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 2),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: Text(item.kind.label),
                        selected: true,
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) {
                          item.kind = item.kind == TaskKind.exam
                              ? TaskKind.assignment
                              : TaskKind.exam;
                          onChanged();
                        },
                      ),
                      Chip(
                        label: Text(dueText),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      if (item.location != null && item.location!.isNotEmpty)
                        Chip(
                          label: Text(item.location!),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ),
                      if (item.seatNumber != null &&
                          item.seatNumber!.isNotEmpty)
                        Chip(
                          label: Text('座 ${item.seatNumber!}'),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ),
                    ],
                  ),
                  if (item.note != null && item.note!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      item.note!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppPalette.inkSecondary,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExistingTaskPickerSheet extends StatefulWidget {
  const _ExistingTaskPickerSheet({
    required this.documentName,
    required this.tasks,
  });

  final String documentName;
  final List<TaskItem> tasks;

  @override
  State<_ExistingTaskPickerSheet> createState() =>
      _ExistingTaskPickerSheetState();
}

class _ExistingTaskPickerSheetState extends State<_ExistingTaskPickerSheet> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _formatDeadline(DateTime? d) {
    if (d == null) return '未设时间';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.tasks
        : widget.tasks.where((t) {
            final haystack = [
              t.title,
              t.courseName ?? '',
              t.location ?? '',
              t.kind.label,
              t.source.label,
            ].join(' ').toLowerCase();
            return haystack.contains(q);
          }).toList();

    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppPalette.hairline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '选择要挂载附件的待办',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppPalette.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '将「${widget.documentName}」直接挂到已有待办或考试卡片上',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppPalette.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  hintText: '搜索已有待办、考试或课程…',
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          tooltip: '清空搜索',
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close, size: 17),
                        )
                      : null,
                ),
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          '没有匹配的已有待办，请换个关键词试试',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppPalette.inkSecondary,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final task = filtered[index];
                        final hasAttachment = task.attachmentPath != null &&
                            task.attachmentPath!.trim().isNotEmpty;
                        final metaParts = <String>[
                          task.kind.label,
                          if (task.courseName != null &&
                              task.courseName!.trim().isNotEmpty)
                            task.courseName!.trim(),
                          _formatDeadline(task.deadline),
                          if (task.status.isDone) '已完成',
                        ];
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => Navigator.pop(context, task),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppPalette.paperCanvas,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppPalette.hairline),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        task.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: AppPalette.inkPrimary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      size: 18,
                                      color: AppPalette.inkMuted,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  metaParts.join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppPalette.inkSecondary,
                                  ),
                                ),
                                if (hasAttachment) ...[
                                  const SizedBox(height: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppPalette.urgencyAmberSoft,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      '已有附件，点击替换',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: AppPalette.urgencyAmber,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
