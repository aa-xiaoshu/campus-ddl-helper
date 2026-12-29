import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/models/task_item.dart';
import '../../core/theme.dart';
import '../../data/app_controller.dart';
import '../../services/chinese_notice_parser.dart';
import '../../services/offline_ocr_service.dart';

class AddTaskSheet extends StatefulWidget {
  const AddTaskSheet({super.key, required this.controller});

  final AppController controller;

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

  // Tab 2: 粘贴文字解析（不自动读取剪贴板）
  final _pasteCtrl = TextEditingController();
  List<_EditableDraft> _textDrafts = [];

  // Tab 3: 纯离线 OCR 识图建卡（0 API Key）
  final _ocrService = OfflineOcrService();
  final _imagePicker = ImagePicker();
  final _ocrRawTextCtrl = TextEditingController();
  bool _isRunningOcr = false;
  String? _ocrError;
  List<_EditableDraft> _ocrDrafts = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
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

  Future<void> _saveManual() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先填写标题')),
      );
      return;
    }
    await widget.controller.addManualTask(
      title: title,
      kind: _kind,
      source: TaskSource.manual,
      courseName: _courseCtrl.text,
      deadline: _deadline,
      location: _locationCtrl.text,
      seatNumber: _seatCtrl.text,
      note: _noteCtrl.text,
    );
    if (mounted) Navigator.pop(context);
  }

  void _runLocalTextParse() {
    final raw = _pasteCtrl.text.trim();
    if (raw.isEmpty) return;
    final drafts = ChineseNoticeParser.parseMultiLineText(raw);
    setState(() {
      _textDrafts = drafts.map((d) => _EditableDraft(draft: d)).toList();
    });
  }

  Future<void> _runOfflineOcr(ImageSource source) async {
    try {
      final file = await _imagePicker.pickImage(source: source);
      if (file == null) return;
      setState(() {
        _isRunningOcr = true;
        _ocrError = null;
      });
      final res = await _ocrService.recognizeImageFile(file.path);
      if (!mounted) return;
      final joinedRaw = res.rawRows.join('\n').trim();
      _ocrRawTextCtrl.text = joinedRaw;
      setState(() {
        _ocrDrafts = res.drafts.map((d) => _EditableDraft(draft: d)).toList();
        if (joinedRaw.isEmpty) {
          _ocrError = '未在图片中识别到有效文字，可换一张更清晰的截图重试。';
        } else if (_ocrDrafts.isEmpty) {
          _ocrError = '已识别出原文，可在下方微调错字或日期后点「重新解析文本」。';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ocrError = '离线识图失败：$e';
      });
    } finally {
      if (mounted) {
        setState(() => _isRunningOcr = false);
      }
    }
  }

  void _reparseOcrRawText() {
    final raw = _ocrRawTextCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _ocrDrafts = [];
        _ocrError = '识别原文为空，请先选图或在输入框内补充文字。';
      });
      return;
    }
    final drafts = ChineseNoticeParser.parseMultiLineText(raw);
    setState(() {
      _ocrDrafts = drafts.map((d) => _EditableDraft(draft: d)).toList();
      _ocrError = drafts.isEmpty
          ? '未能从当前文本解析出待办，请检查日期或换行格式后再试。'
          : null;
    });
  }

  Future<void> _importSelectedDrafts(
    List<_EditableDraft> list,
    TaskSource source,
  ) async {
    final selected =
        list.where((e) => e.selected).map((e) => e.toDraft()).toList();
    if (selected.isEmpty) return;
    final count = await widget.controller.importDrafts(selected, source: source);
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已添加 $count 条待办到看板')),
    );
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
                Tab(text: '离线识图'),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildManualTab(),
                  _buildPasteTab(),
                  _buildOcrTab(),
                ],
              ),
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
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _saveManual,
          child: const Text('保存到看板'),
        ),
      ],
    );
  }

  Widget _buildPasteTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          '把微信 / QQ / 钉钉群里的作业或考试通知粘贴到下方，纯本地解析时间、考场与关键词（不自动读剪贴板，不联网）。',
          style: TextStyle(fontSize: 12.5, color: AppPalette.inkSecondary),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _pasteCtrl,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText:
                '示例：\n《数学分析-1》期末考试 2027-01-08 08:30-10:30 江安一教A座302 座位18号\n本周五晚23:59前交《计算机网络》实验报告',
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.tonalIcon(
          onPressed: _runLocalTextParse,
          icon: const Icon(Icons.auto_fix_high, size: 18),
          label: const Text('本地解析生成待办卡片'),
        ),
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
            onPressed: () =>
                _importSelectedDrafts(_textDrafts, TaskSource.textParse),
            child: Text(
              '导入选中的 ${_textDrafts.where((e) => e.selected).length} 条待办',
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
          '纯本地中文离线识图（0 API Key、断网可用）：选择考试表、课表或群聊截图，按坐标分行转成统一格式的待办/考试卡片。',
          style: TextStyle(fontSize: 12.5, color: AppPalette.inkSecondary),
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
        if (_isRunningOcr) ...[
          const SizedBox(height: 24),
          const Center(child: CircularProgressIndicator()),
          const SizedBox(height: 8),
          const Center(
            child: Text(
              '正在本地离线识图并还原表格行…',
              style: TextStyle(fontSize: 12.5, color: AppPalette.inkSecondary),
            ),
          ),
        ],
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
            onPressed: () =>
                _importSelectedDrafts(_ocrDrafts, TaskSource.ocrImport),
            child: Text(
              '一键导入选中的 ${_ocrDrafts.where((e) => e.selected).length} 条卡片',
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
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
