import 'package:campus_ddl/core/models/task_item.dart';
import 'package:campus_ddl/services/ai_notice_extractor.dart';
import 'package:campus_ddl/services/cloud_ai_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AiNoticeExtractor JSON 解析与容错', () {
    final refNow = DateTime(2026, 12, 29, 20, 0);

    test('支持带 <think> 块和 markdown ```json 围栏的模型输出', () {
      const raw = '''
<think>先分析下这是两次考试和一次作业...</think>
```json
[
  {
    "title": "计算机网络实验报告三",
    "kind": "assignment",
    "course": "计算机网络",
    "deadline": "2027-01-03 23:59",
    "location": null,
    "seat": null,
    "note": "PDF 发学习通，命名学号-姓名"
  },
  {
    "title": "数学分析期末考试",
    "kind": "exam",
    "course": "数学分析-1",
    "deadline": "2027-01-08 08:30",
    "location": "江安一教A座302",
    "seat": "18号",
    "note": "带校园卡和身份证"
  }
]
```
''';
      final drafts = AiNoticeExtractor.parseAiResponseToDrafts(raw, now: refNow);
      expect(drafts.length, 2);

      expect(drafts[0].title, '计算机网络实验报告三');
      expect(drafts[0].kind, TaskKind.assignment);
      expect(drafts[0].courseName, '计算机网络');
      expect(drafts[0].deadline, DateTime(2027, 1, 3, 23, 59));
      expect(drafts[0].note, 'PDF 发学习通，命名学号-姓名');

      expect(drafts[1].title, '数学分析期末考试');
      expect(drafts[1].kind, TaskKind.exam);
      expect(drafts[1].location, '江安一教A座302');
      expect(drafts[1].seatNumber, '18号');
    });

    test('容错处理尾逗号与外层包裹对象 {items: [...]}', () {
      const raw = '''
结果如下：
{
  "items": [
    {
      "title": "操作系统大作业答辩",
      "kind": "exam",
      "deadline": "2027/01/10 14:00",
      "location": "望江基础教学楼B302",
      "seat": "无",
      "note": "null",
    }
  ]
}
''';
      final drafts = AiNoticeExtractor.parseAiResponseToDrafts(raw, now: refNow);
      expect(drafts.length, 1);
      expect(drafts.first.title, '操作系统大作业答辩');
      expect(drafts.first.kind, TaskKind.exam);
      expect(drafts.first.deadline, DateTime(2027, 1, 10, 14, 0));
      expect(drafts.first.seatNumber, isNull);
      expect(drafts.first.note, isNull);
    });

    test('智谱免费预设默认提供官方免费视觉模型与官网控制台链接', () {
      final zhipu = CloudAiService.presetById('zhipu_free');
      expect(zhipu.supportsVision, isTrue);
      expect(zhipu.visionModel, 'glm-4v-flash');
      expect(zhipu.textModel, 'glm-4-flash');
      expect(zhipu.consoleUrl, startsWith('https://bigmodel.cn/'));
      expect(zhipu.tutorialSteps.length, 3);
    });
  });
}
