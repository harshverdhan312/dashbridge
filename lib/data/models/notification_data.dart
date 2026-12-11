class NotificationData {
  const NotificationData({
    required this.notificationKey,
    required this.packageName,
    required this.appName,
    required this.title,
    required this.body,
    this.senderName,
    this.conversationTitle,
    this.category,
    required this.postedAtMs,
    this.isRedacted = false,
    this.isDismissed = false,
  });

  final String notificationKey;
  final String packageName;
  final String appName;
  final String title;
  final String body;
  final String? senderName;
  final String? conversationTitle;
  final String? category;
  final int postedAtMs;
  final bool isRedacted;
  final bool isDismissed;

  Map<String, dynamic> toProtocolPayload() {
    return <String, dynamic>{
      'notificationKey': notificationKey,
      'packageName': packageName,
      'appName': appName,
      'title': title,
      'body': body,
      'senderName': senderName,
      'conversationTitle': conversationTitle,
      'category': category,
      'postedAt': postedAtMs,
      'isRedacted': isRedacted,
    };
  }

  static NotificationData fromMap(Map<String, dynamic> map) {
    return NotificationData(
      notificationKey: map['notificationKey'] as String? ?? '',
      packageName: map['packageName'] as String? ?? '',
      appName: map['appName'] as String? ?? 'App',
      title: map['title'] as String? ?? '',
      body: map['body'] as String? ?? '',
      senderName: map['senderName'] as String?,
      conversationTitle: map['conversationTitle'] as String?,
      category: map['category'] as String?,
      postedAtMs: (map['postedAtMs'] as num?)?.toInt() ??
          (map['postedAt'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      isRedacted: map['isRedacted'] == true,
      isDismissed: map['isDismissed'] == true,
    );
  }

  Map<String, dynamic> toDbMap() {
    return <String, dynamic>{
      'notification_key': notificationKey,
      'package_name': packageName,
      'app_name': appName,
      'title': title,
      'body': body,
      'sender_name': senderName,
      'conversation_title': conversationTitle,
      'category': category,
      'posted_at_ms': postedAtMs,
      'is_redacted': isRedacted ? 1 : 0,
      'is_dismissed': isDismissed ? 1 : 0,
    };
  }

  static NotificationData fromDbMap(Map<String, dynamic> map) {
    return NotificationData(
      notificationKey: map['notification_key'] as String,
      packageName: map['package_name'] as String,
      appName: map['app_name'] as String,
      title: map['title'] as String,
      body: map['body'] as String,
      senderName: map['sender_name'] as String?,
      conversationTitle: map['conversation_title'] as String?,
      category: map['category'] as String?,
      postedAtMs: (map['posted_at_ms'] as num).toInt(),
      isRedacted: (map['is_redacted'] as num?)?.toInt() == 1,
      isDismissed: (map['is_dismissed'] as num?)?.toInt() == 1,
    );
  }

  NotificationData copyWith({
    String? title,
    String? body,
    String? senderName,
    int? postedAtMs,
    bool? isRedacted,
    bool? isDismissed,
  }) {
    return NotificationData(
      notificationKey: notificationKey,
      packageName: packageName,
      appName: appName,
      title: title ?? this.title,
      body: body ?? this.body,
      senderName: senderName ?? this.senderName,
      conversationTitle: conversationTitle,
      category: category,
      postedAtMs: postedAtMs ?? this.postedAtMs,
      isRedacted: isRedacted ?? this.isRedacted,
      isDismissed: isDismissed ?? this.isDismissed,
    );
  }
}
