class Note {
  final String id;
  final String content;
  bool isCompleted;
  final DateTime createdAt;

  Note({
    required this.id,
    required this.content,
    this.isCompleted = false,
    required this.createdAt,
  });

  /// Převede poznámku na mapu pro uložení do JSON.
  Map<String, dynamic> toJson() => {
        'id': id,
        'content': content,
        'isCompleted': isCompleted,
        'createdAt': createdAt.toIso8601String(),
      };

  /// Vytvoří poznámku z dekódovaného JSON objektu.
  factory Note.fromJson(Map<String, dynamic> json) {
    final rawContent = json['content'];
    if (rawContent is! String || rawContent.trim().isEmpty) {
      throw const FormatException('Poznámka nemá platný textový obsah.');
    }

    final rawId = json['id'];
    final id = (rawId is String && rawId.trim().isNotEmpty)
        ? rawId
        : DateTime.now().microsecondsSinceEpoch.toString();

    final rawCompleted = json['isCompleted'];
    final isCompleted = rawCompleted is bool ? rawCompleted : false;

    final rawCreatedAt = json['createdAt'];
    DateTime createdAt;
    if (rawCreatedAt is String) {
      createdAt = DateTime.tryParse(rawCreatedAt) ?? DateTime.now();
    } else {
      createdAt = DateTime.now();
    }

    return Note(
      id: id,
      content: rawContent,
      isCompleted: isCompleted,
      createdAt: createdAt,
    );
  }
}
