import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/auth_state.dart' show errMsg;
import '../learn/content_api.dart';
import '../learn/learn_content.dart';
import '../learn/learn_screens.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../patient/reminder_utils.dart' show kBlue, kBlueTint;

/// Articles, trusted sources and assessments, all loaded from the API.
class LearnTab extends StatefulWidget {
  const LearnTab({super.key});

  @override
  State<LearnTab> createState() => _LearnTabState();
}

class _LearnTabState extends State<LearnTab> {
  List<Article> _articles = [];
  List<LearnSource> _sources = [];
  List<Assessment> _assessments = [];
  bool _loading = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = contentApi(context);
    try {
      final r = await Future.wait<Object>([
        api.articles(),
        api.sources(),
        api.assessments(),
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

  void _retry() {
    setState(() {
      _loading = true;
      _err = null;
    });
    _load();
  }

  Future<void> _open(BuildContext context, String url) async {
    var ok = false;
    try {
      ok = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not open the link')));
    }
  }

  Widget _articleCard(Article a) => AppCard(
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => openArticle(context, a),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.title, style: AppText.body(19, FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  '${a.minutes} min read',
                  style: AppText.body(14, FontWeight.w500, AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: kBlueTint,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              'Read',
              style: AppText.body(15, FontWeight.w700, kBlue),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _sourcesCard() => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Trusted sources',
                style: AppText.body(19, FontWeight.w700),
              ),
            ),
            const Icon(Icons.open_in_new, size: 22, color: AppColors.text),
          ],
        ),
        for (final s in _sources) ...[
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => _open(context, s.url),
            child: Text(
              s.title,
              style: AppText.body(18, FontWeight.w500, AppColors.gold).copyWith(
                decoration: TextDecoration.underline,
                decorationColor: AppColors.gold,
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _assessmentCard(Assessment a) => InkWell(
    borderRadius: BorderRadius.circular(22),
    onTap: () => openAssessment(context, a),
    child: Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.gold, width: 1.4),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.title, style: AppText.body(19, FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  a.countLabel,
                  style: AppText.body(16, FontWeight.w500, AppColors.muted),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.text, size: 26),
        ],
      ),
    ),
  );

  List<Widget> _content() {
    if (_loading) {
      return const [
        Padding(
          padding: EdgeInsets.all(40),
          child: Center(
            child: CircularProgressIndicator(color: AppColors.gold),
          ),
        ),
      ];
    }
    if (_err != null) {
      return [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Could not load the learning content.',
                style: AppText.body(17, FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                _err!,
                style: AppText.body(15, FontWeight.w600, AppColors.error),
              ),
              TextButton(
                onPressed: _retry,
                child: Text(
                  'Try again',
                  style: AppText.body(16, FontWeight.w700, AppColors.gold),
                ),
              ),
            ],
          ),
        ),
      ];
    }
    final quizzes = _assessments.where((a) => a.questions.isNotEmpty);
    if (_articles.isEmpty && _sources.isEmpty && quizzes.isEmpty) {
      return [
        AppCard(
          child: Text(
            'Nothing here yet. Check back soon.',
            style: AppText.body(17, FontWeight.w500, AppColors.muted),
          ),
        ),
      ];
    }
    return [
      for (final a in _articles) ...[
        _articleCard(a),
        const SizedBox(height: 12),
      ],
      if (_sources.isNotEmpty) ...[_sourcesCard(), const SizedBox(height: 12)],
      for (final a in quizzes) ...[
        _assessmentCard(a),
        const SizedBox(height: 12),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    color: AppColors.gold,
    backgroundColor: AppColors.surface,
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        Text('Learn', style: AppText.heading(32)),
        const SizedBox(height: 16),
        ..._content(),
      ],
    ),
  );
}
