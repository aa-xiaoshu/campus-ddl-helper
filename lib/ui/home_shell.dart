import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/app_controller.dart';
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

  void _openAddSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => AddTaskSheet(controller: widget.controller),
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
