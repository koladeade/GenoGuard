const router = require('express').Router();
const crypto = require('crypto');
const { z } = require('zod');
const db = require('../db');
const { requireAuth, requireRole } = require('../auth');
const { audit, userLabel } = require('../audit');

// Admin only. Admins see counts, account basics and aggregate research data. 
router.use(requireAuth, requireRole('admin'));

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const daysAgo = (n) => new Date(Date.now() - n * 24 * 3600 * 1000);
const count = async (sql, params = []) => Number((await db.query(sql, params)).rows[0].n);

// ---- Overview -------------------------------------------------------------------------------

router.get('/overview', async (_req, res) => {
  const roles = await db.query(`SELECT role, count(*) AS n FROM users GROUP BY role`);
  const by = Object.fromEntries(roles.rows.map((r) => [r.role, Number(r.n)]));
  const postReports = await db.query(`SELECT DISTINCT post_id FROM post_reports WHERE status = 'open'`);
  const commentReports = await db.query(`SELECT DISTINCT comment_id FROM comment_reports WHERE status = 'open'`);
  res.json({
    users: { patient: by.patient || 0, explorer: by.explorer || 0, admin: by.admin || 0 },
    new_users_7d: await count(`SELECT count(*) AS n FROM users WHERE created_at > $1`, [daysAgo(7)]),
    disabled_users: await count(`SELECT count(*) AS n FROM users WHERE disabled_at IS NOT NULL`),
    open_post_reports: postReports.rows.length,
    open_comment_reports: commentReports.rows.length,
    posts: await count(`SELECT count(*) AS n FROM posts`),
    open_invitations: await count(
      `SELECT count(*) AS n FROM qr_shares WHERE kind = 'invite' AND status IN ('open', 'requested') AND expires_at > $1`,
      [new Date()]
    ),
    quiz_responses: await count(`SELECT count(*) AS n FROM quiz_responses`),
    assessment_submissions: await count(`SELECT count(*) AS n FROM assessment_submissions`),
  });
});

// ---- Users ----------------------------------------------------------------------------------

router.get('/users', async (req, res) => {
  const q = z
    .object({
      q: z.string().trim().max(100).optional(),
      offset: z.coerce.number().int().min(0).default(0),
      limit: z.coerce.number().int().min(1).max(100).default(50),
    })
    .safeParse(req.query);
  if (!q.success) return res.status(400).json({ error: 'Invalid request' });
  const params = [q.data.limit, q.data.offset];
  let where = '';
  if (q.data.q) {
    params.push(`%${q.data.q.toLowerCase()}%`);
    where = `WHERE lower(email) LIKE $3 OR lower(COALESCE(full_name, '')) LIKE $3`;
  }
  const { rows } = await db.query(
    `SELECT id, email, full_name, role, created_at, disabled_at FROM users ${where}
     ORDER BY created_at DESC LIMIT $1 OFFSET $2`,
    params
  );
  res.json({
    users: rows.map((u) => ({
      id: u.id,
      email: u.email,
      name: u.full_name || '',
      role: u.role,
      created_at: u.created_at,
      disabled: !!u.disabled_at,
    })),
    has_more: rows.length === q.data.limit,
  });
});


async function target(req, res) {
  if (!UUID.test(req.params.id)) {
    res.status(404).json({ error: 'User not found' });
    return null;
  }
  const { rows } = await db.query(`SELECT id, role, disabled_at FROM users WHERE id = $1`, [req.params.id]);
  const u = rows[0];
  if (!u) {
    res.status(404).json({ error: 'User not found' });
    return null;
  }
  if (u.id === req.user.id || u.role === 'admin') {
    res.status(400).json({ error: 'Admin accounts cannot be changed here' });
    return null;
  }
  return u;
}

