class AuditLogEntry {
  const AuditLogEntry({
    required this.timestamp,
    required this.platform,
    required this.method,
    required this.endpoint,
    required this.statusCode,
    required this.summary,
    this.trippedCircuitBreaker = false,
  });

  final DateTime timestamp;
  final String platform;
  final String method; // 永远只记录只读 GET，便于用户自证合规
  final String endpoint;
  final int statusCode;
  final String summary;
  final bool trippedCircuitBreaker;

  Map<String, Object?> toMap() => {
        'ts_ms': timestamp.millisecondsSinceEpoch,
        'platform': platform,
        'method': method,
        'endpoint': endpoint,
        'status_code': statusCode,
        'summary': summary,
        'tripped': trippedCircuitBreaker ? 1 : 0,
      };

  static AuditLogEntry fromMap(Map<String, Object?> map) {
    return AuditLogEntry(
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['ts_ms'] as int),
      platform: map['platform'] as String,
      method: map['method'] as String,
      endpoint: map['endpoint'] as String,
      statusCode: map['status_code'] as int,
      summary: map['summary'] as String,
      trippedCircuitBreaker: (map['tripped'] as int? ?? 0) == 1,
    );
  }
}
