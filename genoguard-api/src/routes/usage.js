const router = require('express').Router();
const rateLimit = require('express-rate-limit');
const { z } = require('zod');
const db = require('../db');
const { requireAuth } = require('../auth');
const { SLUG, learningItemExists } = require('../content-utils');


router.use(requireAuth);

const limiter = rateLimit({
  windowMs: 60 * 1000,
  limit: 120,
  max: 120,
  keyGenerator: (req) => req.user.id,
  validate: false,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Too many requests' },
});

// learning_open items are the slug of an article or assessment that exists in the database
// (the seeded knowledge quiz has the slug 'quiz'). Names only: never text the user typed.
const eventSchema = z
  .object({
    event: z.enum(['compat_check', 'qr_match', 'learning_open']),
    item: z.string().trim().toLowerCase().max(60).regex(SLUG).optional(),
  })
  .refine((d) => (d.event === 'learning_open') === (d.item !== undefined), {
    message: 'Invalid event',
  });

router.post('/', limiter, async (req, res) => {
  const r = eventSchema.safeParse(req.body);
  if (!r.success) return res.status(400).json({ error: 'Invalid event' });
  if (r.data.item !== undefined && !(await learningItemExists(r.data.item))) {
    return res.status(400).json({ error: 'Invalid event' });
  }
  if (req.user.usage_logs_consent === true) {
    await db.query(`INSERT INTO usage_events (user_id, event, item) VALUES ($1, $2, $3)`, [
      req.user.id,
      r.data.event,
      r.data.item ?? null,
    ]);
  }
  res.status(204).end();
});


router.get('/', async (req, res) => {
  const { rows } = await db.query(`SELECT count(*) AS n FROM usage_events WHERE user_id = $1`, [req.user.id]);
  res.json({ count: Number(rows[0].n), consented: req.user.usage_logs_consent === true });
});


router.delete('/', async (req, res) => {
  await db.query(`DELETE FROM usage_events WHERE user_id = $1`, [req.user.id]);
  res.status(204).end();
});

module.exports = router;