router.post('/users/:id/disable', async (req, res) => {
  const u = await target(req, res);
  if (!u) return;
  await db.query(`UPDATE users SET disabled_at = now() WHERE id = $1`, [u.id]);
  await db.query(`UPDATE refresh_tokens SET revoked_at = now() WHERE user_id = $1 AND revoked_at IS NULL`, [u.id]);
  await audit(req, 'user_disabled', userLabel(u));
  res.json({ ok: true });
});

router.post('/users/:id/enable', async (req, res) => {
  const u = await target(req, res);
  if (!u) return;
  await db.query(`UPDATE users SET disabled_at = NULL WHERE id = $1`, [u.id]);
  await audit(req, 'user_enabled', userLabel(u));
  res.json({ ok: true });
});

// Permanent. Everything the person created goes with the account.
router.delete('/users/:id', async (req, res) => {
  const u = await target(req, res);
  if (!u) return;
  await db.query(`DELETE FROM users WHERE id = $1`, [u.id]);
  await audit(req, 'user_deleted', userLabel(u));
  res.json({ ok: true });
});

// ---- Research data --------------------------------------------------------------------------

// Per assessment: how many submissions and people, and for each current question the average and
// the count of each rating from scale_min to scale_max. Answers to deleted questions are in the export.
async function assessmentSummary() {
  const list = (await db.query(`SELECT id, slug, title, published, sort_order, created_at FROM assessments`)).rows;
  const questions = (
    await db.query(`SELECT id, assessment_id, key, prompt, scale_min, scale_max, sort_order, created_at FROM assessment_questions`)
  ).rows;
  const subs = await db.query(
    `SELECT assessment_id, count(*) AS n, count(DISTINCT user_id) AS p FROM assessment_submissions GROUP BY assessment_id`
  );
  const answers = await db.query(
    `SELECT question_id, value, count(*) AS n FROM assessment_answers WHERE question_id IS NOT NULL GROUP BY question_id, value`
  );
  const subsBy = new Map(subs.rows.map((r) => [r.assessment_id, r]));
  const byOrder = (a, b) => a.sort_order - b.sort_order || new Date(a.created_at) - new Date(b.created_at);
  return list.sort(byOrder).map((a) => ({
    id: a.id,
    slug: a.slug,
    title: a.title,
    published: a.published,
    submissions: Number(subsBy.get(a.id)?.n || 0),
    participants: Number(subsBy.get(a.id)?.p || 0),
    questions: questions
      .filter((q) => q.assessment_id === a.id)
      .sort(byOrder)
      .map((q) => {
        const mine = answers.rows.filter((r) => r.question_id === q.id);
        const total = mine.reduce((t, r) => t + Number(r.n), 0);
        const sum = mine.reduce((t, r) => t + r.value * Number(r.n), 0);
        const scale = Array.from({ length: q.scale_max - q.scale_min + 1 }, (_, i) => q.scale_min + i);
        return {
          id: q.id,
          key: q.key,
          prompt: q.prompt,
          scale_min: q.scale_min,
          scale_max: q.scale_max,
          answers: total,
          average: total ? Math.round((sum / total) * 100) / 100 : null,
          counts: scale.map((v) => mine.filter((r) => r.value === v).reduce((t, r) => t + Number(r.n), 0)),
        };
      }),
  }));
}

router.get('/research/summary', async (_req, res) => {
  const quiz = await db.query(`SELECT user_id, intention, confidence FROM quiz_responses`);
  const n = quiz.rows.length;
  const avg = (k) => (n ? Math.round((quiz.rows.reduce((s, r) => s + r[k], 0) / n) * 100) / 100 : null);
  const dist = (k) => [1, 2, 3, 4, 5].map((v) => quiz.rows.filter((r) => r[k] === v).length);
  const usage = await db.query(`SELECT event, item, count(*) AS n FROM usage_events GROUP BY event, item`);
  res.json({
    assessments: await assessmentSummary(),
    quiz: {
      responses: n,
      participants: new Set(quiz.rows.map((r) => r.user_id)).size,
      intention: { average: avg('intention'), counts: dist('intention') }, // counts for ratings 1..5
      confidence: { average: avg('confidence'), counts: dist('confidence') },
    },
    usage: {
      users_with_consent: await count(`SELECT count(*) AS n FROM users WHERE usage_logs_consent = true`),
      events: usage.rows.map((r) => ({ event: r.event, item: r.item, count: Number(r.n) })),
    },
  });
});


