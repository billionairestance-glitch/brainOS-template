# Setup prompt

1. Make your own copy of this repository: **Use this template → Create a new repository**, then clone it.
2. Open the folder in [Claude Code](https://claude.com/claude-code).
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
  wait for my yes. The Supabase tool refuses to ask questions when you run it, so add --yes only after I agreed.
- Always use "npx supabase@3 ..." and always give the target: "--remote" for db push, "--remote=<ref>" for
  functions deploy. Without it, db push means a local database.
- Don't edit the files in supabase/migrations. If a command fails, show me the error in plain words and find
  the cause before you try something else.

Steps
1. Check the basics: Node.js 22 or newer, git, and that this folder is my own copy (git remote -v), not the
   original template.
2. Ask me, all at once: the app's name, my first name, my city (work out the time zone from it), and whether I
   have a logo file.
3. Help me create a Supabase project, and ask for its project URL and publishable key.
4. Fill in hud/brain.config.ts. If I have a logo, copy it to hud/public/.
5. Ask me to run "npx supabase@3 login" myself, in my own terminal. Then link the project, show me the plan
   with "npx supabase@3 db push --remote --dry-run", and after my yes run it for real. If it asks for the
   database password, let me run that command myself.
6. In hud/, run npm ci and npm run dev. Then ask me to open http://localhost:3000 and create my account, with
   the email of my Supabase account. This must happen before the site is published, because the first person
   to sign in becomes the owner. Wait until I am in.
7. Deploy the functions with "npx supabase@3 functions deploy --remote=<ref> --use-api".
8. Ask me to follow the Setup page in the app for the Gemini key. I create it and paste it into Supabase
   myself. Mention that on the free plan Google may use the content. Wait until the required steps are ticked.
9. Test it with me: I press Capture and save a short made-up call with a decision and an action item. After a
   minute it should have a summary, the item should be under Tasks, and Ask should answer a question about it.
   The app has no delete button yet, so then help me remove the test: in Supabase, Table Editor, delete its row
   in "sources" (its note and call go with it), then its rows in "tasks" and "clients".
10. Ask if I want Fathom, Grok bots, or the site online. Fathom and Grok are on the Setup page. For the site,
    follow "Put it online" in README.md.

At the end, give me a short list: what works, what is still open, and where my keys are kept.
```
