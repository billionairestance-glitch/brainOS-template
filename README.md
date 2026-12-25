# BrainOS

A second brain for your business. Calls, notes, clients, tasks and offers live in one place, and you can ask it anything. Every answer shows the notes it came from.

It is an empty shell: you connect it to your own Supabase project, and your data stays there. Nobody else can see it, including whoever gave you this copy.

## What it does

- **Remembers your calls.** Paste a transcript, or connect Fathom and recordings arrive by themselves, with a summary, decisions and action items.
- **Answers questions.** "What did we agree with Acme about pricing?" gets an answer with links to the source notes, or "Not found in your notes".
- **Prepares you.** One click gives you a brief before a client call: open items, past decisions and the offers that fit.
- **Keeps your to-dos.** Your action items from calls become tasks. Projects get a timeline.
- **Writes digests.** A short one every night, and a weekly review every Monday morning.
- **Shows the whole picture.** A map of clients, people, calls, offers and tasks, and how they connect.
- **Works with AI employees.** Grok bots can read what you allow, log their work, and wait for your approval.

It is made for one person: the first account becomes the owner, and sign-ups close after that. Search by meaning works best in English.

## What you need

| | Cost |
|---|---|
| A [GitHub](https://github.com) account, for your copy | Free |
| A [Supabase](https://supabase.com) account, for the database and server functions | Free plan is enough to start |
| A [Gemini API key](https://aistudio.google.com/apikey), for summaries and answers | Free plan is enough to start |
| [Node.js](https://nodejs.org) 22 or newer, on your computer | Free |
| Optional: Fathom (call recordings), Grok (AI employees) | See their sites |

> On Gemini's free plan, Google may use what you send to improve its products, and people may read it. Use a paid key for confidential client calls.

## Set it up

**Using Claude Code?** Open your copy in it and paste the text from [SETUP-PROMPT.md](SETUP-PROMPT.md). It does the technical steps with you.

By hand, it goes like this:

### 1. Get your copy

Press **Use this template → Create a new repository** on GitHub, then clone it to your computer and open a terminal in its folder.

Private or public both work. To publish the site with GitHub Pages later, a private repository needs a paid GitHub plan.

### 2. Create your database

1. In [Supabase](https://supabase.com/dashboard), create a new project. Keep the database password somewhere safe.
2. Copy your project ref: the 20 letters in the project's address, `https://<your-project-ref>.supabase.co`.
3. In the terminal, run these one by one:

```bash
npx supabase@3 login
npx supabase@3 link --project-ref <your-project-ref>
npx supabase@3 db push --remote
```

The last one builds all the tables. Say yes when it lists 10 files.

### 3. Fill in your settings

Open `hud/brain.config.ts`. It is the only file you need to edit: app name, your name, time zone, logo, project URL and publishable key. The file says where to find each one.

> Use the **publishable** key. Never put a secret or `service_role` key in this file. The app refuses to start with one.

### 4. Create your account

```bash
cd hud
npm ci
npm run dev
```

Open http://localhost:3000 and create your account. Two things to know:

- **Do this before you publish the site.** The first person to sign in becomes the owner.
- **Use the email of your Supabase account.** Supabase's own mail service only writes to members of your Supabase team. The sign-up page explains what to do if nothing arrives.

### 5. Follow the Setup page

It opens after your first sign-in. It walks you through the server functions and the Gemini key, then Fathom, the automation password and Grok bots if you want them. Each step ticks itself when it works.

Keys go straight into Supabase, never into this app or its code.

### 6. Put it online (optional)

1. Commit and push your changes. `brain.config.ts` is safe to publish: the publishable key only names your project, and the database checks who is asking.
2. On GitHub, open **Settings → Pages** and set **Source** to **GitHub Actions**.
3. Open **Actions → Deploy web app to GitHub Pages → Run workflow**. The address appears when it finishes.
4. In Supabase, open **Authentication → URL Configuration** and set **Site URL** to that address, so links in emails lead there.

Any other host for static files works too: run `npm run build:pages` in `hud/` and upload the folder `hud/out`.

## If something goes wrong

| What you see | What to do |
|---|---|
| "... is not set up yet" | `hud/brain.config.ts` is missing something. The screen lists what. Restart `npm run dev` after you change it |
| "Set up the database first" | Step 2.3 has not run, or it ran on another project |
| "Your Supabase project doesn't answer" | Check the URL in `brain.config.ts`, and that the project is not paused in Supabase |
| "This belongs to someone else" | Another account is the owner. Sign in with that one |
| The Setup page says the functions don't answer | Run the command shown there, then press **Check again** |
| AI paused, or "free quota reached" | The free Gemini quota is used up for today. Notes are still saved, and the nightly job catches up |
| `db push` asks to connect to a local database | You left out `--remote` |

More: [Daily use → Troubleshooting](docs/daily-use.md#troubleshooting).

## Your data and keys

- Everything is stored in your own Supabase project. Row-level security lets only the owner read it.
- Text is sent to Google Gemini for summaries, tags, briefs and answers. Search by meaning runs inside Supabase.
- Passwords and API keys that slip into a note or transcript are replaced with `[REDACTED_SECRET]` before anything is saved. It catches common patterns, not everything, so don't paste secrets on purpose.

## Learn more

- [Daily use](docs/daily-use.md): the routine, capturing from other tools, AI employees
- [Technical reference](docs/reference.md): pages, tables, functions, schedules, tests

Your copy is yours: it does not update itself when this template changes.
