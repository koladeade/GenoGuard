const router = require('express').Router();
const { z } = require('zod');
const db = require('../db');
const { requireAuth, requireRole } = require('../auth');
const { audit } = require('../audit');
const { UUID, SLUG, wantsAll, firstIssue, setClause, nextOrder, slugTaken } = require('../content-utils');

// Assessments: sets of rating questions (e.g. the knowledge quiz). Anyone signed in can read them,
// patients and explorers submit answers, and only admins can change the questions.
router.use(requireAuth);
const admins = requireRole('admin');
const members = requireRole('patient', 'explorer');

const notFound = (res) => res.status(404).json({ error: 'Assessment not found' });
const questionNotFound = (res) => res.status(404).json({ error: 'Question not found' });

const questionShape = (q) => ({
  id: q.id,
  key: q.key,
  prompt: q.prompt,
  scale_min: q.scale_min,
  scale_max: q.scale_max,
  low_label: q.low_label,
  high_label: q.high_label,
  sort_order: q.sort_order,
});

const byOrder = (a, b) => a.sort_order - b.sort_order || new Date(a.created_at) - new Date(b.created_at);

const assessmentShape = (a, questions) => ({
  id: a.id,
  slug: a.slug,
  title: a.title,
  description: a.description,
  published: a.published,
  sort_order: a.sort_order,
  questions: questions.filter((q) => q.assessment_id === a.id).sort(byOrder).map(questionShape),
});

async function loadAssessment(id) {
  if (!UUID.test(id)) return null;
  const { rows } = await db.query(`SELECT * FROM assessments WHERE id = $1`, [id]);
  return rows[0] || null;
}

async function questionsOf(assessmentId) {
  return (await db.query(`SELECT * FROM assessment_questions WHERE assessment_id = $1`, [assessmentId])).rows;
}

// ---- Reading --------------------------------------------------------------------------------

router.get('/', async (req, res) => {
  const where = wantsAll(req) ? '' : 'WHERE published = true';
  const list = (await db.query(`SELECT * FROM assessments ${where}`)).rows.sort(byOrder);
  const questions = list.length ? (await db.query(`SELECT * FROM assessment_questions`)).rows : [];
  res.json({ assessments: list.map((a) => assessmentShape(a, questions)) });
});

router.get('/:id', async (req, res) => {
  const a = await loadAssessment(req.params.id);
  if (!a || (!a.published && !wantsAll(req))) return notFound(res);
  res.json({ assessment: assessmentShape(a, await questionsOf(a.id)) });
});

// ---- Submitting answers ---------------------------------------------------------------------

const submitSchema = z.object({
  answers: z
    .array(z.object({ question_id: z.string().regex(UUID), value: z.number().int() }))
    .min(1)
    .max(50),
});

router.post('/:id/submit', members, async (req, res) => {
  const a = await loadAssessment(req.params.id);
  if (!a || !a.published) return notFound(res);
  const r = submitSchema.safeParse(req.body);
  if (!r.success) return res.status(400).json({ error: 'Answer every question' });

  const questions = await questionsOf(a.id);
  const given = new Map(r.data.answers.map((x) => [x.question_id, x.value]));
  if (!questions.length) return res.status(400).json({ error: 'This assessment has no questions yet' });
  if (given.size !== r.data.answers.length || given.size !== questions.length || questions.some((q) => !given.has(q.id))) {
    return res.status(400).json({ error: 'Answer every question' });
  }
  const bad = questions.find((q) => given.get(q.id) < q.scale_min || given.get(q.id) > q.scale_max);
  if (bad) return res.status(400).json({ error: `Pick a rating from ${bad.scale_min} to ${bad.scale_max} for each question` });

  const sub = (
    await db.query(`INSERT INTO assessment_submissions (assessment_id, user_id) VALUES ($1, $2) RETURNING *`, [a.id, req.user.id])
  ).rows[0];
  const params = [sub.id];
  const values = questions.map((q) => {
    params.push(q.id, q.key, given.get(q.id));
    const n = params.length;
    return `($1, $${n - 2}, $${n - 1}, $${n})`;
  });
  try {
    await db.query(
      `INSERT INTO assessment_answers (submission_id, question_id, question_key, value) VALUES ${values.join(', ')}`,
      params
    );
  } catch (e) {
    await db.query(`DELETE FROM assessment_submissions WHERE id = $1`, [sub.id]);
    throw e;
  }
  res.status(201).json({
    submission: {
      id: sub.id,
      assessment_id: a.id,
      created_at: sub.created_at,
      answers: questions.sort(byOrder).map((q) => ({ question_id: q.id, key: q.key, value: given.get(q.id) })),
    },
  });
});

