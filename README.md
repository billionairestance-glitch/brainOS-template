# BrainOS

A second brain for your business. Calls, notes, clients, tasks and offers live in one place, and you can ask it anything. Every answer shows the notes it came from.

It is an empty shell: you connect it to your own Supabase project, and your data stays there. Nobody else can see it, including whoever gave you this copy.

## What changes when you have BrainOS

**Your whole business in one brain, and a team of AI employees that works from it.**

- **You'll never lose a detail again.** Every promise, decision and idea from every call is there when you need it, even a year later.
- **You'll sell more to the clients you already have.** Your calls get matched with your offers and frameworks, so you always know what each client needs next and why they'd say yes.
- **You'll make decisions with your whole business behind you.** Stop guessing. Ask anything and get an answer from your own calls, clients and numbers you've talked about, with the proof attached.
- **You'll be the most prepared person on every call.** One click, and you know what's open, what was agreed and what to offer.
- **You'll stop dropping the ball.** What you promise on a call lands on your to-do list, so clients get what you said they'd get.
- **You'll grow without growing your payroll.** Hand process after process to AI employees, so your next hire doesn't have to be a person.
- **You'll run a whole company from one screen.** Your AI employees are organized into departments, all working from the same knowledge. You see what everyone is doing, and they come to you for approval.
- **You'll start every week knowing where you stand.** Your week is reviewed and waiting for you on Monday morning.
- **You'll finally see your business as a whole.** Every client, call, offer and task on one living galaxy, with the connections you'd otherwise miss.

It is made for one person: the first account becomes the owner, and sign-ups close after that. Search by meaning works best in English.

## What you need

| | Cost |
|---|---|
| A [GitHub](https://github.com) account, for your copy | Free |
| A [Supabase](https://supabase.com) account, for the database and server functions | Free plan is enough to start |
| A [Gemini API key](https://aistudio.google.com/apikey), for summaries and answers | Free plan is enough to start |
| [Node.js](https://nodejs.org) 22 or newer and [Git](https://git-scm.com), on your computer | Free |
| Optional: Fathom (call recordings), Grok (AI employees) | See their sites |

> On Gemini's free plan, Google may use what you send to improve its products, and people may read it. Use a paid key for confidential client calls.

## Set it up

**Using Claude Code?** Open the folder of your copy in it (the folder itself, not the one above it) and paste the text from [SETUP-PROMPT.md](SETUP-PROMPT.md). It does the technical steps with you.

By hand, it goes like this:

### 1. Get your copy

Press **Use this template → Create a new repository** on GitHub, then clone it to your computer and open a terminal in its folder.

Private or public both work. To publish the site with GitHub Pages later, a private repository needs a paid GitHub plan.

### 2. Create your database

1. In [Supabase](https://supabase.com/dashboard), create a new project, or use one you have that is still empty. Don't use a project that already holds another app: its tables could clash. Keep the database password somewhere safe. You may never be asked for it.
2. Copy your project ref: the 20 letters in the project's address, `https://<your-project-ref>.supabase.co`.
3. In the terminal, sign in. Your browser opens; use the account that owns the project:

```bash
npx supabase@3 login
npx supabase@3 projects list
```

"You are now logged in. Happy coding!" means it worked. Your project must be in the list. If it isn't, you are signed in to another account: run `npx supabase@3 logout`, then log in again.

4. Connect this folder to your project, look at the plan, then build the database:

```bash
npx supabase@3 link --project-ref <your-project-ref>
npx supabase@3 db push --remote --dry-run
npx supabase@3 db push --remote
```

The dry run changes nothing and should list 10 files. The last command builds all the tables; say yes when it asks.

Good to know: the first time, npx may ask "Ok to proceed?". Type `y`. The tool may call your project "production". It says that about every online project, also a brand-new or test one.

### 3. Fill in your settings

Open `hud/brain.config.ts`. It is the only file you need to edit: app name, your name, time zone, logo, project URL and publishable key. The file says where to find each one. Write your name as others say it on calls: action items under that name become your tasks.

> Use the **publishable** key. Never put a secret or `service_role` key in this file. The app refuses to start with one.

### 4. Create your account

```bash
cd hud
npm ci
npm run dev
```

`npm run dev` keeps running: leave that terminal open while you use the app, and open a second one for other commands. A few "deprecated" lines during `npm ci` are harmless.

Open http://localhost:3000 and create your account. Three things to know:

- **Do this before you publish the site.** The first person to sign in becomes the owner.
- **Use the email of the Supabase account that owns this project.** Supabase's own mail service only writes to members of that project's team. The sign-up page explains what to do if nothing arrives.
- **Open the link in the confirmation email on the same computer,** while the app is running. It leads to http://localhost:3000. Then sign in.

### 5. Follow the Setup page

It opens after your first sign-in. It walks you through the server functions and the Gemini key, then Fathom, the automation password and Grok bots if you want them. Each step ticks itself when it works. For Gemini that means it answered a real test question, not only that the key was accepted.

Keys go straight into Supabase, never into this app or its code.

Then try it: press **Capture** and save a short made-up call with one decision and one action item under your name. After about a minute the call has a summary and the decision, and the item is under **Tasks**. If the call still says "The AI hasn't read this note yet", press **Try the AI again** on it. To remove your test, see [Start empty again](docs/daily-use.md#start-empty-again).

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
| "Set up the database first" | Step 2.4 has not run, or it ran on another project |
| "Your Supabase project doesn't answer" | Check the URL in `brain.config.ts`, and that the project is not paused in Supabase |
| "This belongs to someone else" | Another account is the owner. Sign in with that one |
| The Setup page says the functions don't answer | Run the command shown there, then press **Check again** |
| "The AI hasn't read this note yet" | Wait a minute, then press **Try the AI again** on the note. The nightly job also retries by itself. Until then the note shows its first lines instead of a summary |
| "Gemini is busy" | Google's AI is overloaded. Your key is fine: try again later. If it happens often, use a lighter model: add a secret named `GEMINI_MODEL` in Supabase, next to the key, with a name from [Google's list](https://ai.google.dev/gemini-api/docs/models) |
| AI paused, or "free quota reached" | The free Gemini quota is used up for today. It resets at midnight Pacific time. Notes are still saved, and the nightly job catches up |
| `spawn UNKNOWN` or `ENOENT` when you run `npx supabase` | Your antivirus probably removed the tool. Look in its quarantine, restore the file and allow it. On Windows, the Claude app and your own terminal can each have their own copy, so restoring one doesn't repair the other: check both |
| Your project is missing, or "access denied" from `npx supabase` | You are signed in to another Supabase account. Run `npx supabase@3 logout`, then `login`, then `projects list` |
| Supabase's Security Advisor warns about `brain_has_owner`, `claim_brain` and `save_brain_settings` | Expected. They must be callable: the first tells the sign-in page if there is an owner, the other two check who is asking. The note about `agent_key_usage` is also intended: nobody may read that table |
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
