import 'package:flutter/material.dart';
import '../community/community_screens.dart' show confirmDialog, snack;
import '../core/auth_state.dart' show errMsg;
import '../learn/content_api.dart';
import '../learn/learn_content.dart';
import '../patient/pill_tabs.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'content_editors.dart';

/// Admin editor for what people see in Learn: articles, trusted sources and assessments.
class ContentTab extends StatefulWidget {
  const ContentTab({super.key});
  @override
  State<ContentTab> createState() => _ContentTabState();
}

class _ContentTabState extends State<ContentTab> {
  int _section = 0;
  List<Article> _articles = [];
  List<LearnSource> _sources = [];
  List<Assessment> _assessments = [];
  bool _loading = true;
  String? _err;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = contentApi(context);
    try {
      final r = await Future.wait<Object>([
        api.articles(all: true),
        api.sources(),
        api.assessments(all: true),
      ]);
      if (!mounted) return;
      setState(() {
        _articles = r[0] as List<Article>;
        _sources = r[1] as List<LearnSource>;
        _assessments = r[2] as List<Assessment>;
        _err = null;
      });
    } catch (e) {
      if (mounted) setState(() => _err = errMsg(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Opens an editor page and reloads when it saved something.
  Future<void> _edit(Widget page, String done) async {
    final saved = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => page));
    if (saved == true && mounted) {
      snack(context, done);
      await _load();
    }
  }

  Future<void> _delete({
    required String id,
    required String title,
    required String message,
    required Future<void> Function(ContentApi api) run,
    required String done,
  }) async {
    final ok = await confirmDialog(
      context,
      title: title,
      message: message,
      action: 'Delete',
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(id));
    try {
      await run(contentApi(context));
      if (!mounted) return;
      snack(context, done);
      await _load();
    } catch (e) {
      if (mounted) snack(context, errMsg(e));
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  // ---- Small pieces ----

  Widget _chip(String text, Color color, Color tint) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: tint,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(text, style: AppText.body(12, FontWeight.w700, color)),
  );

  Widget _draftChip(bool published) => published
      ? _chip('published', AppColors.green, AppColors.greenTint)
      : _chip('draft', AppColors.gold, AppColors.amberTint);

  Widget _meta(String text) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Text(
      text,
      style: AppText.body(14, FontWeight.w500, AppColors.muted),
      overflow: TextOverflow.ellipsis,
    ),
  );

  Widget _actions(String id, VoidCallback onEdit, VoidCallback onDelete) {
    final busy = _busy.contains(id);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Expanded(
            child: SecondaryButton('Edit', onPressed: busy ? null : onEdit),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SecondaryButton(
              'Delete',
              color: AppColors.error,
              onPressed: busy ? null : onDelete,
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty(String text) => AppCard(
    child: Text(
      text,
      style: AppText.body(16, FontWeight.w500, AppColors.muted),
    ),
  );

  // ---- Sections ----

  List<Widget> _articleSection() => [
    PrimaryButton(
      'New article',
      onPressed: () => _edit(const ArticleEditor(), 'Article saved'),
    ),
    const SizedBox(height: 14),
    if (_articles.isEmpty) _empty('No articles yet.'),
    for (final a in _articles)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      a.title,
                      style: AppText.body(17, FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _draftChip(a.published),
                ],
              ),
              _meta('${a.slug} · ${a.minutes} min read'),
              _actions(
                a.id,
                () => _edit(ArticleEditor(article: a), 'Article saved'),
                () => _delete(
                  id: a.id,
                  title: 'Delete this article?',
                  message:
                      '"${a.title}" will be removed from Learn. To hide it for now, edit it and switch it to draft instead.',
                  run: (api) => api.deleteArticle(a.id),
                  done: 'Article deleted',
                ),
              ),
            ],
          ),
        ),
      ),
  ];

  List<Widget> _sourceSection() => [
    PrimaryButton(
      'New source',
      onPressed: () => _edit(const SourceEditor(), 'Source saved'),
    ),
    const SizedBox(height: 14),
    if (_sources.isEmpty) _empty('No trusted sources yet.'),
    for (final s in _sources)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.title, style: AppText.body(17, FontWeight.w700)),
              _meta(s.url),
              _actions(
                s.id,
                () => _edit(SourceEditor(source: s), 'Source saved'),
                () => _delete(
                  id: s.id,
                  title: 'Delete this source?',
                  message: '"${s.title}" will be removed from Learn.',
                  run: (api) => api.deleteSource(s.id),
                  done: 'Source deleted',
                ),
              ),
            ],
          ),
        ),
      ),
  ];

  Widget _questionRow(Assessment a, AssessmentQuestion q, int n) {
    final busy = _busy.contains(q.id);
    final labels = [q.lowLabel, q.highLabel].where((s) => s.isNotEmpty);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$n. ${q.prompt}',
                  style: AppText.body(15, FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    'Scale ${q.scaleMin} to ${q.scaleMax}',
                    if (labels.isNotEmpty) labels.join(' / '),
                    q.key,
                  ].join(' · '),
                  style: AppText.body(13, FontWeight.w500, AppColors.muted),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Edit question',
            icon: const Icon(Icons.edit_outlined, color: AppColors.gold),
            onPressed: busy
                ? null
                : () => _edit(
                    QuestionEditor(assessmentId: a.id, question: q),
                    'Question saved',
                  ),
          ),
          IconButton(
            tooltip: 'Delete question',
            icon: const Icon(Icons.delete_outline, color: AppColors.error),
            onPressed: busy
                ? null
                : () => _delete(
                    id: q.id,
                    title: 'Delete this question?',
                    message:
                        'It will no longer be asked. Answers people already gave are kept in the export.',
                    run: (api) => api.deleteQuestion(q.id),
                    done: 'Question deleted',
                  ),
          ),
        ],
      ),
    );
  }

  List<Widget> _assessmentSection() => [
    PrimaryButton(
      'New assessment',
      onPressed: () => _edit(const AssessmentEditor(), 'Assessment saved'),
    ),
    const SizedBox(height: 14),
    if (_assessments.isEmpty) _empty('No assessments yet.'),
    for (final a in _assessments)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      a.title,
                      style: AppText.body(17, FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _draftChip(a.published),
                ],
              ),
              _meta(
                '${a.slug} · ${a.questions.length} question${a.questions.length == 1 ? '' : 's'}',
              ),
              if (a.published && a.questions.isEmpty)
                _meta('Hidden from Learn until it has a question.'),
              for (var i = 0; i < a.questions.length; i++)
                _questionRow(a, a.questions[i], i + 1),
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: () =>
                    _edit(QuestionEditor(assessmentId: a.id), 'Question added'),
                icon: const Icon(Icons.add, color: AppColors.gold),
                label: Text(
                  'Add question',
                  style: AppText.body(16, FontWeight.w700, AppColors.gold),
                ),
              ),
              _actions(
                a.id,
                () =>
                    _edit(AssessmentEditor(assessment: a), 'Assessment saved'),
                () => _delete(
                  id: a.id,
                  title: 'Delete this assessment?',
                  message:
                      '"${a.title}" and its questions will be removed. If people have already answered it, it cannot be deleted; switch it to draft instead.',
                  run: (api) => api.deleteAssessment(a.id),
                  done: 'Assessment deleted',
                ),
              ),
            ],
          ),
        ),
      ),
  ];

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    color: AppColors.gold,
    backgroundColor: AppColors.surface,
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      children: [
        PillTabs(
          labels: const ['Articles', 'Sources', 'Assessments'],
          selected: _section,
          onChanged: (i) => setState(() => _section = i),
        ),
        const SizedBox(height: 16),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(30),
            child: Center(
              child: CircularProgressIndicator(color: AppColors.gold),
            ),
          )
        else if (_err != null)
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _err!,
                  style: AppText.body(15, FontWeight.w600, AppColors.error),
                ),
                TextButton(
                  onPressed: () {
                    setState(() => _loading = true);
                    _load();
                  },
                  child: Text(
                    'Try again',
                    style: AppText.body(16, FontWeight.w700, AppColors.gold),
                  ),
                ),
              ],
            ),
          )
        else
          ...switch (_section) {
            0 => _articleSection(),
            1 => _sourceSection(),
            _ => _assessmentSection(),
          },
      ],
    ),
  );
}
