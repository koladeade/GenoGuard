/// Learn content models. Articles, sources and assessments come from the API (admins edit them in the
/// Content tab), so nothing here is hard-coded.
library;

enum BlockType { heading, paragraph, bullets, note }

class Block {
  const Block.heading(this.text) : type = BlockType.heading, items = const [];
  const Block.paragraph(this.text)
    : type = BlockType.paragraph,
      items = const [];
  const Block.note(this.text) : type = BlockType.note, items = const [];
  const Block.bullets(this.items) : type = BlockType.bullets, text = '';

  final BlockType type;
  final String text;
  final List<String> items;
}

/// Turns an article body into blocks. The body uses a small markdown subset:
///   `## Heading`, `- bullet` (one per line), `> note`, and anything else is a paragraph.
/// Blank lines separate blocks; lines of one paragraph or note are joined with spaces.
List<Block> parseBlocks(String body) {
  final blocks = <Block>[];
  final para = <String>[];
  final note = <String>[];
  final bullets = <String>[];

  void flush() {
    if (para.isNotEmpty) blocks.add(Block.paragraph(para.join(' ')));
    if (note.isNotEmpty) blocks.add(Block.note(note.join(' ')));
    if (bullets.isNotEmpty) blocks.add(Block.bullets(List.of(bullets)));
    para.clear();
    note.clear();
    bullets.clear();
  }

  for (final raw in body.replaceAll('\r\n', '\n').split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) {
      flush();
    } else if (RegExp(r'^#{1,6}\s+').hasMatch(line)) {
      flush();
      blocks.add(Block.heading(line.replaceFirst(RegExp(r'^#{1,6}\s+'), '')));
    } else if (RegExp(r'^[-*]\s+').hasMatch(line)) {
      if (para.isNotEmpty || note.isNotEmpty) flush();
      bullets.add(line.replaceFirst(RegExp(r'^[-*]\s+'), ''));
    } else if (line.startsWith('>')) {
      if (para.isNotEmpty || bullets.isNotEmpty) flush();
      note.add(line.substring(1).trim());
    } else if (bullets.isNotEmpty && raw.startsWith(RegExp(r'\s'))) {
      // An indented line continues the bullet above it.
      bullets[bullets.length - 1] = '${bullets.last} $line';
    } else {
      if (note.isNotEmpty || bullets.isNotEmpty) flush();
      para.add(line);
    }
  }
  flush();
  return blocks;
}

class Article {
  Article({
    required this.id,
    required this.slug,
    required this.title,
    required this.minutes,
    required this.body,
    this.published = true,
    this.sortOrder = 0,
  });

  final String id;
  final String slug;
  final String title;
  final int minutes;
  final String body;
  final bool published;
  final int sortOrder;

  late final List<Block> blocks = parseBlocks(body);

  factory Article.fromJson(Map<String, dynamic> j) => Article(
    id: j['id'] as String,
    slug: j['slug'] as String,
    title: j['title'] as String,
    minutes: (j['minutes'] as num).toInt(),
    body: (j['body'] as String?) ?? '',
    published: j['published'] != false,
    sortOrder: (j['sort_order'] as num?)?.toInt() ?? 0,
  );
}

class LearnSource {
  LearnSource({
    required this.id,
    required this.title,
    required this.url,
    this.sortOrder = 0,
  });

  final String id;
  final String title;
  final String url;
  final int sortOrder;

  factory LearnSource.fromJson(Map<String, dynamic> j) => LearnSource(
    id: j['id'] as String,
    title: j['title'] as String,
    url: j['url'] as String,
    sortOrder: (j['sort_order'] as num?)?.toInt() ?? 0,
  );
}

class AssessmentQuestion {
  AssessmentQuestion({
    required this.id,
    required this.key,
    required this.prompt,
    required this.scaleMin,
    required this.scaleMax,
    this.lowLabel = '',
    this.highLabel = '',
    this.sortOrder = 0,
  });

  final String id;
  final String key;
  final String prompt;
  final int scaleMin;
  final int scaleMax;
  final String lowLabel;
  final String highLabel;
  final int sortOrder;

  factory AssessmentQuestion.fromJson(Map<String, dynamic> j) =>
      AssessmentQuestion(
        id: j['id'] as String,
        key: j['key'] as String,
        prompt: j['prompt'] as String,
        scaleMin: (j['scale_min'] as num).toInt(),
        scaleMax: (j['scale_max'] as num).toInt(),
        lowLabel: (j['low_label'] as String?) ?? '',
        highLabel: (j['high_label'] as String?) ?? '',
        sortOrder: (j['sort_order'] as num?)?.toInt() ?? 0,
      );
}

class Assessment {
  Assessment({
    required this.id,
    required this.slug,
    required this.title,
    this.description = '',
    this.published = true,
    this.sortOrder = 0,
    this.questions = const [],
  });

  final String id;
  final String slug;
  final String title;
  final String description;
  final bool published;
  final int sortOrder;
  final List<AssessmentQuestion> questions;

  /// "Two quick questions", "5 quick questions".
  String get countLabel {
    const words = ['No', 'One', 'Two', 'Three', 'Four', 'Five'];
    final n = questions.length;
    final w = n < words.length ? words[n] : '$n';
    return n == 1 ? '$w quick question' : '$w quick questions';
  }

  factory Assessment.fromJson(Map<String, dynamic> j) => Assessment(
    id: j['id'] as String,
    slug: j['slug'] as String,
    title: j['title'] as String,
    description: (j['description'] as String?) ?? '',
    published: j['published'] != false,
    sortOrder: (j['sort_order'] as num?)?.toInt() ?? 0,
    questions: ((j['questions'] as List?) ?? const [])
        .map(
          (e) =>
              AssessmentQuestion.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList(),
  );
}

/// Turns a title into a short name for URLs and usage logs: "Why test?" -> "why-test".
String slugify(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '')
    .replaceAll(RegExp(r'-{2,}'), '-');
