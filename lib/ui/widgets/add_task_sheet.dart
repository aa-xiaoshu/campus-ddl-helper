import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/models/task_item.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../../services/chinese_notice_parser.dart';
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
    this.initialSharedDocumentPath,
    this.initialSharedDocumentName,
    this.ocrService,
    this.imagePickerOverride,
  });

  final AppController controller;
  final int initialTabIndex;
  final TaskKind initialKind;
  final String? initialSharedText;
  final String? initialSharedImagePath;
  final String? initialSharedDocumentPath;
  final String? initialSharedDocumentName;
  final OfflineOcrService? ocrService;
  final Future<String?> Function(ImageSource source)? imagePickerOverride;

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
  late final OfflineOcrService _ocrService =
      widget.ocrService ?? OfflineOcrService();
  final _documentService = DocumentImportService();
  final _imagePicker = ImagePicker();
  final _ocrRawTextCtrl = TextEditingController();
  String? _pickedImagePath;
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
    final sharedImg = widget.initialSharedImagePath?.trim();
    if (sharedImg != null && sharedImg.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _runLocalOcrOnPath(sharedImg);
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
    final drafts = ChineseNoticeParser.parseMultiLineText(
      raw,
      defaultKind: _preferredDefaultKind,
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

  Future<void> _runOfflineOcr(ImageSource source) async {
    try {
      final pickedPath = widget.imagePickerOverride != null
          ? await widget.imagePickerOverride!(source)
          : (await _imagePicker.pickImage(
              source: source,
              maxWidth: 1600,
              imageQuality: 85,
            ))
              ?.path;
      if (pickedPath == null || !mounted) return;
      await _runLocalOcrOnPath(pickedPath);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ocrError = '选图失败：$e';
      });
    }
  }

  /// 对指定本地图片路径执行 100% 本地离线 OCR（供相册选图与微信/QQ 分享直达共用，绝不自动上传云端）。
  /// 保留已带入的 PDF/Word 文档（_pickedDocument），方便打开文档后继续选截图识图并一并附带原文件。
  Future<void> _runLocalOcrOnPath(String imagePath) async {
    final jobId = ++_ocrJobSeq;
    _pickedImagePath = imagePath;
    // 保存 Key 不表示授权上传新选中的图片。
    setState(() {
      _isRunningOcr = true;
      _ocrBusyLabel = '正在本地离线识图并还原表格行…';
      _ocrRawTextCtrl.clear();
      _ocrDrafts = [];
      _ocrStatus = null;
      _ocrError = null;
    });
    try {
      final res = await _ocrService.recognizeImageFile(
        imagePath,
        defaultKind: _preferredDefaultKind,
      );
      if (!mounted || jobId != _ocrJobSeq) return;
      final joinedRaw = res.rawRows.join('\n').trim();
      _ocrRawTextCtrl.text = joinedRaw;

      setState(() {
        _ocrDrafts = res.drafts.map((d) => _EditableDraft(draft: d)).toList();
        _ocrStatus = '离线识图完成，共 ${res.drafts.length} 条（复杂图片可点下方「云端识别」）';
        if (joinedRaw.isEmpty) {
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
    _pickedImagePath = null;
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
      _pickedImagePath = extraction.firstPageImage;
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
    if (_pickedImagePath == null && _ocrRawTextCtrl.text.trim().isEmpty) {
      showAppToast(context, '请先从相册选截图或拍照');
      return;
    }
    final config = widget.controller.cloudAiConfig;
    final supportsVision =
        _pickedImagePath != null && config.supportsDirectImage;
    final host = Uri.tryParse(config.effectiveBaseUrl)?.host ?? '';
    final payload = supportsVision ? '所选图片及识别文字' : '当前识别文字';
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
          ? '正在将截图直传官方视觉模型精准解析…'
          : '正在调用云端模型整理识图原文…';
      _ocrStatus = null;
      _ocrError = null;
    });
    try {
      String? fallbackNote;
      final rawDrafts = _pickedImagePath != null
          ? await widget.controller.extractWithCloudAiImage(
              imagePath: _pickedImagePath!,
              fallbackOcrText: _ocrRawTextCtrl.text,
              onProgress: (msg) {
                fallbackNote = msg;
                if (mounted) setState(() => _ocrBusyLabel = msg);
              },
            )
          : await widget.controller.extractWithCloudAiText(_ocrRawTextCtrl.text);
      if (!mounted) return;
      final drafts = rawDrafts.map((d) {
        if (widget.initialKind == TaskKind.exam && d.kind == TaskKind.manual) {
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
      }).toList();
      final sec = (sw.elapsedMilliseconds / 1000).toStringAsFixed(1);
      setState(() {
        _ocrDrafts = drafts.map((d) => _EditableDraft(draft: d)).toList();
        _ocrStatus = fallbackNote != null
            ? '已自动切换备用模型完成整理（${sec}s），共 ${drafts.length} 条'
            : 'AI 视觉整理完成（${sec}s），共 ${drafts.length} 条';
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
    final drafts = ChineseNoticeParser.parseMultiLineText(
      raw,
      defaultKind: _preferredDefaultKind,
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: AppPalette.cobaltSoft,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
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
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              onPressed: () => setState(
                () => _attachDocumentOnImport = !_attachDocumentOnImport,
              ),
              child: Text(_attachDocumentOnImport ? '不附带' : '附带'),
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
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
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

  Widget _buildOcrTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          '选图或导入 PDF / Word 后仅在本机解析。需要云端整理时请点下方按钮，确认后再发送。',
          style: TextStyle(fontSize: 12.5, color: AppPalette.inkSecondary, height: 1.4),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _isRunningOcr
                    ? null
                    : () => _runOfflineOcr(ImageSource.gallery),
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
                onPressed: _isRunningOcr
                    ? null
                    : () => _runOfflineOcr(ImageSource.camera),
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
        const SizedBox(height: 12),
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
        const SizedBox(height: 14),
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
        if (_ocrError != null) ...[
          const SizedBox(height: 12),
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
          const SizedBox(height: 14),
          ..._ocrDrafts.map(
            (item) => _DraftPreviewCard(
              key: ObjectKey(item),
              item: item,
              onChanged: () => setState(() {}),
            ),
          ),
          const SizedBox(height: 12),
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
