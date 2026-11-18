class AppAnnouncement {
  const AppAnnouncement({
    required this.id,
    required this.title,
    required this.body,
    this.publishedAt,
  });

  factory AppAnnouncement.fromJson(Map<String, dynamic> json) =>
      AppAnnouncement(
        id: json['id'] as String,
        title: json['title'] as String,
        body: json['body'] as String,
        publishedAt: DateTime.tryParse(json['published_at'] as String? ?? ''),
      );

  final String id, title, body;
  final DateTime? publishedAt;
}
