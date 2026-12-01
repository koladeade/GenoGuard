import 'package:flutter/material.dart';
import '../core/auth_state.dart' show errMsg;
import '../learn/content_api.dart';
import '../learn/learn_content.dart';
import '../learn/learn_screens.dart' show ArticleScreen;
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/rating_scale.dart';

/// Form pages for the admin Content tab. Each one pops `true` after a successful save.

final _slugPattern = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');

String? _required(String? v, String message) =>
    (v == null || v.trim().isEmpty) ? message : null;

String? _slugError(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Add a short name';
  if (!_slugPattern.hasMatch(s)) {
    return 'Use lowercase letters, numbers and single dashes, e.g. pain-crisis';
  }
  return null;
}

/// Shared layout: back button, title, the form fields, an error line and a Save button.
class _EditorPage extends StatelessWidget {
  const _EditorPage({
    required this.title,
    required this.formKey,
    required this.fields,
    required this.busy,
    required this.error,
    required this.onSave,
    this.subtitle,
    this.extra = const [],
  });

  final String title;
  final String? subtitle;
  final GlobalKey<FormState> formKey;
  final List<Widget> fields;
  final bool busy;
  final String? error;
  final VoidCallback onSave;
  final List<Widget> extra;

  @override
  Widget build(BuildContext context) => AuthScaffold(
    title: title,
    subtitle: subtitle,
    onBack: () => Navigator.of(context).pop(),
    children: [
      Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: fields,
        ),
      ),
      ErrorText(error),
      const SizedBox(height: 20),
      PrimaryButton('Save', busy: busy, onPressed: busy ? null : onSave),
      ...extra,
    ],
  );
}

class _PublishedSwitch extends StatelessWidget {
  const _PublishedSwitch({
    required this.value,
    required this.onChanged,
    required this.help,
  });
  final bool value;
  final ValueChanged<bool> onChanged;
  final String help;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value ? 'Published' : 'Draft',
                style: AppText.body(17, FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                help,
                style: AppText.body(14, FontWeight.w500, AppColors.muted),
              ),
            ],
          ),
        ),
        Switch(
          value: value,
          onChanged: onChanged,
          activeThumbColor: Colors.white,
          activeTrackColor: AppColors.green,
          inactiveThumbColor: Colors.white,
          inactiveTrackColor: AppColors.surfaceAlt,
          trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
        ),
      ],
    ),
  );
}

const _gap = SizedBox(height: 16);

/// Fills [slug] from [title] while creating, until the admin edits the short name themselves.
void _autoSlug(TextEditingController title, TextEditingController slug) {
  var last = slugify(title.text);
  title.addListener(() {
    final next = slugify(title.text);
    if (slug.text.isEmpty || slug.text == last) slug.text = next;
    last = next;
  });
}

// ---------------------------------------------------------------------------
// Article

class ArticleEditor extends StatefulWidget {
  const ArticleEditor({super.key, this.article});
  final Article? article;

  @override
  State<ArticleEditor> createState() => _ArticleEditorState();
}

