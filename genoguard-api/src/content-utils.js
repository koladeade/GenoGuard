// Helpers shared by the content and assessment routes.
const db = require('./db');

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const SLUG = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;

// Admins can pass ?all=true to also see unpublished items (for the editor).
const wantsAll = (req) => req.user.role === 'admin' && ['true', '1'].includes(String(req.query.all));

const firstIssue = (r, fallback) => r.error.issues[0]?.message || fallback;

// Builds "a = $2, b = $3, updated_at = now()" from the fields that were sent; $1 is the row id.
// Keys come from zod schemas, never from the request directly.
function setClause(data) {
  const keys = Object.keys(data);
  return {
    sql: [...keys.map((k, i) => `${k} = $${i + 2}`), 'updated_at = now()'].join(', '),
    params: keys.map((k) => data[k]),
  };
}

// Next sort position at the end of a list. `where` is a fixed SQL fragment using $1.
async function nextOrder(table, where = '', params = []) {
  const { rows } = await db.query(`SELECT COALESCE(MAX(sort_order), 0) AS n FROM ${table} ${where}`, params);
  return Number(rows[0].n) + 1;
}

// Article and assessment slugs are both used as usage-log items, so they must not collide.
async function slugTaken(slug, exceptId) {
  const a = await db.query(`SELECT id FROM content_articles WHERE slug = $1`, [slug]);
  const s = await db.query(`SELECT id FROM assessments WHERE slug = $1`, [slug]);
  return [...a.rows, ...s.rows].some((r) => r.id !== exceptId);
}

// Is this the slug of an article or assessment in the database? Used to validate usage events.
async function learningItemExists(slug) {
  const a = await db.query(`SELECT 1 FROM content_articles WHERE slug = $1`, [slug]);
  if (a.rows.length) return true;
  const s = await db.query(`SELECT 1 FROM assessments WHERE slug = $1`, [slug]);
  return s.rows.length > 0;
}

module.exports = { UUID, SLUG, wantsAll, firstIssue, setClause, nextOrder, slugTaken, learningItemExists };
