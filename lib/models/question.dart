import 'package:cloud_firestore/cloud_firestore.dart';

class Question {
  final String id;
  final String text;
  final String type; // 'single', 'multiple', 'tf'
  final List<String> options;
  final List<int> correctAnswers;

  Question({
    required this.id,
    required this.text,
    required this.type,
    required this.options,
    required this.correctAnswers,
  });

  factory Question.fromDoc(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;

    return Question(
      id: doc.id,
      text: data['text'] as String? ?? '',
      type: data['type'] as String? ?? 'single',
      options: (data['options'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      correctAnswers: (data['correctAnswers'] as List<dynamic>? ?? [])
          .map((e) => (e as num).toInt())
          .toList(),
    );
  }
}
