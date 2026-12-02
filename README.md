# Neutro

A team drops its `.md` knowledge in, and anyone in the org can ask across it and
get a **cited** answer instead of interrupting the person who wrote it.

Rails 8 + Hotwire, Postgres with `pgvector` via `neighbor`, solid_queue for
ingestion and embedding. Multi-tenant by subdomain.

## Setup

```bash
cp .env.example .env      # then fill in OPENROUTER_API_KEY
bundle install
bin/rails db:prepare
bin/rails db:seed         # dev login: test@neutro.test / password123
bin/dev                   # http://acme.lvh.me:3000
```

Postgres needs the `vector` extension available. The migrations enable it.

## Which AI vendor is used

Not an environment variable. It is a row, so it changes without a deploy:

```bash
bin/rails runner 'Setting.ai_default_provider = "gemini"'
```

| Vendor | What it is |
| --- | --- |
| `openrouter` | Default. One upstream for every model, one bill. |
| `gemini` | Straight to Google. The fallback. |
| `fake` | Seeded vectors and a canned answer. No network, no spend. |

Two rules the code enforces rather than documents. A test run always resolves to
`fake`, whatever the row or the shell says, so the suite can never reach a billed
vendor or mint a real key. And an account that pins its own vendor in `ai_config`
beats the setting, because switching vendors under an account invalidates the
vectors it already stored.

Keys live in `.env` (dev) and Kamal secrets (deployed), one variable per vendor,
so several can sit side by side. `OPENROUTER_PROVISIONING_KEY` is separate and
deployment-only: it mints one key per account with its own monthly allowance, and
it can create and delete keys across the whole organization.

### Chunking, also rows

Chunk size and the character-per-token estimate are rows too, read per call, so a
different size needs no deploy:

```bash
bin/rails runner 'Setting.chunk_max_tokens = 768'
```

| Row | Default | |
| --- | --- | --- |
| `chunk_max_tokens` | 512 | A target, not a guarantee. `Chunker` only splits between paragraphs, so a paragraph longer than this is left whole |
| `chunk_chars_per_token` | 4 | The divisor `token_count` is estimated from |

Both refuse zero or less, because the divisor would divide by zero on every embed.
Either one only affects documents embedded afterwards, so rebuild search from
Settings to apply it to what is already stored.

## Importing from Google Drive

Besides uploading files, an admin can connect one Drive folder per organization at `/drive`, browse
it in the app, and import what is inside it. The list on the page is what gets imported, so nothing
arrives unseen.

| | |
| --- | --- |
| Read | Google Docs (exported to Markdown), `.md`, `.pdf` |
| Left out | everything else in the folder, listed by name so you can see it was skipped |
| Not visited | subfolders. Browse into one and import it separately |

The import runs once, when the button is pressed. There is no schedule, and re-importing is how a
folder that has moved on is brought up to date. A sync would put next week's files in front of
readers before anyone had looked at them.

A document that arrives this way is readable by everyone in the org, like an uploaded one, whatever
it is shared with in Drive. The folder is vouched for by whoever connected it, which is why
connecting and browsing are both admin-only. Disconnecting leaves imported documents in place.

Renaming a file in Drive and importing again produces a second document, because a document is
identified as `drive/<file-id>/<name>`.

Setup is on the same Google OAuth client as sign-in: add the `drive.readonly` scope and a second
redirect URI, `http://lvh.me:3000/drive/callback` in development. That callback is on the apex host
rather than an org subdomain because Google matches one registered URI for every tenant.

## Teams

A team says **whose** knowledge a document is, not who may read it. Everyone in the
org retrieves everything, because the point is marketing getting an answer out of
engineering's documents. Deleting a team leaves its documents in place, unowned.

There is a test asserting that two documents owned by two teams both reach a reader
in neither, so a team filter cannot be added to retrieval without failing it.

## Usage

`account_meters` holds one row per account, metric and period: tokens by the month,
questions by the day. A new metric is a row, not a migration.

Nothing in the app refuses a question. Each account answers on its own upstream key,
whose limit caps the spending, and its 402 is the only stop. Until
`ProvisionAccountKey` is wired into signup an account without a key of its own
answers on the deployment's, which is what `bin/rails neutro:usage` reports.

## Tests

```bash
bin/rails test                          # everything
bin/rails test test/services/actions    # one directory
bundle exec rubocop
```

## Retrieval quality

The suite runs on seeded fake vectors, so it proves the plumbing and nothing
about whether search is any good. That number comes from the golden set, which
has its own committed corpus:

```bash
bin/rails neutro:golden_corpus
bin/rails "neutro:eval[golden]"
```

Rank-1 and MRR are the headline. Hit-at-k saturates on a corpus this size and
cannot fail. Point it at a real account instead (`neutro:eval[acme]`) to gauge a
deployment rather than catch a regression.

## Deployment

Kamal, see `config/deploy.yml`. Secrets are listed in `.kamal/secrets` and read
from the deploying machine's environment.
