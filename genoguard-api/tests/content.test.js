// Learn content (articles, sources) and assessments: seed data, reading, admin editing, submitting
// answers, usage-log items and the research summary/export. Runs against pg-mem; see tests/README.md.
require('./support/setup');
process.env.JWT_SECRET = 's3cret';
const express = require('express');
const fs = require('fs');
const path = require('path');
const db = require('./support/db');
const assert = require('assert');

(async () => {
  const id = (n) => `${String(n).repeat(8)}-${String(n).repeat(4)}-${String(n).repeat(4)}-${String(n).repeat(4)}-${String(n).repeat(12)}`;
  const [P1, E1, ADM, P2] = [1, 2, 3, 4].map(id);
  const MISSING = id(9);
  await db.query(
    `INSERT INTO users (id,email,full_name,role,usage_logs_consent) VALUES
     ($1,'p1@x.com','Amaka Obi','patient',true),($2,'e1@x.com','Tunde','explorer',true),
     ($3,'admin@x.com','Admin One','admin',false),($4,'p2@x.com','Bisi','patient',false)`,
    [P1, E1, ADM, P2]
  );
  const app = express();
  app.use(express.json());
  app.use('/content', require('../src/routes/content'));
  app.use('/assessments', require('../src/routes/assessments'));
  app.use('/usage', require('../src/routes/usage'));
  app.use('/admin', require('../src/routes/admin'));
  app.use((e, _q, r, _n) => { console.error(e); r.status(500).json({ error: 'x' }); });
  const srv = app.listen(0);
  const base = `http://localhost:${srv.address().port}`;
  const call = async (m, p, uid, body) => {
    const r = await fetch(base + p, { method: m, headers: { 'content-type': 'application/json', ...(uid ? { 'x-uid': uid } : {}) }, body: body ? JSON.stringify(body) : undefined });
    const t = await r.text(); let j; try { j = JSON.parse(t); } catch { j = t; }
    return { s: r.status, j, h: r.headers };
  };
  let n = 0; const ok = (c, m) => { assert(c, m); n++; };

  // ---- Seed: what used to be hard-coded in the app ----
  const arts = (await call('GET', '/content/articles', P1)).j.articles;
  ok(arts.map((a) => a.slug).join() === 'what-is-scd,genotypes,test-before-marriage,pain-crisis', 'seeded 4 articles in order');
  ok(arts.map((a) => a.minutes).join() === '3,4,3,4', 'seeded reading times');
  ok(arts[0].title === 'What is sickle cell disease?' && arts[0].body.startsWith('Sickle cell disease (SCD) is'), 'seeded article text');
  ok(arts[0].body.includes('\n## What it can cause\n\n- Sudden, severe pain') && arts[0].body.endsWith('> This is general information, not medical advice. Talk to a doctor about your own care.'), 'body uses the markdown subset');
  ok(arts[2].body.includes("your partner's genotype") && arts[3].body.includes('38.3°C (101°F)'), 'quotes and symbols survive');
  const srcs = (await call('GET', '/content/sources', E1)).j.sources;
  ok(srcs.length === 2 && srcs[0].title.startsWith('WHO') && srcs[1].url === 'https://www.cdc.gov/sickle-cell/', 'seeded WHO and CDC sources');
  const list = (await call('GET', '/assessments', E1)).j.assessments;
  ok(list.length === 1 && list[0].slug === 'quiz' && list[0].title === 'Knowledge quiz', 'seeded quiz');
  const quiz = list[0];
  const [qi, qc] = quiz.questions;
  ok(qi.key === 'intention' && qc.key === 'confidence', 'questions in order');
  ok(qi.scale_min === 1 && qi.scale_max === 5 && qi.low_label === 'Not at all likely' && qc.high_label === 'Very confident', 'scales and labels');
  ok(qi.prompt.startsWith('How likely are you to get your genotype tested'), 'question text');

  // Re-running the seed statements does not re-add content an admin deleted. (pg-mem cannot re-run
  // CREATE TABLE IF NOT EXISTS on an existing table, so only the INSERTs are replayed here.)
  const rerunSchema = async () => {
    const sql = fs.readFileSync(path.join(__dirname, '..', 'schema_content.sql'), 'utf8').replace(/--.*$/gm, '');
    for (const stmt of sql.split(';').map((s) => s.trim()).filter((s) => /^INSERT/i.test(s))) await db.query(stmt);
  };
  const cdc = srcs[1];
  ok((await call('DELETE', `/content/sources/${cdc.id}`, ADM)).s === 200, 'admin deletes a seeded source');
  await rerunSchema();
  ok((await call('GET', '/content/sources', P1)).j.sources.length === 1, 'migrate is idempotent: seed runs once');
  ok((await call('GET', '/content/articles', P1)).j.articles.length === 4 && (await call('GET', '/assessments', P1)).j.assessments[0].questions.length === 2, 'no duplicates after re-run');
  await call('POST', '/content/sources', ADM, { title: cdc.title, url: cdc.url, sort_order: 2 });

  // ---- Access ----
  for (const p of ['/content/articles', '/content/sources', '/assessments', `/assessments/${quiz.id}`]) {
    ok((await call('GET', p, null)).s === 401, `auth required: ${p}`);
  }
  ok((await call('GET', '/content/articles/genotypes', E1)).j.article.title === 'Genotypes explained', 'read one article');
  ok((await call('GET', '/content/articles/nope', E1)).s === 404, 'unknown article');
  ok((await call('GET', `/assessments/${quiz.id}`, ADM)).j.assessment.questions.length === 2, 'read one assessment');
  ok((await call('GET', '/assessments/not-a-uuid', P1)).s === 404 && (await call('GET', `/assessments/${MISSING}`, P1)).s === 404, 'unknown assessment');
  const art0 = arts[0];
  const blocked = [
    ['POST', '/content/articles', { slug: 'x', title: 'x', minutes: 1, body: '' }],
    ['PATCH', `/content/articles/${art0.id}`, { title: 'x' }],
    ['DELETE', `/content/articles/${art0.id}`],
    ['POST', '/content/sources', { title: 'x', url: 'https://x.org' }],
    ['PATCH', `/content/sources/${srcs[0].id}`, { title: 'x' }],
    ['DELETE', `/content/sources/${srcs[0].id}`],
    ['POST', '/assessments', { slug: 'y', title: 'y' }],
    ['PATCH', `/assessments/${quiz.id}`, { title: 'y' }],
    ['DELETE', `/assessments/${quiz.id}`],
    ['POST', `/assessments/${quiz.id}/questions`, { prompt: 'y' }],
    ['PATCH', `/assessments/questions/${qi.id}`, { prompt: 'y' }],
    ['DELETE', `/assessments/questions/${qi.id}`],
  ];
  for (const [m, p, b] of blocked) {
    ok((await call(m, p, P1, b)).s === 403 && (await call(m, p, E1, b)).s === 403, `non-admin blocked: ${m} ${p}`);
  }
  ok((await call('GET', '/content/articles', P1)).j.articles[0].title === 'What is sickle cell disease?', 'nothing changed by blocked calls');

  // ---- Admin: articles ----
  const good = { slug: 'Hydration-Tips', title: 'Staying hydrated', minutes: 2, body: 'Drink water.\n\n- Carry a bottle' };
  ok((await call('POST', '/content/articles', ADM, { ...good, slug: 'bad slug!' })).s === 400, 'slug format');
  ok((await call('POST', '/content/articles', ADM, { ...good, title: '  ' })).j.error === 'Add a title', 'title required');
  ok((await call('POST', '/content/articles', ADM, { ...good, minutes: 0 })).s === 400, 'minutes range');
  ok((await call('POST', '/content/articles', ADM, { ...good, body: 'x'.repeat(8001) })).s === 400, 'body length');
  ok((await call('POST', '/content/articles', ADM, { ...good, slug: 'genotypes' })).s === 409, 'duplicate article slug');
  ok((await call('POST', '/content/articles', ADM, { ...good, slug: 'quiz' })).s === 409, 'slug cannot match an assessment');
  const created = await call('POST', '/content/articles', ADM, { ...good, published: false });
  ok(created.s === 201 && created.j.article.slug === 'hydration-tips' && created.j.article.sort_order === 5, 'create article (slug lowercased, added at the end)');
  const hyd = created.j.article;
  ok(!(await call('GET', '/content/articles', P1)).j.articles.some((a) => a.slug === 'hydration-tips'), 'draft hidden from users');
  ok(!(await call('GET', '/content/articles?all=true', P1)).j.articles.some((a) => a.slug === 'hydration-tips'), 'all=true ignored for non-admins');
  ok((await call('GET', '/content/articles/hydration-tips', P1)).s === 404, 'draft not readable by users');
  ok((await call('GET', '/content/articles?all=true', ADM)).j.articles.length === 5, 'admin sees drafts');
  ok((await call('PATCH', `/content/articles/${hyd.id}`, ADM, {})).s === 400, 'empty update');
  ok((await call('PATCH', `/content/articles/${hyd.id}`, ADM, { slug: 'genotypes' })).s === 409, 'rename to taken slug');
  ok((await call('PATCH', `/content/articles/${MISSING}`, ADM, { title: 'x' })).s === 404, 'update missing article');
  const pub = await call('PATCH', `/content/articles/${hyd.id}`, ADM, { published: true, title: 'Stay hydrated', sort_order: 0 });
  ok(pub.s === 200 && pub.j.article.title === 'Stay hydrated' && pub.j.article.minutes === 2 && pub.j.article.body === good.body, 'partial update keeps other fields');
  ok((await call('GET', '/content/articles', P1)).j.articles[0].slug === 'hydration-tips', 'published and reordered');
  ok((await call('PATCH', `/content/articles/${hyd.id}`, ADM, { slug: 'hydration-tips' })).s === 200, 'keeping its own slug is fine');

  // ---- Admin: sources ----
  ok((await call('POST', '/content/sources', ADM, { title: 'Bad', url: 'javascript:alert(1)' })).s === 400, 'source url must be http(s)');
  ok((await call('POST', '/content/sources', ADM, { title: 'Bad', url: 'not a url' })).s === 400, 'source url must parse');
  ok((await call('POST', '/content/sources', ADM, { title: 'WHO again', url: srcs[0].url })).s === 409, 'duplicate source url');
  const sc = await call('POST', '/content/sources', ADM, { title: 'NHS sickle cell', url: 'https://www.nhs.uk/conditions/sickle-cell-disease/' });
  ok(sc.s === 201 && sc.j.source.sort_order === 3, 'create source');
  ok((await call('PATCH', `/content/sources/${sc.j.source.id}`, ADM, { title: 'NHS guide' })).j.source.title === 'NHS guide', 'update source');
  ok((await call('PATCH', `/content/sources/${sc.j.source.id}`, ADM, { url: 'ftp://x' })).s === 400, 'update validates url');
  ok((await call('DELETE', `/content/sources/${sc.j.source.id}`, ADM)).s === 200, 'delete source');
  ok((await call('DELETE', `/content/sources/${sc.j.source.id}`, ADM)).s === 404, 'delete twice');
  ok((await call('GET', '/content/sources', P1)).j.sources.length === 2, 'sources list');

  // ---- Usage logs accept any article or assessment slug in the database ----
  const usageCount = async () => (await db.query(`SELECT count(*)::int c FROM usage_events`)).rows[0].c;
  ok((await call('POST', '/usage', P1, { event: 'learning_open', item: 'pain-crisis' })).s === 204, 'seeded article slug');
  ok((await call('POST', '/usage', P1, { event: 'learning_open', item: 'hydration-tips' })).s === 204, 'new article slug');
  ok((await call('POST', '/usage', E1, { event: 'learning_open', item: 'quiz' })).s === 204, 'assessment slug');
  ok((await call('POST', '/usage', P1, { event: 'learning_open', item: 'made-up' })).s === 400, 'unknown slug rejected');
  ok((await call('POST', '/usage', P1, { event: 'learning_open', item: 'Hello world' })).s === 400, 'free text rejected');
  ok((await call('POST', '/usage', P1, { event: 'learning_open' })).s === 400, 'learning_open needs an item');
  ok((await call('POST', '/usage', P1, { event: 'compat_check', item: 'quiz' })).s === 400, 'other events take no item');
  ok((await call('POST', '/usage', P1, { event: 'compat_check' })).s === 204, 'compat_check');
  ok((await call('POST', '/usage', P2, { event: 'learning_open', item: 'genotypes' })).s === 204 && (await usageCount()) === 4, 'stored only with consent');

  // ---- Submitting answers ----
  const submit = (uid, answers, aid = quiz.id) => call('POST', `/assessments/${aid}/submit`, uid, { answers });
  const both = (i, c) => [{ question_id: qi.id, value: i }, { question_id: qc.id, value: c }];
  const s1 = await submit(P1, both(5, 4));
  ok(s1.s === 201 && s1.j.submission.answers.map((a) => `${a.key}=${a.value}`).join() === 'intention=5,confidence=4', 'patient submits');
  ok((await submit(P1, both(4, 4))).s === 201 && (await submit(E1, both(2, 1))).s === 201, 'more submissions');
  ok((await submit(ADM, both(3, 3))).s === 403, 'admins cannot submit');
  ok((await submit(P1, [{ question_id: qi.id, value: 3 }])).j.error === 'Answer every question', 'missing answer');
  ok((await submit(P1, both(6, 3))).j.error === 'Pick a rating from 1 to 5 for each question', 'value above scale');
  ok((await submit(P1, both(3, 0))).s === 400, 'value below scale');
  ok((await submit(P1, [{ question_id: qi.id, value: 3 }, { question_id: qi.id, value: 3 }])).s === 400, 'duplicate answer');
  ok((await submit(P1, [...both(3, 3), { question_id: MISSING, value: 3 }])).s === 400, 'unknown question');
  ok((await submit(P1, [{ question_id: qi.id, value: 2.5 }, { question_id: qc.id, value: 3 }])).s === 400, 'whole numbers only');
  ok((await submit(P1, both(3, 3), MISSING)).s === 404, 'unknown assessment');
  ok((await db.query(`SELECT count(*)::int c FROM assessment_answers`)).rows[0].c === 6, 'answers stored');
  ok((await db.query(`SELECT count(*)::int c FROM quiz_responses`)).rows[0].c === 0, 'quiz_responses untouched');

  // ---- Admin: assessments and questions ----
  ok((await call('POST', '/assessments', ADM, { slug: 'genotypes', title: 'Clash' })).s === 409, 'assessment slug cannot match an article');
  const na = await call('POST', '/assessments', ADM, { slug: 'follow-up', title: 'Follow-up survey', published: false });
  ok(na.s === 201 && na.j.assessment.questions.length === 0 && na.j.assessment.description === '', 'create assessment');
  const fu = na.j.assessment;
  ok(!(await call('GET', '/assessments', P1)).j.assessments.some((a) => a.id === fu.id), 'draft assessment hidden');
  ok((await call('GET', `/assessments/${fu.id}`, P1)).s === 404 && (await submit(P1, both(3, 3), fu.id)).s === 404, 'draft cannot be read or answered');
  ok((await call('POST', `/assessments/${fu.id}/questions`, ADM, { prompt: 'How useful was the app?', scale_min: 5, scale_max: 1 })).s === 400, 'scale order');
  ok((await call('POST', `/assessments/${fu.id}/questions`, ADM, { prompt: 'x', scale_min: 0, scale_max: 11 })).s === 400, 'scale range');
  ok((await call('POST', `/assessments/${fu.id}/questions`, ADM, { prompt: ' ' })).s === 400, 'prompt required');
  const q1 = await call('POST', `/assessments/${fu.id}/questions`, ADM, { prompt: 'How useful was the app?', low_label: 'Not useful', high_label: 'Very useful' });
  ok(q1.s === 201 && q1.j.question.key === 'q1' && q1.j.question.scale_min === 1 && q1.j.question.scale_max === 5, 'question defaults: key and 1-5 scale');
  const q2 = await call('POST', `/assessments/${fu.id}/questions`, ADM, { key: 'nps', prompt: 'Would you recommend it?', scale_min: 0, scale_max: 10 });
  ok(q2.s === 201 && q2.j.question.sort_order === 2, 'question with a 0-10 scale');
  ok((await call('POST', `/assessments/${fu.id}/questions`, ADM, { key: 'nps', prompt: 'Again' })).s === 409, 'duplicate key');
  ok((await call('PATCH', `/assessments/questions/${q1.j.question.id}`, ADM, { scale_max: 7 })).j.question.scale_max === 7, 'unanswered question can change scale');
  ok((await call('PATCH', `/assessments/questions/${q1.j.question.id}`, ADM, { scale_min: 8 })).s === 400, 'patched scale still validated');
  ok((await call('PATCH', `/assessments/${fu.id}`, ADM, { published: true, description: 'After using the app' })).j.assessment.questions.length === 2, 'publish assessment');
  ok((await call('GET', '/assessments', P1)).j.assessments.map((a) => a.slug).join() === 'quiz,follow-up', 'listed after publishing');
  ok((await submit(E1, [{ question_id: q1.j.question.id, value: 7 }, { question_id: q2.j.question.id, value: 0 }], fu.id)).s === 201, 'answer a custom scale');

  ok((await call('PATCH', `/assessments/questions/${qi.id}`, ADM, { prompt: 'How likely are you to get tested?' })).s === 200, 'answered question text can change');
  ok((await call('PATCH', `/assessments/questions/${qi.id}`, ADM, { scale_max: 7 })).s === 409, 'answered question scale is locked');
  ok((await call('PATCH', `/assessments/questions/${qi.id}`, ADM, { key: 'renamed' })).s === 409, 'answered question key is locked');
  ok((await call('PATCH', `/assessments/questions/${MISSING}`, ADM, { prompt: 'x' })).s === 404, 'update missing question');
  ok((await call('DELETE', `/assessments/${quiz.id}`, ADM)).s === 409, 'cannot delete an answered assessment');
  const empty = (await call('POST', '/assessments', ADM, { slug: 'scratch', title: 'Scratch' })).j.assessment;
  await call('POST', `/assessments/${empty.id}/questions`, ADM, { prompt: 'Temp' });
  ok((await call('DELETE', `/assessments/${empty.id}`, ADM)).s === 200, 'delete unanswered assessment');
  ok((await db.query(`SELECT count(*)::int c FROM assessment_questions WHERE assessment_id = $1`, [empty.id])).rows[0].c === 0, 'its questions went with it');

  // ---- Research summary and export ----
  const rs = (await call('GET', '/admin/research/summary', ADM)).j;
  ok(rs.quiz && rs.quiz.responses === 0 && rs.usage.users_with_consent === 2, 'existing quiz and usage summary kept');
  const sq = rs.assessments.find((a) => a.slug === 'quiz');
  ok(sq.submissions === 3 && sq.participants === 2, 'assessment submissions and participants');
  ok(sq.questions[0].key === 'intention' && sq.questions[0].average === 3.67 && sq.questions[0].counts.join() === '0,1,0,1,1', 'question average and counts');
  const sf = rs.assessments.find((a) => a.slug === 'follow-up');
  ok(sf.questions[0].counts.length === 7 && sf.questions[1].counts.length === 11 && sf.questions[1].counts[0] === 1, 'counts follow each scale');
  ok((await call('GET', '/admin/overview', ADM)).j.assessment_submissions === 4, 'overview counts submissions');

  ok((await call('DELETE', `/assessments/questions/${q2.j.question.id}`, ADM)).s === 200, 'delete answered question');
  ok((await db.query(`SELECT question_id, question_key FROM assessment_answers WHERE question_key = 'nps'`)).rows[0].question_id === null, 'its answers are kept by key');

  const ex = await call('GET', '/admin/research/export?kind=assessments', ADM);
  ok(ex.s === 200 && /text\/csv/.test(ex.h.get('content-type')), 'assessment csv');
  const lines = ex.j.trim().split('\n');
  ok(lines[0] === 'participant,group,assessment,submission,question,value,scale_min,scale_max,submitted_at' && lines.length === 9, 'one row per answer');
  ok(/^[0-9a-f]{10},patient,quiz,[0-9a-f]{10},intention,5,1,5,/.test(lines[1]) && lines[2].includes(',confidence,4,1,5,'), 'rows grouped by submission in question order');
  ok(lines[1].split(',')[3] === lines[2].split(',')[3] && lines[1].split(',')[3] !== lines[3].split(',')[3], 'submission code links answers');
  ok(lines.some((l) => /,follow-up,[0-9a-f]{10},nps,0,,,/.test(l)), 'deleted question keeps its key with a blank scale');
  ok(!ex.j.includes('@') && !ex.j.includes(P1) && !ex.j.includes('Amaka'), 'export anonymised');
  ok((await call('GET', '/admin/research/export?kind=quiz', ADM)).j.startsWith('participant,group,intention_1to5'), 'quiz export still works');
  ok((await call('GET', '/admin/research/export?kind=assessments', P1)).s === 403, 'export admin only');

  // ---- Audit ----
  const acts = (await call('GET', '/admin/audit', ADM)).j.entries.map((a) => a.action);
  const want = ['article_created', 'article_updated', 'source_created', 'source_updated', 'source_deleted', 'assessment_created',
    'assessment_updated', 'assessment_deleted', 'question_created', 'question_updated', 'question_deleted', 'data_exported'];
  ok(want.every((a) => acts.includes(a)), 'audit has content actions: ' + acts);
  ok((await call('DELETE', `/content/articles/${hyd.id}`, ADM)).s === 200 && (await call('GET', '/admin/audit', ADM)).j.entries[0].action === 'article_deleted', 'delete article is audited');
  ok((await call('POST', '/usage', P1, { event: 'learning_open', item: 'hydration-tips' })).s === 400, 'deleted article slug no longer accepted');

  console.log('ALL OK', n); srv.close(); process.exit(0);
})().catch((e) => { console.error('FAIL', e.message); process.exit(1); });
