import 'package:flutter/material.dart';
import '../core/auth_state.dart';
import '../core/usage.dart';
import '../explorer/learn_tab.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/rating_scale.dart';
import 'content_api.dart';
import 'learn_content.dart';

/// Opens the full Learn page (articles, sources, quiz) from anywhere, e.g. the patient Profile.
void openLearn(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(
          backgroundColor: AppColors.bg,
          elevation: 0,
          scrolledUnderElevation: 0,
          leading: IconButton(
            icon: const Icon(
              Icons.chevron_left,
              color: AppColors.muted,
              size: 30,
            ),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: const SafeArea(child: LearnTab()),
      ),
    ),
  );
}

void openArticle(BuildContext context, Article a) {
  Usage.log(context, 'learning_open', item: a.slug);
  Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => ArticleScreen(article: a)));
}

void openAssessment(BuildContext context, Assessment a) {
  Usage.log(context, 'learning_open', item: a.slug);
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => AssessmentScreen(assessment: a)),
  );
}

// ---------------------------------------------------------------------------
// Article reader

class ArticleScreen extends StatelessWidget {
  const ArticleScreen({super.key, required this.article});
  final Article article;

  @override
  Widget build(BuildContext context) => AuthScaffold(
    title: article.title,
    subtitle: '${article.minutes} min read',
    backTo: '/welcome',
    onBack: () => Navigator.of(context).pop(),
    children: [for (final b in article.blocks) _BlockView(b)],
  );
}

class _BlockView extends StatelessWidget {
  const _BlockView(this.block);
  final Block block;

  @override
  Widget build(BuildContext context) {
    switch (block.type) {
      case BlockType.heading:
        return Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 8),
          child: Text(block.text, style: AppText.heading(22)),
        );
      case BlockType.paragraph:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            block.text,
            style: AppText.body(17, FontWeight.w500).copyWith(height: 1.5),
          ),
        );
      case BlockType.bullets:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in block.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: AppColors.gold,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          item,
                          style: AppText.body(
                            17,
                            FontWeight.w500,
                          ).copyWith(height: 1.45),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      case BlockType.note:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.amberTint,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              block.text,
              style: AppText.body(15, FontWeight.w600, AppColors.gold),
            ),
          ),
        );
    }
  }
}

// ---------------------------------------------------------------------------
// Assessment: rating questions loaded from the API, saved with the date and time by the API.

class AssessmentScreen extends StatefulWidget {
  const AssessmentScreen({super.key, required this.assessment});
  final Assessment assessment;

  @override
  State<AssessmentScreen> createState() => _AssessmentScreenState();
}

class _AssessmentScreenState extends State<AssessmentScreen> {
  final Map<String, int> _answers = {};
  bool _busy = false;
  bool _done = false;
  String? _err;

  List<AssessmentQuestion> get _questions => widget.assessment.questions;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      await contentApi(context).submit(widget.assessment.id, _answers);
      if (mounted) setState(() => _done = true);
    } catch (e) {
      if (mounted) setState(() => _err = errMsg(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    void back() => Navigator.of(context).pop();
    if (_done) {
      return AuthScaffold(
        title: 'Thank you',
        subtitle: 'Your answers were saved.',
        onBack: back,
        children: [
          const SizedBox(height: 8),
          PrimaryButton('Done', onPressed: back),
        ],
      );
    }

    final a = widget.assessment;
    final ready =
        _questions.isNotEmpty &&
        _questions.every((q) => _answers[q.id] != null);
    return AuthScaffold(
      title: a.title,
      subtitle: a.description.isEmpty ? null : a.description,
      onBack: back,
      children: [
        if (_questions.isEmpty)
          Text(
            'There are no questions here yet. Please check back later.',
            style: AppText.body(16, FontWeight.w500, AppColors.muted),
          ),
        for (final q in _questions) ...[
          RatingScale(
            question: q.prompt,
            min: q.scaleMin,
            max: q.scaleMax,
            lowLabel: q.lowLabel,
            highLabel: q.highLabel,
            value: _answers[q.id],
            onChanged: (v) => setState(() => _answers[q.id] = v),
          ),
          const SizedBox(height: 26),
        ],
        if (_questions.isNotEmpty) ...[
          Text(
            'Your answers are saved with today\'s date and time.',
            style: AppText.body(14, FontWeight.w500, AppColors.muted),
          ),
          if (_err != null) ...[
            const SizedBox(height: 10),
            Text(
              _err!,
              style: AppText.body(15, FontWeight.w600, AppColors.error),
            ),
          ],
          const SizedBox(height: 18),
          Opacity(
            opacity: ready ? 1 : 0.45,
            child: PrimaryButton(
              'Submit',
              busy: _busy,
              onPressed: ready && !_busy ? _submit : null,
            ),
          ),
        ],
      ],
    );
  }
}
