const router = require('express').Router();
const { z } = require('zod');
const db = require('../db');
const { requireAuth, requireRole } = require('../auth');
const { audit } = require('../audit');
const { UUID, SLUG, wantsAll, firstIssue, setClause, nextOrder, slugTaken } = require('../content-utils');

// Learn content: articles and trusted sources. Anyone signed in can read; only admins can change it.
router.use(requireAuth);
const admins = requireRole('admin');

// ---- Articles -------------------------------------------------------------------------------

const articleShape = (r) => ({
  id: r.id,
  slug: r.slug,
  title: r.title,
  minutes: r.minutes,
  body: r.body,
  published: r.published,
  sort_order: r.sort_order,
  updated_at: r.updated_at,
});

const articleFields = {
  slug: z.string().trim().toLowerCase().max(60).regex(SLUG, 'Use lowercase letters, numbers and dashes for the short name'),
  title: z.string().trim().min(1, 'Add a title').max(120),
  minutes: z.number().int().min(1, 'Reading time must be 1 to 60 minutes').max(60, 'Reading time must be 1 to 60 minutes'),
  body: z.string().max(8000, 'The article is too long (8000 characters at most)'),
  published: z.boolean(),
  sort_order: z.number().int().min(0).max(100000),
};
const articleCreate = z.object({
  ...articleFields,
  published: articleFields.published.default(true),
  sort_order: articleFields.sort_order.optional(),
});
const articleUpdate = z.object(articleFields).partial().refine((d) => Object.keys(d).length > 0, 'Nothing to change');

router.get('/articles', async (req, res) => {
  const where = wantsAll(req) ? '' : 'WHERE published = true';
  const { rows } = await db.query(`SELECT * FROM content_articles ${where} ORDER BY sort_order ASC, created_at ASC`);
  res.json({ articles: rows.map(articleShape) });
});

router.get('/articles/:slug', async (req, res) => {
  const { rows } = await db.query(`SELECT * FROM content_articles WHERE slug = $1`, [String(req.params.slug).toLowerCase()]);
  const a = rows[0];
  if (!a || (!a.published && !wantsAll(req))) return res.status(404).json({ error: 'Article not found' });
  res.json({ article: articleShape(a) });
});

router.post('/articles', admins, async (req, res) => {
  const r = articleCreate.safeParse(req.body);
  if (!r.success) return res.status(400).json({ error: firstIssue(r, 'Invalid article') });
  const d = r.data;
  if (await slugTaken(d.slug)) return res.status(409).json({ error: 'That short name is already used' });
  const order = d.sort_order ?? (await nextOrder('content_articles'));
  const { rows } = await db.query(
    `INSERT INTO content_articles (slug, title, minutes, body, published, sort_order)
     VALUES ($1, $2, $3, $4, $5, $6) RETURNING *`,
    [d.slug, d.title, d.minutes, d.body, d.published, order]
  );
  await audit(req, 'article_created', d.slug);
  res.status(201).json({ article: articleShape(rows[0]) });
});

router.patch('/articles/:id', admins, async (req, res) => {
  if (!UUID.test(req.params.id)) return res.status(404).json({ error: 'Article not found' });
  const r = articleUpdate.safeParse(req.body);
  if (!r.success) return res.status(400).json({ error: firstIssue(r, 'Invalid article') });
  if (r.data.slug && (await slugTaken(r.data.slug, req.params.id))) {
    return res.status(409).json({ error: 'That short name is already used' });
  }
  const { sql, params } = setClause(r.data);
  const { rows } = await db.query(`UPDATE content_articles SET ${sql} WHERE id = $1 RETURNING *`, [req.params.id, ...params]);
  if (!rows[0]) return res.status(404).json({ error: 'Article not found' });
  await audit(req, 'article_updated', rows[0].slug);
  res.json({ article: articleShape(rows[0]) });
});

router.delete('/articles/:id', admins, async (req, res) => {
  if (!UUID.test(req.params.id)) return res.status(404).json({ error: 'Article not found' });
  const { rows } = await db.query(`DELETE FROM content_articles WHERE id = $1 RETURNING slug`, [req.params.id]);
  if (!rows[0]) return res.status(404).json({ error: 'Article not found' });
  await audit(req, 'article_deleted', rows[0].slug);
  res.json({ ok: true });
});

// ---- Sources --------------------------------------------------------------------------------

const sourceShape = (r) => ({ id: r.id, title: r.title, url: r.url, sort_order: r.sort_order });

const sourceFields = {
  title: z.string().trim().min(1, 'Add a title').max(120),
  url: z
    .string()
    .trim()
    .max(500)
    .refine((u) => {
      try {
        return ['http:', 'https:'].includes(new URL(u).protocol);
      } catch {
        return false;
      }
    }, 'Enter a full web address starting with https://'),
  sort_order: z.number().int().min(0).max(100000),
};
const sourceCreate = z.object({ ...sourceFields, sort_order: sourceFields.sort_order.optional() });
const sourceUpdate = z.object(sourceFields).partial().refine((d) => Object.keys(d).length > 0, 'Nothing to change');

async function urlTaken(url, exceptId) {
  const { rows } = await db.query(`SELECT id FROM content_sources WHERE url = $1`, [url]);
  return rows.some((r) => r.id !== exceptId);
}

router.get('/sources', async (_req, res) => {
  const { rows } = await db.query(`SELECT * FROM content_sources ORDER BY sort_order ASC, created_at ASC`);
  res.json({ sources: rows.map(sourceShape) });
});

router.post('/sources', admins, async (req, res) => {
  const r = sourceCreate.safeParse(req.body);
  if (!r.success) return res.status(400).json({ error: firstIssue(r, 'Invalid source') });
  const d = r.data;
  if (await urlTaken(d.url)) return res.status(409).json({ error: 'That link is already listed' });
  const order = d.sort_order ?? (await nextOrder('content_sources'));
  const { rows } = await db.query(
    `INSERT INTO content_sources (title, url, sort_order) VALUES ($1, $2, $3) RETURNING *`,
    [d.title, d.url, order]
  );
  await audit(req, 'source_created', d.title);
  res.status(201).json({ source: sourceShape(rows[0]) });
});

router.patch('/sources/:id', admins, async (req, res) => {
  if (!UUID.test(req.params.id)) return res.status(404).json({ error: 'Source not found' });
  const r = sourceUpdate.safeParse(req.body);
  if (!r.success) return res.status(400).json({ error: firstIssue(r, 'Invalid source') });
  if (r.data.url && (await urlTaken(r.data.url, req.params.id))) {
    return res.status(409).json({ error: 'That link is already listed' });
  }
  const { sql, params } = setClause(r.data);
  const { rows } = await db.query(`UPDATE content_sources SET ${sql} WHERE id = $1 RETURNING *`, [req.params.id, ...params]);
  if (!rows[0]) return res.status(404).json({ error: 'Source not found' });
  await audit(req, 'source_updated', rows[0].title);
  res.json({ source: sourceShape(rows[0]) });
});

router.delete('/sources/:id', admins, async (req, res) => {
  if (!UUID.test(req.params.id)) return res.status(404).json({ error: 'Source not found' });
  const { rows } = await db.query(`DELETE FROM content_sources WHERE id = $1 RETURNING title`, [req.params.id]);
  if (!rows[0]) return res.status(404).json({ error: 'Source not found' });
  await audit(req, 'source_deleted', rows[0].title);
  res.json({ ok: true });
});

module.exports = router;
