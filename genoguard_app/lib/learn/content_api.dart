import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import '../core/auth_state.dart';
import 'learn_content.dart';

ContentApi contentApi(BuildContext context) =>
    ContentApi(context.read<AuthState>().api.dio);

/// Articles, trusted sources and assessments. Everyone signed in can read; the create, update and
/// delete calls are admin-only on the server.
class ContentApi {
  ContentApi(this.dio);
  final Dio dio;

  static Map<String, dynamic> _map(Object? o) =>
      Map<String, dynamic>.from(o as Map);
  static List<Map<String, dynamic>> _list(Object? o) =>
      ((o as List?) ?? const []).map(_map).toList();
  static Map<String, dynamic>? _all(bool all) => all ? {'all': 'true'} : null;

  // ---- Reading ----

  /// [all] (admins only) also returns unpublished items.
  Future<List<Article>> articles({bool all = false}) async {
    final r = await dio.get('/content/articles', queryParameters: _all(all));
    return _list(r.data['articles']).map(Article.fromJson).toList();
  }

  Future<List<LearnSource>> sources() async {
    final r = await dio.get('/content/sources');
    return _list(r.data['sources']).map(LearnSource.fromJson).toList();
  }

  Future<List<Assessment>> assessments({bool all = false}) async {
    final r = await dio.get('/assessments', queryParameters: _all(all));
    return _list(r.data['assessments']).map(Assessment.fromJson).toList();
  }

  /// [answers] maps question id to the chosen rating.
  Future<void> submit(String assessmentId, Map<String, int> answers) =>
      dio.post(
        '/assessments/$assessmentId/submit',
        data: {
          'answers': [
            for (final e in answers.entries)
              {'question_id': e.key, 'value': e.value},
          ],
        },
      );

  // ---- Admin: articles ----

  Future<Article> createArticle(Map<String, dynamic> data) async =>
      Article.fromJson(
        _map((await dio.post('/content/articles', data: data)).data['article']),
      );

  Future<Article> updateArticle(String id, Map<String, dynamic> data) async =>
      Article.fromJson(
        _map(
          (await dio.patch(
            '/content/articles/$id',
            data: data,
          )).data['article'],
        ),
      );

  Future<void> deleteArticle(String id) => dio.delete('/content/articles/$id');

  // ---- Admin: sources ----

  Future<LearnSource> createSource(Map<String, dynamic> data) async =>
      LearnSource.fromJson(
        _map((await dio.post('/content/sources', data: data)).data['source']),
      );

  Future<LearnSource> updateSource(
    String id,
    Map<String, dynamic> data,
  ) async => LearnSource.fromJson(
    _map((await dio.patch('/content/sources/$id', data: data)).data['source']),
  );

  Future<void> deleteSource(String id) => dio.delete('/content/sources/$id');

  // ---- Admin: assessments and questions ----

  Future<Assessment> createAssessment(Map<String, dynamic> data) async =>
      Assessment.fromJson(
        _map((await dio.post('/assessments', data: data)).data['assessment']),
      );

  Future<Assessment> updateAssessment(
    String id,
    Map<String, dynamic> data,
  ) async => Assessment.fromJson(
    _map((await dio.patch('/assessments/$id', data: data)).data['assessment']),
  );

  Future<void> deleteAssessment(String id) => dio.delete('/assessments/$id');

  Future<AssessmentQuestion> createQuestion(
    String assessmentId,
    Map<String, dynamic> data,
  ) async => AssessmentQuestion.fromJson(
    _map(
      (await dio.post(
        '/assessments/$assessmentId/questions',
        data: data,
      )).data['question'],
    ),
  );

  Future<AssessmentQuestion> updateQuestion(
    String id,
    Map<String, dynamic> data,
  ) async => AssessmentQuestion.fromJson(
    _map(
      (await dio.patch(
        '/assessments/questions/$id',
        data: data,
      )).data['question'],
    ),
  );

  Future<void> deleteQuestion(String id) =>
      dio.delete('/assessments/questions/$id');
}
