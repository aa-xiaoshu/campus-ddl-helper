import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/app_controller.dart';
import '../services/share_intake_service.dart';
import 'pages/agenda_page.dart';
import 'pages/courses_page.dart';
import 'pages/grades_page.dart';
import 'pages/tools_page.dart';
import 'widgets/add_task_sheet.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    // 监听从微信 / QQ / 钉钉 / 相册系统分享直达的文字或图片
    ShareIntakeService.listen(_handleIncomingShare);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final initial = await ShareIntakeService.consumeInitialShare();
      if (initial != null && mounted) {
        _handleIncomingShare(initial);
      }
    });
  }

  void _handleIncomingShare(IncomingSharePayload payload) {
    if (!mounted) return;
    setState(() => _tabIndex = 0);
    if (payload.type == IncomingShareType.text &&
        payload.text != null &&
        payload.text!.isNotEmpty) {
      _openAddSheet(
        initialTabIndex: 1,
        initialSharedText: payload.text,
      );
    } else if (payload.type == IncomingShareType.image &&
        payload.imagePath != null &&
        payload.imagePath!.isNotEmpty) {
      _openAddSheet(
        initialTabIndex: 2,
        initialSharedImagePath: payload.imagePath,
      );
    }
  }

  void _openAddSheet({
    int initialTabIndex = 0,
    String? initialSharedText,
    String? initialSharedImagePath,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => AddTaskSheet(
        controller: widget.controller,
        initialTabIndex: initialTabIndex,
        initialSharedText: initialSharedText,
        initialSharedImagePath: initialSharedImagePath,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      AgendaPage(controller: widget.controller),
      CoursesPage(controller: widget.controller),
      GradesPage(controller: widget.controller),
      ToolsPage(controller: widget.controller),
    ];

    return Scaffold(
      body: IndexedStack(index: _tabIndex, children: pages),
      floatingActionButton: _tabIndex == 0
          ? FloatingActionButton.extended(
              onPressed: _openAddSheet,
              backgroundColor: AppPalette.cobaltBrand,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('记一条'),
            )
          : null,
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppPalette.hairline)),
        ),
        child: NavigationBar(
          selectedIndex: _tabIndex,
          onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.checklist_rounded),
              selectedIcon: Icon(Icons.checklist_rounded),
              label: '待办',
            ),
            NavigationDestination(
              icon: Icon(Icons.menu_book_outlined),
              selectedIcon: Icon(Icons.menu_book_rounded),
              label: '课程',
            ),
            NavigationDestination(
              icon: Icon(Icons.grading_outlined),
              selectedIcon: Icon(Icons.grading_rounded),
              label: '成绩',
            ),
            NavigationDestination(
              icon: Icon(Icons.grid_view_outlined),
              selectedIcon: Icon(Icons.grid_view_rounded),
              label: '工具',
            ),
          ],
        ),
      ),
    );
  }
}
