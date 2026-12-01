-- GenoGuard learning content and assessments. Safe to re-run (npm run migrate applies it after schema.sql).
-- Admins manage everything here from the app. The seed at the bottom runs once only, so content an admin
-- edits or deletes is never put back by a later migrate.
--
-- Article bodies use a small markdown subset, one block per paragraph (blocks are separated by a blank line):
--   ## Heading
--   - bullet item          (one per line, consecutive lines form one list)
--   > Note                 (shown in a highlighted box)
--   anything else          (a paragraph)

CREATE TABLE IF NOT EXISTS content_articles (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  slug       text NOT NULL UNIQUE,                     -- lowercase-with-dashes, also the usage log item
  title      text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
  minutes    smallint NOT NULL DEFAULT 3 CHECK (minutes BETWEEN 1 AND 60),
  body       text NOT NULL DEFAULT '',
  published  boolean NOT NULL DEFAULT true,
  sort_order int NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS content_articles_order ON content_articles(sort_order, created_at);

CREATE TABLE IF NOT EXISTS content_sources (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title      text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
  url        text NOT NULL UNIQUE,
  sort_order int NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS assessments (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  slug        text NOT NULL UNIQUE,                    -- also the usage log item when it is opened
  title       text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
  description text NOT NULL DEFAULT '',
  published   boolean NOT NULL DEFAULT true,
  sort_order  int NOT NULL DEFAULT 0,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now()
);

-- Rating questions. key is a short stable name used in exports.
CREATE TABLE IF NOT EXISTS assessment_questions (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  assessment_id uuid NOT NULL REFERENCES assessments(id) ON DELETE CASCADE,
  key           text NOT NULL,
  prompt        text NOT NULL CHECK (char_length(prompt) BETWEEN 1 AND 500),
  scale_min     smallint NOT NULL DEFAULT 1,
  scale_max     smallint NOT NULL DEFAULT 5,
  low_label     text NOT NULL DEFAULT '',
  high_label    text NOT NULL DEFAULT '',
  sort_order    int NOT NULL DEFAULT 0,
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now(),
  CHECK (scale_max > scale_min AND scale_max - scale_min <= 10),
  UNIQUE (assessment_id, key)
);
CREATE INDEX IF NOT EXISTS assessment_questions_order ON assessment_questions(assessment_id, sort_order);

-- An assessment with submissions cannot be deleted (the API refuses), so research data is kept.
CREATE TABLE IF NOT EXISTS assessment_submissions (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  assessment_id uuid NOT NULL REFERENCES assessments(id) ON DELETE CASCADE,
  user_id       uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS assessment_submissions_lookup ON assessment_submissions(assessment_id, created_at);
CREATE INDEX IF NOT EXISTS assessment_submissions_user ON assessment_submissions(user_id);

-- question_key is copied in so answers stay readable if a question is later deleted.
CREATE TABLE IF NOT EXISTS assessment_answers (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  submission_id uuid NOT NULL REFERENCES assessment_submissions(id) ON DELETE CASCADE,
  question_id   uuid REFERENCES assessment_questions(id) ON DELETE SET NULL,
  question_key  text NOT NULL,
  value         smallint NOT NULL
);
CREATE INDEX IF NOT EXISTS assessment_answers_submission ON assessment_answers(submission_id);
CREATE INDEX IF NOT EXISTS assessment_answers_question ON assessment_answers(question_id);

-- ---- One-time seed: the content that used to be hard-coded in the app ---------------------------

CREATE TABLE IF NOT EXISTS content_seed_runs (
  name   text PRIMARY KEY,
  ran_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO content_articles (slug, title, minutes, sort_order, body)
SELECT 'what-is-scd', 'What is sickle cell disease?', 3, 1,
'Sickle cell disease (SCD) is an inherited condition that affects haemoglobin, the part of red blood cells that carries oxygen around the body.

Healthy red blood cells are round and flexible. In SCD, many cells become hard and curved like a sickle. They can block small blood vessels, and they break down faster than the body can replace them.

## What it can cause

- Sudden, severe pain called a pain crisis, often in the back, chest, arms and legs
- Tiredness and paleness from anaemia
- Infections, especially in young children
- Swollen hands and feet
- Damage to organs over time, such as the lungs, kidneys and eyes, and a risk of stroke

## How someone gets it

You cannot catch sickle cell disease. It is inherited. A child has SCD when both parents pass on a sickle gene. A person who carries only one sickle gene (sickle cell trait) is usually healthy but can pass the gene on. The "Genotypes explained" article shows how this works.

## In Nigeria

Nigeria has more people living with SCD than any other country. The World Health Organization estimates that at least 150,000 babies are born with it in Nigeria every year, and researchers estimate that about one in three babies born with SCD worldwide is Nigerian. Exact numbers are hard to know because there is no national newborn screening.

## Living well with it

Treatment and regular care reduce complications and ease pain. A bone marrow transplant can cure some people, but it is not an option for everyone. Early diagnosis makes a big difference.

> This is general information, not medical advice. Talk to a doctor about your own care.'
WHERE NOT EXISTS (SELECT 1 FROM content_seed_runs WHERE name = 'content-v1')
ON CONFLICT (slug) DO NOTHING;

INSERT INTO content_articles (slug, title, minutes, sort_order, body)
SELECT 'genotypes', 'Genotypes explained', 4, 2,
'Your genotype is the pair of haemoglobin genes you inherited, one from each parent. A blood test (haemoglobin electrophoresis) shows it. It is different from your blood group.

## The common genotypes

- AA: normal haemoglobin. No sickle gene.
- AS: sickle cell trait. A carrier who is usually healthy and can pass on the S gene.
- AC: carries haemoglobin C. Usually healthy and can pass on the C gene.
- SS: sickle cell anaemia, the most common form of SCD.
- SC: another form of SCD. It is often milder than SS but can still cause serious problems.

## What children can inherit

In every pregnancy, each parent passes on one of their two genes by chance. Some examples:

- AS and AS: 25% chance of SS, 50% chance of AS, 25% chance of AA
- AS and SS: 50% chance of SS, 50% chance of AS
- AS and AC: 25% chance each of AA, AS, AC and SC
- SS and SS: every child has SS
- AA and any genotype: no child has SS (a child could still be AS or AC)

The chances are the same in every pregnancy. Earlier children do not change them. You can try any pair with the Test compatibility tool.

> Genotypes typed into the app are not checked. Only a lab test can confirm a genotype.'
WHERE NOT EXISTS (SELECT 1 FROM content_seed_runs WHERE name = 'content-v1')
ON CONFLICT (slug) DO NOTHING;

INSERT INTO content_articles (slug, title, minutes, sort_order, body)
SELECT 'test-before-marriage', 'Why test before marriage', 3, 3,
'Many families only learn their genotype after a child is born with sickle cell disease. Testing earlier gives couples time to understand the chances and plan.

## What testing tells you

A simple blood test shows your genotype. With your partner''s genotype, you can see the chance of sickle cell disease for each pregnancy.

## Why it helps

- Informed choices: you learn the chances before big decisions about marriage or children.
- Early care: a baby diagnosed early can start treatment, vaccines and check-ups that prevent many serious problems. Late diagnosis is linked to child deaths.
- Less fear: knowing is easier than guessing.
- Support: genetic counsellors can talk through your options with you.

## Two things to remember

- A result is not a verdict on a person. Having AS or SS is nothing to be ashamed of, and nobody should be treated badly because of it.
- The decision is yours. A counsellor can explain the chances and options, but they do not make the choice for you.

## How to get tested

Ask a hospital, clinic or laboratory for a haemoglobin electrophoresis test, or ask your doctor where to go. Partners can then compare results privately. Match by QR in this app lets two people share genotypes only when both agree.

> This is general information, not medical advice.'
WHERE NOT EXISTS (SELECT 1 FROM content_seed_runs WHERE name = 'content-v1')
ON CONFLICT (slug) DO NOTHING;

INSERT INTO content_articles (slug, title, minutes, sort_order, body)
SELECT 'pain-crisis', 'Managing a pain crisis at home', 4, 4,
'> This is general information. Follow the plan your own doctor gave you, and do not delay care if you are unsure.

## Start early

At the first signs of pain, act straight away. Do not wait for it to get severe.

- Rest somewhere calm and comfortable.
- Drink water steadily through the day.
- Apply gentle warmth to the painful area. Warm, not hot.
- Take the pain medicine your doctor prescribed, the way they told you to. Do not take medicines that were not prescribed for you.
- Keep your body warm. Avoid cold water, cold air and strong air conditioning.
- Log the pain in the Pain tab so you can show your doctor.

## Go to hospital straight away if you have

- Pain that is worse than usual or does not ease with your prescribed medicine
- A fever of 38.3°C (101°F) or higher
- Chest pain, fast or difficult breathing, or a painful cough
- Signs of a stroke: a drooping face, weakness or numbness in an arm or leg, trouble speaking, a sudden severe headache, or sudden loss of vision
- A swollen, hard belly, or sudden paleness with extreme tiredness, especially in children
- A painful erection lasting more than 2 hours

When you arrive, tell the staff that you have sickle cell disease and say your genotype. Bring a list of your medicines.

> In an emergency, go to the nearest hospital. Do not wait to see if it passes.'
WHERE NOT EXISTS (SELECT 1 FROM content_seed_runs WHERE name = 'content-v1')
ON CONFLICT (slug) DO NOTHING;

INSERT INTO content_sources (title, url, sort_order)
SELECT 'WHO fact sheet on sickle cell disease', 'https://www.who.int/news-room/fact-sheets/detail/sickle-cell-disease', 1
WHERE NOT EXISTS (SELECT 1 FROM content_seed_runs WHERE name = 'content-v1')
ON CONFLICT (url) DO NOTHING;

INSERT INTO content_sources (title, url, sort_order)
SELECT 'CDC guidance on sickle cell', 'https://www.cdc.gov/sickle-cell/', 2
WHERE NOT EXISTS (SELECT 1 FROM content_seed_runs WHERE name = 'content-v1')
ON CONFLICT (url) DO NOTHING;

-- Slug 'quiz' keeps usage logs continuous with the events recorded before content was dynamic.
INSERT INTO assessments (slug, title, description, sort_order)
SELECT 'quiz', 'Knowledge quiz', 'Two quick questions. There are no wrong answers.', 1
WHERE NOT EXISTS (SELECT 1 FROM content_seed_runs WHERE name = 'content-v1')
ON CONFLICT (slug) DO NOTHING;

INSERT INTO assessment_questions (assessment_id, key, prompt, scale_min, scale_max, low_label, high_label, sort_order)
SELECT a.id, 'intention',
       'How likely are you to get your genotype tested, or to encourage a partner or relative to?',
       1, 5, 'Not at all likely', 'Very likely', 1
FROM assessments a
WHERE a.slug = 'quiz' AND NOT EXISTS (SELECT 1 FROM content_seed_runs WHERE name = 'content-v1')
ON CONFLICT (assessment_id, key) DO NOTHING;

INSERT INTO assessment_questions (assessment_id, key, prompt, scale_min, scale_max, low_label, high_label, sort_order)
SELECT a.id, 'confidence',
       'How confident do you feel talking about genotype with a partner or family?',
       1, 5, 'Not at all confident', 'Very confident', 2
FROM assessments a
WHERE a.slug = 'quiz' AND NOT EXISTS (SELECT 1 FROM content_seed_runs WHERE name = 'content-v1')
ON CONFLICT (assessment_id, key) DO NOTHING;

INSERT INTO content_seed_runs (name) VALUES ('content-v1') ON CONFLICT (name) DO NOTHING;
