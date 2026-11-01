enum NotificationKind { export, sync }

class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.kind,
    this.read = false,
  });
  final String id, title, body;
  final DateTime createdAt;
  final NotificationKind kind;
  final bool read;

  AppNotification markRead() => AppNotification(
    id: id,
    title: title,
    body: body,
    createdAt: createdAt,
    kind: kind,
    read: true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'at': createdAt.toIso8601String(),
    'kind': kind.name,
    'read': read,
  };

  factory AppNotification.fromJson(Map<String, dynamic> json) =>
      AppNotification(
        id: json['id'] as String,
        title: json['title'] as String,
        body: json['body'] as String,
        createdAt: DateTime.parse(json['at'] as String),
        kind: NotificationKind.values.byName(json['kind'] as String),
        read: json['read'] == true,
      );
}
