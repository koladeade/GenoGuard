require('dotenv').config();
const fs = require('fs');
const path = require('path');
const db = require('./db');

// Applied in order. Every file is safe to re-run.
const FILES = ['schema.sql', 'schema_content.sql'];

(async () => {
  for (const file of FILES) {
    await db.query(fs.readFileSync(path.join(__dirname, '..', file), 'utf8'));
    console.log(`Applied ${file}`);
  }
  await db.pool.end();
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
