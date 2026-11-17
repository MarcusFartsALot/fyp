class AppAnnouncement {
  const AppAnnouncement({
    required this.id,
    required this.title,
    required this.body,
  });

  factory AppAnnouncement.fromJson(Map<String, dynamic> json) =>
      AppAnnouncement(
        id: json['id'] as String,
        title: json['title'] as String,
        body: json['body'] as String,
      );

  final String id, title, body;
}