// ---- Admin: assessments ---------------------------------------------------------------------

const assessmentFields = {
  slug: z.string().trim().toLowerCase().max(60).regex(SLUG, 'Use lowercase letters, numbers and dashes for the short name'),
  title: z.string().trim().min(1, 'Add a title').max(120),
  description: z.string().trim().max(500),
  published: z.boolean(),
  sort_order: z.number().int().min(0).max(100000),
};
const assessmentCreate = z.object({
  ...assessmentFields,
  description: assessmentFields.description.default(''),
  published: assessmentFields.published.default(true),
  sort_order: assessmentFields.sort_order.optional(),
});
const assessmentUpdate = z.object(assessmentFields).partial().refine((d) => Object.keys(d).length > 0, 'Nothing to change');

router.post('/', admins, async (req, res) => {
  const r = assessmentCreate.safeParse(req.body);
  if (!r.success) return res.status(400).json({ error: firstIssue(r, 'Invalid assessment') });
  const d = r.data;
  if (await slugTaken(d.slug)) return res.status(409).json({ error: 'That short name is already used' });
  const order = d.sort_order ?? (await nextOrder('assessments'));
  const { rows } = await db.query(
    `INSERT INTO assessments (slug, title, description, published, sort_order) VALUES ($1, $2, $3, $4, $5) RETURNING *`,
    [d.slug, d.title, d.description, d.published, order]
  );
  await audit(req, 'assessment_created', d.slug);
  res.status(201).json({ assessment: assessmentShape(rows[0], []) });
});

router.patch('/:id', admins, async (req, res) => {
  const a = await loadAssessment(req.params.id);
  if (!a) return notFound(res);
  const r = assessmentUpdate.safeParse(req.body);
  if (!r.success) return res.status(400).json({ error: firstIssue(r, 'Invalid assessment') });
  if (r.data.slug && (await slugTaken(r.data.slug, a.id))) {
    return res.status(409).json({ error: 'That short name is already used' });
  }
  const { sql, params } = setClause(r.data);
  const { rows } = await db.query(`UPDATE assessments SET ${sql} WHERE id = $1 RETURNING *`, [a.id, ...params]);
  await audit(req, 'assessment_updated', rows[0].slug);
  res.json({ assessment: assessmentShape(rows[0], await questionsOf(a.id)) });
});

// Refused once anyone has answered, so research data is never lost. Unpublish it instead.
router.delete('/:id', admins, async (req, res) => {
  const a = await loadAssessment(req.params.id);
  if (!a) return notFound(res);
  const subs = await db.query(`SELECT count(*) AS n FROM assessment_submissions WHERE assessment_id = $1`, [a.id]);
  if (Number(subs.rows[0].n) > 0) {
    return res.status(409).json({ error: 'People have already answered this. Unpublish it instead so their answers are kept.' });
  }
  await db.query(`DELETE FROM assessments WHERE id = $1`, [a.id]);
  await audit(req, 'assessment_deleted', a.slug);
  res.json({ ok: true });
});

// ---- Admin: questions -----------------------------------------------------------------------

const questionFields = {
  key: z.string().trim().toLowerCase().max(40).regex(SLUG, 'Use lowercase letters, numbers and dashes for the key'),
  prompt: z.string().trim().min(1, 'Add the question').max(500),
  scale_min: z.number().int().min(0).max(10),
  scale_max: z.number().int().min(1).max(10),
  low_label: z.string().trim().max(40),
  high_label: z.string().trim().max(40),
  sort_order: z.number().int().min(0).max(100000),
};
const SCALE_MSG = 'The scale must go from a lower to a higher number, 0 to 10';
const scaleOk = (min, max) => max > min && max - min <= 10;

