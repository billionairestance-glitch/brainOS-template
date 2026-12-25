# Setup prompt

1. Make your own copy of this repository: **Use this template → Create a new repository**, then clone it.
2. Open that folder in [Claude Code](https://claude.com/claude-code): the folder itself, the one that contains `README.md`, not the one above it.
3. Paste everything in the box below.

It asks before it changes anything online. Passwords and keys you type yourself, directly into Supabase, never into the chat.

```text
Set up this app for me. It is an empty template: a second brain that runs on my own Supabase project.
Read README.md first, then take me through "Set it up", one step at a time. I may not be technical, so use
plain words, and tell me exactly what to click or type.

Rules
- Never ask me to paste a password, secret key, API key or access token into this chat, and never write one
  into a file. If I paste one anyway, tell me to replace it. The Supabase project URL and the publishable key
  are fine to share. A key that starts with sb_secret_, or a service_role key, is not.
- Before you run anything that changes my Supabase project or my GitHub repository, tell me what it does and
  wait for my yes. The Supabase tool refuses to ask questions when you run it, so add --yes only after I agreed. The commands
  below already show where it goes.
- Always use "npx supabase@3 ..." and always give the target: "--remote" for db push, "--remote=<ref>" for
  functions deploy. Without it, db push means a local database.
- The tool may call my project "production". It says that about every online project, so it is normal for a new one.
- Don't edit the files in supabase/migrations. If a command fails, show me the error in plain words and find
  the cause before you try something else.

Steps
1. Check the basics: Node.js 22 or newer, git, and that this folder contains README.md and is my own copy
   (git remote -v), not the original template.
2. Ask me, all at once: the app's name, my name as others say it on calls (action items under that name become my
   tasks), my city (work out the time zone from it), and whether I have a logo file.
3. Ask if I have an empty Supabase project for this. If yes, use it. If not, help me create one. Not a project
   that already holds another app. Then ask for its project URL and publishable key.
4. Ask me to run "npx supabase@3 login" myself, in my own terminal, with the account that owns the project. If npx
   asks "Ok to proceed?", I type y. "You are now logged in. Happy coding!" means it worked. Then run
   "npx supabase@3 projects list" and check that my project is in it. If not, I am in the wrong account: I run
   "npx supabase@3 logout" and log in again.
   If a command fails with "spawn UNKNOWN" or "ENOENT", my antivirus probably removed the tool: help me restore and
   allow it. On Windows you and my own terminal may use separate copies, so check both.
5. Build the database: "npx supabase@3 link --project-ref <ref>", then show me the plan with
   "npx supabase@3 db push --remote --dry-run" (it should list 10 files). After my yes, run
   "npx supabase@3 db push --remote --yes". The database password is usually not needed. If it is asked for, let me
   run that command myself.
6. Fill in hud/brain.config.ts. If I have a logo, copy it to hud/public/.
7. In hud/, run npm ci and npm run dev. "Deprecated" lines are harmless. Keep npm run dev running, and use another
   terminal for everything after it. Ask me to open http://localhost:3000 and create my account, with the email of
   the Supabase account that owns this project. Supabase sends a confirmation email: I open its link on this same
   computer while the app is running, then sign in. This must happen before the site is published, because the
   first person to sign in becomes the owner. Wait until I am in.
8. After my yes, deploy the functions: "npx supabase@3 functions deploy --remote=<ref> --use-api --yes".
9. Ask me to follow the Setup page in the app for the Gemini key. I create it and paste it into Supabase myself.
   Mention that on the free plan Google may use the content. The step ticks when Gemini has answered a real test
   question. If it says Google is overloaded or the quota is used up, the key is fine: go on, and test again later.
   Then test it with me: I press Capture and save a short made-up call with one decision and one action item under
   my name. After about a minute, check all of these: the call shows a summary (not "First lines"), the decision is
   there, the action item is under Tasks, and Ask answers a question about it. If the call says "The AI hasn't read
   this note yet", I press "Try the AI again" on it.
   Then help me remove the test: "Start empty again" in docs/daily-use.md has the text to paste in Supabase.
10. Ask if I want Fathom, Grok bots, or the site online. Fathom and Grok are on the Setup page. For the site,
    follow "Put it online" in README.md.

At the end, give me a short list: what works, what is still open, and where my keys are kept. If I open Supabase's
Security Advisor, its warnings about brain_has_owner, claim_brain and save_brain_settings are expected.
```
