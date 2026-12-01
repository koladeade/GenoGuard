import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:genoguard_app/learn/learn_content.dart';

String shape(List<Block> blocks) => blocks
    .map(
      (b) => switch (b.type) {
        BlockType.heading => 'h',
        BlockType.paragraph => 'p',
        BlockType.note => 'n',
        BlockType.bullets => 'b${b.items.length}',
      },
    )
    .join(',');

void main() {
  group('parseBlocks (article markdown)', () {
    test('headings, paragraphs, bullets and notes', () {
      final b = parseBlocks(
        'Intro line one\nline two.\n\n## Heading\n\n- one\n- two\n\n> Careful\n> now',
      );
      expect(shape(b), 'p,h,b2,n');
      expect(b[0].text, 'Intro line one line two.');
      expect(b[1].text, 'Heading');
      expect(b[2].items, ['one', 'two']);
      expect(b[3].text, 'Careful now');
    });

    test('blocks can follow each other without blank lines', () {
      final b = parseBlocks('## Title\nText\n- a\n* b\nMore text\n> note');
      expect(shape(b), 'h,p,b2,p,n');
    });

    test('an indented line continues the bullet above it', () {
      final b = parseBlocks('- first part\n  second part\n- next');
      expect(b.single.items, ['first part second part', 'next']);
    });

    test('Windows line endings, extra blank lines and empty text', () {
      expect(shape(parseBlocks('a\r\n\r\n\r\n\r\nb')), 'p,p');
      expect(parseBlocks(''), isEmpty);
      expect(parseBlocks('  \n\n '), isEmpty);
    });

    test('a dash inside a sentence is not a bullet', () {
      expect(shape(parseBlocks('Rest - then drink water')), 'p');
      expect(shape(parseBlocks('-no space')), 'p');
    });
  });

  group('JSON models', () {
    test('Article parses and builds its blocks from the body', () {
      final a = Article.fromJson({
        'id': 'a1',
        'slug': 'genotypes',
        'title': 'Genotypes explained',
        'minutes': 4,
        'body': 'Text\n\n- AA\n- AS',
        'published': false,
        'sort_order': 2,
      });
      expect(a.slug, 'genotypes');
      expect(a.published, isFalse);
      expect(shape(a.blocks), 'p,b2');
    });

    test('Assessment parses its questions and scale', () {
      final a = Assessment.fromJson({
        'id': 'x',
        'slug': 'quiz',
        'title': 'Knowledge quiz',
        'description': 'Two quick questions.',
        'questions': [
          {
            'id': 'q1',
            'key': 'intention',
            'prompt': 'How likely?',
            'scale_min': 1,
            'scale_max': 5,
            'low_label': 'Not at all likely',
            'high_label': 'Very likely',
          },
          {
            'id': 'q2',
            'key': 'nps',
            'prompt': 'Recommend?',
            'scale_min': 0,
            'scale_max': 10,
          },
        ],
      });
      expect(a.questions.map((q) => q.key), ['intention', 'nps']);
      expect(a.questions[0].lowLabel, 'Not at all likely');
      expect(a.questions[1].scaleMin, 0);
      expect(a.questions[1].highLabel, '');
      expect(a.countLabel, 'Two quick questions');
    });

    test('countLabel', () {
      Assessment withN(int n) => Assessment(
        id: '',
        slug: '',
        title: '',
        questions: [
          for (var i = 0; i < n; i++)
            AssessmentQuestion(
              id: '$i',
              key: 'q$i',
              prompt: '',
              scaleMin: 1,
              scaleMax: 5,
            ),
        ],
      );
      expect(withN(1).countLabel, 'One quick question');
      expect(withN(7).countLabel, '7 quick questions');
    });

    test('slugify', () {
      expect(slugify('Why test before marriage?'), 'why-test-before-marriage');
      expect(slugify('  Pain -- crisis!! '), 'pain-crisis');
      expect(slugify('***'), '');
    });
  });

  // The API seeds the articles that used to be hard-coded in the app. Check each one still
  // parses into the same structure the app showed before (skipped if the API folder is absent).
  final seed = File('../genoguard-api/schema_content.sql');
  test(
    'seeded articles keep their original structure',
    () {
      final sql = seed.readAsStringSync();
      final bodies = {
        for (final m in RegExp(
          r"SELECT '([a-z0-9-]+)', '[^']*', \d+, \d+,\n'((?:[^']|'')*)'",
        ).allMatches(sql))
          m.group(1)!: m.group(2)!.replaceAll("''", "'"),
      };
      expect(bodies.keys, [
        'what-is-scd',
        'genotypes',
        'test-before-marriage',
        'pain-crisis',
      ]);
      expect(
        shape(parseBlocks(bodies['what-is-scd']!)),
        'p,p,h,b5,h,p,h,p,h,p,n',
      );
      expect(shape(parseBlocks(bodies['genotypes']!)), 'p,h,b5,h,p,b5,p,n');
      expect(
        shape(parseBlocks(bodies['test-before-marriage']!)),
        'p,h,p,h,b4,h,b2,h,p,n',
      );
      expect(shape(parseBlocks(bodies['pain-crisis']!)), 'n,h,p,b6,h,b6,p,n');
      expect(
        parseBlocks(bodies['test-before-marriage']!)[2].text,
        contains("your partner's genotype"),
      );
    },
    skip: seed.existsSync() ? false : 'genoguard-api not found',
  );
}
