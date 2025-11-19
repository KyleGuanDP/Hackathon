import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'models/question.dart';
import 'result_page.dart';

class QuizPage extends StatefulWidget {
  const QuizPage({super.key});

  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> {
  bool _loading = true;
  String? _error;
  List<Question> _questions = [];

  int _currentIndex = 0; // 当前第几题
  int _remainingSeconds = 60; // 倒计时

  Timer? _timer;

  /// 记录用户答案:
  /// key: 题目 index
  /// value:
  ///   - 单选 / 判断: int（选项索引）
  ///   - 多选: Set<int>（多个选项索引）
  final Map<int, dynamic> _answers = {};

  @override
  void initState() {
    super.initState();
    _loadQuestions();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadQuestions() async {
    try {
      final snapshot =
          await FirebaseFirestore.instance.collection('questions').get();

      final all = snapshot.docs.map((d) => Question.fromDoc(d)).toList();

      if (all.isEmpty) {
        setState(() {
          _loading = false;
          _error = 'No questions found in Firestore';
        });
        return;
      }

      all.shuffle(); // 打乱
      final selected = all.length > 10 ? all.sublist(0, 10) : all;

      setState(() {
        _questions = selected;
        _loading = false;
        _error = null;
      });

      _startTimer();
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'Error loading questions: $e';
      });
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _remainingSeconds = 60;

    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;

      setState(() {
        _remainingSeconds--;
      });

      if (_remainingSeconds <= 0) {
        t.cancel();
        _onTimeout();
      }
    });
  }

  Future<void> _onTimeout() async {
    // 超时直接 0 分
    _timer?.cancel();
    if (_questions.isEmpty) return;

    await _saveResult(score: 0, timeout: true);
    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ResultPage(
          score: 0,
          total: _questions.length,
          timeout: true,
        ),
      ),
    );
  }

  Future<void> _onNextOrSubmit() async {
    if (_currentIndex < _questions.length - 1) {
      // 不是最后一题 → 下一题
      setState(() {
        _currentIndex++;
      });
      return;
    }

    // 最后一题 → 计算分数 + 保存结果 + 跳结果页
    _timer?.cancel();
    final score = _calculateScore();
    await _saveResult(score: score, timeout: false);

    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ResultPage(
          score: score,
          total: _questions.length,
          timeout: false,
        ),
      ),
    );
  }

  int _calculateScore() {
    int score = 0;

    for (int i = 0; i < _questions.length; i++) {
      final q = _questions[i];
      final userAns = _answers[i];
      if (userAns == null) continue;

      final correct = q.correctAnswers.toSet();

      if (q.type == 'single' || q.type == 'tf') {
        if (userAns is int) {
          if (correct.length == 1 && userAns == correct.first) {
            score++;
          }
        }
      } else if (q.type == 'multiple') {
        if (userAns is Set<int>) {
          if (userAns.length == correct.length &&
              userAns.containsAll(correct)) {
            score++;
          }
        }
      }
    }

    return score;
  }

  Future<void> _saveResult({
    required int score,
    required bool timeout,
  }) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      await FirebaseFirestore.instance.collection('results').add({
        'userId': user.uid,
        'score': score,
        'total': _questions.length,
        'timeout': timeout,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      // 可以 print(e)，作业不要求就算了
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Quiz'),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Quiz'),
        ),
        body: Center(child: Text(_error!)),
      );
    }

    if (_questions.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Quiz'),
        ),
        body: const Center(child: Text('No questions')),
      );
    }

    final q = _questions[_currentIndex];

    return Scaffold(
      appBar: AppBar(
        title: Text('Question ${_currentIndex + 1}/${_questions.length}'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            child: Center(
              child: Text(
                '$_remainingSeconds s',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: _buildQuestionBody(q),
      ),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.all(16.0),
        child: ElevatedButton(
          onPressed: _onNextOrSubmit,
          child: Text(
            _currentIndex == _questions.length - 1 ? 'Submit' : 'Next',
          ),
        ),
      ),
    );
  }

  Widget _buildQuestionBody(Question q) {
    final index = _currentIndex;

    if (q.type == 'single' || q.type == 'tf') {
      // 单选 / 判断
      final int? selectedIndex = _answers[index] as int?;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            q.text,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView.builder(
              itemCount: q.options.length,
              itemBuilder: (context, i) {
                return RadioListTile<int>(
                  title: Text(q.options[i]),
                  value: i,
                  groupValue: selectedIndex,
                  onChanged: (value) {
                    setState(() {
                      _answers[index] = value;
                    });
                  },
                );
              },
            ),
          ),
        ],
      );
    } else if (q.type == 'multiple') {
      // 多选
      final Set<int> selected =
          (_answers[index] as Set<int>?) ?? <int>{};

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            q.text,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView.builder(
              itemCount: q.options.length,
              itemBuilder: (context, i) {
                final checked = selected.contains(i);
                return CheckboxListTile(
                  title: Text(q.options[i]),
                  value: checked,
                  onChanged: (value) {
                    setState(() {
                      final current =
                          (_answers[index] as Set<int>?) ?? <int>{};
                      final newSet = Set<int>.from(current);
                      if (value == true) {
                        newSet.add(i);
                      } else {
                        newSet.remove(i);
                      }
                      _answers[index] = newSet;
                    });
                  },
                );
              },
            ),
          ),
        ],
      );
    } else {
      // 未知类型
      return Center(
        child: Text('Unknown question type: ${q.type}'),
      );
    }
  }
}