class _ArticleEditorState extends State<ArticleEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.article?.title);
  late final _slug = TextEditingController(text: widget.article?.slug);
  late final _minutes = TextEditingController(
    text: '${widget.article?.minutes ?? 3}',
  );
  late final _body = TextEditingController(text: widget.article?.body);
  late bool _published = widget.article?.published ?? true;
  bool _busy = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    if (widget.article == null) _autoSlug(_title, _slug);
  }

  @override
  void dispose() {
    for (final c in [_title, _slug, _minutes, _body]) {
      c.dispose();
    }
    super.dispose();
  }

  Article _draft() => Article(
    id: widget.article?.id ?? '',
    slug: _slug.text.trim(),
    title: _title.text.trim(),
    minutes: int.tryParse(_minutes.text.trim()) ?? 1,
    body: _body.text,
    published: _published,
  );

  void _preview() => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => ArticleScreen(article: _draft())),
  );

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    final d = _draft();
    final data = {
      'title': d.title,
      'slug': d.slug,
      'minutes': d.minutes,
      'body': d.body,
      'published': d.published,
    };
    try {
      final api = contentApi(context);
      if (widget.article == null) {
        await api.createArticle(data);
      } else {
        await api.updateArticle(widget.article!.id, data);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _err = errMsg(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _EditorPage(
    title: widget.article == null ? 'New article' : 'Edit article',
    formKey: _form,
    busy: _busy,
    error: _err,
    onSave: _save,
    fields: [
      AppTextField(
        label: 'Title',
        controller: _title,
        maxLength: 120,
        validator: (v) => _required(v, 'Add a title'),
      ),
      _gap,
      AppTextField(
        label: 'Short name',
        controller: _slug,
        maxLength: 60,
        helper:
            'Used in usage logs. Changing it later splits the counts for this article.',
        validator: _slugError,
      ),
      _gap,
      AppTextField(
        label: 'Reading time (minutes)',
        controller: _minutes,
        keyboardType: TextInputType.number,
        validator: (v) {
          final n = int.tryParse((v ?? '').trim());
          return n == null || n < 1 || n > 60 ? 'Enter 1 to 60' : null;
        },
      ),
      _gap,
      AppTextField(
        label: 'Text',
        controller: _body,
        minLines: 10,
        maxLines: 24,
        maxLength: 8000,
        keyboardType: TextInputType.multiline,
        helper:
            'Leave a blank line between paragraphs.\n'
            '## Heading\n- Bullet point (one per line)\n> Note in a highlighted box',
      ),
      _PublishedSwitch(
        value: _published,
        onChanged: (v) => setState(() => _published = v),
        help: 'Only published articles appear in Learn.',
      ),
    ],
    extra: [
      const SizedBox(height: 12),
      SecondaryButton('Preview', onPressed: _preview),
    ],
  );
}

// ---------------------------------------------------------------------------
// Trusted source

class SourceEditor extends StatefulWidget {
  const SourceEditor({super.key, this.source});
  final LearnSource? source;

  @override
  State<SourceEditor> createState() => _SourceEditorState();
}

class _SourceEditorState extends State<SourceEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.source?.title);
  late final _url = TextEditingController(text: widget.source?.url);
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _title.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    final data = {'title': _title.text.trim(), 'url': _url.text.trim()};
    try {
      final api = contentApi(context);
      if (widget.source == null) {
        await api.createSource(data);
      } else {
        await api.updateSource(widget.source!.id, data);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _err = errMsg(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _EditorPage(
    title: widget.source == null ? 'New source' : 'Edit source',
    formKey: _form,
    busy: _busy,
    error: _err,
    onSave: _save,
    fields: [
      AppTextField(
        label: 'Title',
        controller: _title,
        maxLength: 120,
        hint: 'e.g. WHO fact sheet on sickle cell disease',
        validator: (v) => _required(v, 'Add a title'),
      ),
      _gap,
      AppTextField(
        label: 'Link',
        controller: _url,
        maxLength: 500,
        keyboardType: TextInputType.url,
        hint: 'https://',
        validator: (v) {
          final u = Uri.tryParse((v ?? '').trim());
          final ok =
              u != null &&
              (u.scheme == 'https' || u.scheme == 'http') &&
              u.host.isNotEmpty;
          return ok ? null : 'Enter a full web address starting with https://';
        },
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Assessment details

class AssessmentEditor extends StatefulWidget {
  const AssessmentEditor({super.key, this.assessment});
  final Assessment? assessment;

  @override
  State<AssessmentEditor> createState() => _AssessmentEditorState();
}

class _AssessmentEditorState extends State<AssessmentEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.assessment?.title);
  late final _slug = TextEditingController(text: widget.assessment?.slug);
  late final _desc = TextEditingController(
    text: widget.assessment?.description,
  );
  // New assessments start as drafts so they can be filled with questions first.
  late bool _published = widget.assessment?.published ?? false;
  bool _busy = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    if (widget.assessment == null) _autoSlug(_title, _slug);
  }

  @override
  void dispose() {
    _title.dispose();
    _slug.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    final data = {
      'title': _title.text.trim(),
      'slug': _slug.text.trim(),
      'description': _desc.text.trim(),
      'published': _published,
    };
    try {
      final api = contentApi(context);
      if (widget.assessment == null) {
        await api.createAssessment(data);
      } else {
        await api.updateAssessment(widget.assessment!.id, data);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _err = errMsg(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _EditorPage(
    title: widget.assessment == null ? 'New assessment' : 'Edit assessment',
    subtitle: widget.assessment == null ? 'Add questions after saving.' : null,
    formKey: _form,
    busy: _busy,
    error: _err,
    onSave: _save,
    fields: [
      AppTextField(
        label: 'Title',
        controller: _title,
        maxLength: 120,
        validator: (v) => _required(v, 'Add a title'),
      ),
      _gap,
      AppTextField(
        label: 'Short name',
        controller: _slug,
        maxLength: 60,
        helper: 'Used in usage logs and exports.',
        validator: _slugError,
      ),
      _gap,
      AppTextField(
        label: 'Introduction (optional)',
        controller: _desc,
        maxLength: 500,
        minLines: 2,
        maxLines: 5,
        hint: 'e.g. Two quick questions. There are no wrong answers.',
      ),
      _PublishedSwitch(
        value: _published,
        onChanged: (v) => setState(() => _published = v),
        help: 'Published assessments with questions appear in Learn.',
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Rating question

class QuestionEditor extends StatefulWidget {
  const QuestionEditor({super.key, required this.assessmentId, this.question});
  final String assessmentId;
  final AssessmentQuestion? question;

  @override
  State<QuestionEditor> createState() => _QuestionEditorState();
}

class _QuestionEditorState extends State<QuestionEditor> {
  final _form = GlobalKey<FormState>();
  late final _prompt = TextEditingController(text: widget.question?.prompt);
  late final _low = TextEditingController(text: widget.question?.lowLabel);
  late final _high = TextEditingController(text: widget.question?.highLabel);
  late final _key = TextEditingController(text: widget.question?.key);
  late int _min = widget.question?.scaleMin ?? 1;
  late int _max = widget.question?.scaleMax ?? 5;
  int? _tryValue;
  bool _busy = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    for (final c in [_prompt, _low, _high]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_prompt, _low, _high, _key]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_max <= _min) {
      setState(() => _err = 'The highest rating must be above the lowest.');
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
    });
    final key = _key.text.trim();
    final data = {
      'prompt': _prompt.text.trim(),
      'low_label': _low.text.trim(),
      'high_label': _high.text.trim(),
      'scale_min': _min,
      'scale_max': _max,
      if (key.isNotEmpty) 'key': key,
    };
    try {
      final api = contentApi(context);
      if (widget.question == null) {
        await api.createQuestion(widget.assessmentId, data);
      } else {
        await api.updateQuestion(widget.question!.id, data);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _err = errMsg(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _scalePicker(String label, int value, ValueChanged<int> onChanged) =>
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FieldLabel(label),
            DropdownButtonFormField<int>(
              initialValue: value,
              dropdownColor: AppColors.surface,
              style: AppText.body(16),
              icon: const Icon(
                Icons.keyboard_arrow_down,
                color: AppColors.muted,
              ),
              items: [
                for (var i = 0; i <= 10; i++)
                  DropdownMenuItem(value: i, child: Text('$i')),
              ],
              onChanged: (v) {
                if (v != null) onChanged(v);
              },
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final validScale = _max > _min;
    return _EditorPage(
      title: widget.question == null ? 'New question' : 'Edit question',
      subtitle: widget.question == null
          ? null
          : 'Once people have answered, the scale and export name are locked so results stay comparable.',
      formKey: _form,
      busy: _busy,
      error: _err,
      onSave: _save,
      fields: [
        AppTextField(
          label: 'Question',
          controller: _prompt,
          maxLength: 500,
          minLines: 2,
          maxLines: 6,
          validator: (v) => _required(v, 'Add the question'),
        ),
        _gap,
        Row(
          children: [
            _scalePicker('Lowest rating', _min, (v) {
              setState(() {
                _min = v;
                _tryValue = null;
              });
            }),
            const SizedBox(width: 12),
            _scalePicker('Highest rating', _max, (v) {
              setState(() {
                _max = v;
                _tryValue = null;
              });
            }),
          ],
        ),
        _gap,
        AppTextField(
          label: 'Label for the lowest rating (optional)',
          controller: _low,
          maxLength: 40,
          hint: 'e.g. Not at all likely',
        ),
        _gap,
        AppTextField(
          label: 'Label for the highest rating (optional)',
          controller: _high,
          maxLength: 40,
          hint: 'e.g. Very likely',
        ),
        _gap,
        AppTextField(
          label: 'Export name (optional)',
          controller: _key,
          maxLength: 40,
          helper:
              'The column name in exports. Left empty, one is made for you.',
          validator: (v) => (v ?? '').trim().isEmpty ? null : _slugError(v),
        ),
        const SizedBox(height: 24),
        Text(
          'Preview',
          style: AppText.body(15, FontWeight.w700, AppColors.muted),
        ),
        const SizedBox(height: 10),
        if (validScale)
          RatingScale(
            question: _prompt.text.trim().isEmpty
                ? 'Your question'
                : _prompt.text.trim(),
            min: _min,
            max: _max,
            lowLabel: _low.text.trim(),
            highLabel: _high.text.trim(),
            value: _tryValue,
            onChanged: (v) => setState(() => _tryValue = v),
          )
        else
          Text(
            'The highest rating must be above the lowest.',
            style: AppText.body(15, FontWeight.w600, AppColors.error),
          ),
      ],
    );
  }
}
