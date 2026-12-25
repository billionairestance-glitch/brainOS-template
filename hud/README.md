# The web app

Next.js, exported as static files. Settings are in `brain.config.ts`; setup is explained in the [README](../README.md).

```bash
npm ci
npm run dev          # http://localhost:3000
npm run typecheck && npm run lint
npm run build:pages  # static site in out/
```