const pid = (userId) =>
  crypto.createHmac('sha256', process.env.JWT_SECRET || '').update(String(userId)).digest('hex').slice(0, 10);
const csvCell = (v) => {
  let s = v == null ? '' : v instanceof Date ? v.toISOString() : String(v);
  if (/^[=+\-@]/.test(s)) s = "'" + s; // keeps spreadsheets from running text as a formula
  return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
};
const toCsv = (head, rows) => [head, ...rows].map((r) => r.map(csvCell).join(',')).join('\n') + '\n';

router.get('/research/export', async (req, res) => {
  const k = z.enum(['quiz', 'usage', 'assessments']).safeParse(req.query.kind);
  if (!k.success) return res.status(400).json({ error: 'kind must be quiz, usage or assessments' });
  let csv;
  if (k.data === 'quiz') {
    const { rows } = await db.query(
      `SELECT q.user_id, u.role, q.intention, q.confidence, q.created_at
       FROM quiz_responses q JOIN users u ON u.id = q.user_id ORDER BY q.created_at ASC`
    );
    csv = toCsv(
      ['participant', 'group', 'intention_1to5', 'confidence_1to5', 'submitted_at'],
      rows.map((r) => [pid(r.user_id), r.role, r.intention, r.confidence, r.created_at])
    );
  } else if (k.data === 'assessments') {
    // One row per answer. Answers to a deleted question keep their key; its scale is then blank.
    const { rows } = await db.query(
      `SELECT s.user_id, u.role, a.slug, s.id AS submission_id, x.question_key, x.value,
              q.scale_min, q.scale_max, q.sort_order, s.created_at
       FROM assessment_answers x
       JOIN assessment_submissions s ON s.id = x.submission_id
       JOIN assessments a ON a.id = s.assessment_id
       JOIN users u ON u.id = s.user_id
       LEFT JOIN assessment_questions q ON q.id = x.question_id
       ORDER BY s.created_at ASC`
    );
    rows.sort(
      (a, b) =>
        new Date(a.created_at) - new Date(b.created_at) ||
        String(a.submission_id).localeCompare(String(b.submission_id)) ||
        (a.sort_order ?? 1e9) - (b.sort_order ?? 1e9)
    );
    csv = toCsv(
      ['participant', 'group', 'assessment', 'submission', 'question', 'value', 'scale_min', 'scale_max', 'submitted_at'],
      rows.map((r) => [
        pid(r.user_id),
        r.role,
        r.slug,
        pid(r.submission_id),
        r.question_key,
        r.value,
        r.scale_min,
        r.scale_max,
        r.created_at,
      ])
    );
  } else {
    const { rows } = await db.query(
      `SELECT e.user_id, u.role, e.event, e.item, e.created_at
       FROM usage_events e JOIN users u ON u.id = e.user_id ORDER BY e.created_at ASC`
    );
    csv = toCsv(
      ['participant', 'group', 'event', 'item', 'occurred_at'],
      rows.map((r) => [pid(r.user_id), r.role, r.event, r.item, r.created_at])
    );
  }
  await audit(req, 'data_exported', k.data);
  res.type('text/csv').send(csv);
});

// ---- Audit log ------------------------------------------------------------------------------

router.get('/audit', async (_req, res) => {
  const { rows } = await db.query(
    `SELECT id, admin_label, action, detail, created_at FROM admin_audit ORDER BY created_at DESC LIMIT 100`
  );
  res.json({
    entries: rows.map((r) => ({
      id: r.id,
      admin: r.admin_label,
      action: r.action,
      detail: r.detail,
      at: r.created_at,
    })),
  });
});

module.exports = router;