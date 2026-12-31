import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../data/app_controller.dart';
import '../services/share_intake_service.dart';
import 'pages/agenda_page.dart';
import 'pages/courses_page.dart';
import 'pages/exam_week_page.dart';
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
  int _openAddSheetCount = 0;

  @override
  void initState() {
    super.initState();
    // 监听从微信 / QQ / 钉钉 / 相册通过分享、其他应用打开或划词菜单直达的文字与图片
    ShareIntakeService.listen(_handleIncomingShare);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final initial = await ShareIntakeService.consumeInitialShare();
      if (initial != null && mounted) {
        _handleIncomingShare(initial);
      }
    });
  }

  @override
  void dispose() {
    ShareIntakeService.clearListener();
    super.dispose();
  }

  void _handleIncomingShare(IncomingSharePayload payload) {
    if (!mounted) return;
    setState(() => _tabIndex = 0);
    if (_openAddSheetCount > 0 && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    if (payload.type == IncomingShareType.text &&
        payload.text != null &&
        payload.text!.isNotEmpty) {
      _openAddSheet(
        initialTabIndex: 1,
        initialSharedText: payload.text,
      );
    } else if (payload.type == IncomingShareType.image &&
        payload.imagePaths.isNotEmpty) {
      _openAddSheet(
        initialTabIndex: 2,
        initialSharedImagePaths: payload.imagePaths,
      );
    } else if (payload.type == IncomingShareType.document &&
        payload.documentPath != null &&
        payload.documentPath!.isNotEmpty) {
      _openAddSheet(
        initialTabIndex: 2,
        initialSharedDocumentPath: payload.documentPath,
        initialSharedDocumentName: payload.documentName,
      );
    }
  }

  Future<void> _openAddSheet({
    int initialTabIndex = 0,
    String? initialSharedText,
    String? initialSharedImagePath,
    List<String>? initialSharedImagePaths,
    String? initialSharedDocumentPath,
    String? initialSharedDocumentName,
  }) async {
    _openAddSheetCount++;
    try {
      await showModalBottomSheet<void>(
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
          initialSharedImagePaths: initialSharedImagePaths,
          initialSharedDocumentPath: initialSharedDocumentPath,
          initialSharedDocumentName: initialSharedDocumentName,
        ),
      );
    } finally {
      if (_openAddSheetCount > 0) {
        _openAddSheetCount--;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      AgendaPage(
        controller: widget.controller,
        onOpenExamWeek: () => setState(() => _tabIndex = 1),
      ),
      ExamWeekPage(controller: widget.controller),
      CoursesPage(controller: widget.controller),
      GradesPage(controller: widget.controller),
      ToolsPage(controller: widget.controller),
    ];

    return Scaffold(
      body: IndexedStack(index: _tabIndex, children: pages),
      floatingActionButton: _tabIndex == 0
          ? FloatingActionButton.extended(
              heroTag: 'home_add_task_fab',
              onPressed: () {
                HapticFeedback.lightImpact();
                _openAddSheet();
              },
              elevation: 2,
              highlightElevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              backgroundColor: AppPalette.cobaltBrand,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text(
                '记一条',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.1,
                ),
              ),
            )
          : null,
      bottomNavigationBar: AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          final pendingExamCount = widget.controller.visibleExamTasks
              .where((e) => !e.status.isDone)
              .length;
          final navBg = Theme.of(context).navigationBarTheme.backgroundColor ??
              AppPalette.surfaceCard;
          final isFrosted = navBg.a < 0.99;

          final navBar = DecoratedBox(
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: AppPalette.hairline, width: 0.5),
              ),
            ),
            child: NavigationBar(
              height: 60,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              selectedIndex: _tabIndex,
              onDestinationSelected: (idx) {
                if (idx != _tabIndex) {
                  HapticFeedback.selectionClick();
                  setState(() => _tabIndex = idx);
                }
              },
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.checklist_rounded),
                  selectedIcon: Icon(Icons.checklist_rounded),
                  label: '待办',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: pendingExamCount > 0,
                    label: Text(
                      '$pendingExamCount',
                      style: const TextStyle(
                        fontFeatures: AppPalette.tabularFigures,
                      ),
                    ),
                    backgroundColor: AppPalette.examViolet,
                    child: const Icon(Icons.event_note_outlined),
                  ),
                  selectedIcon: Badge(
                    isLabelVisible: pendingExamCount > 0,
                    label: Text(
                      '$pendingExamCount',
                      style: const TextStyle(
                        fontFeatures: AppPalette.tabularFigures,
                      ),
                    ),
                    backgroundColor: AppPalette.examViolet,
                    child: const Icon(Icons.event_note_rounded),
                  ),
                  label: '考试周',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.menu_book_outlined),
                  selectedIcon: Icon(Icons.menu_book_rounded),
                  label: '课程',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.grading_outlined),
                  selectedIcon: Icon(Icons.grading_rounded),
                  label: '成绩',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.grid_view_outlined),
                  selectedIcon: Icon(Icons.grid_view_rounded),
                  label: '工具',
                ),
              ],
            ),
          );

          return ClipRect(
            child: isFrosted
                ? BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: navBar,
                  )
                : navBar,
          );
        },
      ),
    );
  }
}
