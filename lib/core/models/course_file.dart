class CourseFileItem {
  const CourseFileItem({
    required this.id,
    required this.courseId,
    required this.dataId,
    required this.name,
    required this.fileType,
    required this.isFolder,
    this.openUrl,
  });

  final String id;
  final String courseId;
  final String dataId;
  final String name;
  final String fileType;
  final bool isFolder;
  final String? openUrl;

  Map<String, Object?> toMap() => {
        'id': id,
        'course_id': courseId,
        'data_id': dataId,
        'name': name,
        'file_type': fileType,
        'is_folder': isFolder ? 1 : 0,
        'open_url': openUrl,
      };

  static CourseFileItem fromMap(Map<String, Object?> map) {
    return CourseFileItem(
      id: map['id'] as String,
      courseId: map['course_id'] as String,
      dataId: map['data_id'] as String,
      name: map['name'] as String,
      fileType: map['file_type'] as String? ?? 'file',
      isFolder: (map['is_folder'] as int? ?? 0) == 1,
      openUrl: map['open_url'] as String?,
    );
  }
}