const questionCreate = z
  .object({
    ...questionFields,
    key: questionFields.key.optional(),
    scale_min: questionFields.scale_min.default(1),
    scale_max: questionFields.scale_max.default(5),
    low_label: questionFields.low_label.default(''),
    high_label: questionFields.high_label.default(''),
    sort_order: questionFields.sort_order.optional(),
  })
  .refine((d) => scaleOk(d.scale_min, d.scale_max), SCALE_MSG);
const questionUpdate = z.object(questionFields).partial().refine((d) => Object.keys(d).length > 0, 'Nothing to change');

async function loadQuestion(id) {
  if (!UUID.test(id)) return null;
  const { rows } = await db.query(`SELECT * FROM assessment_questions WHERE id = $1`, [id]);
  return rows[0] || null;
}

const keyTaken = async (assessmentId, key, exceptId) =>
  (await db.query(`SELECT id FROM assessment_questions WHERE assessment_id = $1 AND key = $2`, [assessmentId, key])).rows.some(
    (r) => r.id !== exceptId
  );

router.post('/:id/questions', admins, async (req, res) => {
  const a = await loadAssessment(req.params.id);
  if (!a) return notFound(res);
  const r = questionCreate.safeParse(req.body);
  if (!r.success) return res.status(400).json({ error: firstIssue(r, 'Invalid question') });
  const d = r.data;
  const order = d.sort_order ?? (await nextOrder('assessment_questions', 'WHERE assessment_id = $1', [a.id]));
  let key = d.key;
  if (key && (await keyTaken(a.id, key))) return res.status(409).json({ error: 'That key is already used in this assessment' });
  if (!key) {
    key = `q${order}`;
    while (await keyTaken(a.id, key)) key = `q${order}-${Math.random().toString(36).slice(2, 6)}`;
  }
  const { rows } = await db.query(
    `INSERT INTO assessment_questions (assessment_id, key, prompt, scale_min, scale_max, low_label, high_label, sort_order)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING *`,
    [a.id, key, d.prompt, d.scale_min, d.scale_max, d.low_label, d.high_label, order]
  );
  await audit(req, 'question_created', `${a.slug}/${key}`);
  res.status(201).json({ question: questionShape(rows[0]) });
});

router.patch('/questions/:qid', admins, async (req, res) => {
  const q = await loadQuestion(req.params.qid);
  if (!q) return questionNotFound(res);
  const r = questionUpdate.safeParse(req.body);
  if (!r.success) return res.status(400).json({ error: firstIssue(r, 'Invalid question') });
  const d = r.data;
  const min = d.scale_min ?? q.scale_min;
  const max = d.scale_max ?? q.scale_max;
  if (!scaleOk(min, max)) return res.status(400).json({ error: SCALE_MSG });
  if (min !== q.scale_min || max !== q.scale_max || (d.key && d.key !== q.key)) {
    const answered = await db.query(`SELECT count(*) AS n FROM assessment_answers WHERE question_id = $1`, [q.id]);
    if (Number(answered.rows[0].n) > 0) {
      return res.status(409).json({
        error: 'People have already answered this question, so its scale and key cannot change. Add a new question instead.',
      });
    }
  }
  if (d.key && (await keyTaken(q.assessment_id, d.key, q.id))) {
    return res.status(409).json({ error: 'That key is already used in this assessment' });
  }
  const { sql, params } = setClause(d);
  const { rows } = await db.query(`UPDATE assessment_questions SET ${sql} WHERE id = $1 RETURNING *`, [q.id, ...params]);
  await audit(req, 'question_updated', rows[0].key);
  res.json({ question: questionShape(rows[0]) });
});

// Past answers keep their question key, so research data survives a deleted question.
router.delete('/questions/:qid', admins, async (req, res) => {
  const q = await loadQuestion(req.params.qid);
  if (!q) return questionNotFound(res);
  await db.query(`DELETE FROM assessment_questions WHERE id = $1`, [q.id]);
  await audit(req, 'question_deleted', q.key);
  res.json({ ok: true });
});

module.exports = router;
