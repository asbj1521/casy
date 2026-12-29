# CLAUDE.md

Guidance for Claude Code in this repository. It is loaded in every session, so it holds only what does damage when missed, and where to read the rest. **Adding to it:** a rule about one area goes in that area's doc; here only when it holds everywhere or breaks something, in a line or two.

## How to work

- Execute tools and commands without asking for permission first
- Prioritize methodical execution over speed; explain reasoning as you go
- Treat the user as a capable engineer; avoid over-explaining obvious concepts
- Explain code changes as you would to a junior engineer: clear, educational, thorough
- Commit on the feature branch whenever a step is done and checks pass; no need to ask
- Never merge into `main` (or push `main`) unless the user explicitly says so: it deploys to casy.app
- Provide critical, honest analysis; prioritize solution quality over convenience
- Ask clarifying questions when intent is ambiguous rather than assuming
- **The user's real account is only for looking:** never send a suggested event or an answer from it, on the phone or the signed-in iPhone 17 simulator; their friends get a notification. Opening Planlæg or the shared calendar with their real groups can send one too, to a friend whose calendar is over two days old (#309): ask the user first
- **The repo is public:** tests, evals, commits, sketches and docs use made-up people and groups, never the user's friends, groups or calendar
- **A background run is watched, not waited for:** beside every run of the app's tests, `npm run finish` included, `scripts/native/watch-ui-tests.sh` runs in a Monitor and tells of a failed or hanging test at once. Look at it then; if the run can't pass, stop it, tell the user, fix it and start it again, without being asked
- **Changed words on a screen:** search `ios/App/AppUITests` and `e2e/` for the old ones, and run the tests that have them before committing
- **Animation and gestures** are filmed on a simulator and looked at frame by frame before they are called done, and are finished only when the user has seen them on their phone
- **Finished app work goes on the user's phone** with `npm run phone`; never ask them to press Run in Xcode

## Copy

- No emojis, and no em or en dashes, in both Danish and English (`plan-ai` strips dashes from what the AI writes too)
- The site and the app are Danish by default with English beside it: every new piece of text needs both (`src/i18n/da.tsx` and `en.tsx`; the app's own strings, listed in `src/lib/parity/strings.test.ts`; Edge Function errors in English with a translation in `_shared/i18n.ts`)
- Apple's calendar is "Apple Calendar" / "Apple-kalender" and its account an "Apple account" / "Apple-konto" in all copy, Edge Function messages included; never "Apple iCloud Calendar" or "iCloud" as its name (code names and `/help/connect-icloud` keep "icloud")
- No text a person sees says "Casy" (the name rule below)

## What it is

**Casy** (short for Calendar Syncing; formerly Autodate, being renamed "Vi finder lige en dag") helps groups of people find dates that work for everyone: link your calendars, join a group, and it finds when everyone is free, suggests dates to vote on, and puts the agreed event in everyone's calendar. AI features build on Claude Haiku. Live at **https://casy.app**. The iPhone app is all Swift (#202); the website is a phone's (#273), kept for friends with Android, and a computer gets only the app's ad and the help and legal pages. What each page does today: `docs/architecture/overview.md`.

The Supabase project, folder and internal code names say "autodate" on purpose (board ids and links depend on them). The GitHub repo is `asbj1521/casy`; the old `Autodate` URLs redirect.

- **Website:** React 19, TypeScript, Vite, React Router v7, TanStack Query, Framer Motion, Tailwind with hand-built components (`src/components/ui/`), lucide-react
- **iPhone app:** Swift, in `ios/` (bundle id `app.casy`): screens in `ios/App/App/Native`, shared code in `ios/Packages` (CasyCore the logic, CasyAPI the calls, CasyUI the pieces and strings)
- **Backend:** Supabase: Postgres (RLS on, no policies), Auth, Edge Functions (Deno, `supabase/functions/`, shared code in `_shared/`), Realtime, Vault, pg_cron. Vercel hosts the site and deploys `main`
- **AI:** `claude-haiku-5-5`, only from Edge Functions, through `runSkill()` in `_shared/ai.ts`; paid from prepaid Console credits
- **Tests:** Vitest (`src/**/*.test.ts`, pinned to New York time), Deno (`supabase/functions/_shared/*_test.ts`), Playwright (`e2e/`, a fake backend, reference images made on Linux only), Swift packages and UI tests (`docs/architecture/native.md`)

In `src/`: `api/` (every Edge Function call), `components/`, `context/` (sign-in), `hooks/`, `i18n/`, `lib/` (pure logic, tests beside it), `pages/`, `types/`. The full map: `docs/architecture/platform.md`.

## Design

**Read `docs/architecture/design.md` before making or changing any screen,** on the web or in Swift, and `docs/native-visual-parity.md` before porting one. The rules most often missed:

- Keep it simple, show, don't tell: few boxes, little text, everything lined up. A picture, an icon or a colour before a sentence, and no sentence that repeats what the screen shows
- Anything opened on a page is a glass sheet from the bottom, growing out of what was pressed; never a card in the middle
- One main action per sheet, a full-width glass capsule at the bottom. The top bar has the title and exactly one word that closes (`Annuller`, `Færdig` or `Luk`)
- Choices are list rows with a tick or a switch; leaving and deleting come last, red, and are asked first
- Orange text is `text-primary`, a solid orange fill `bg-cta`. Check every screen in dark, in English and at the largest text size

## Commands

```bash
npm run dev              # The site on port 8080 (the user runs this in their own terminal)
npm run check            # tsc, ESLint, knip, Prettier, Vitest and Deno, side by side in about 15 s; finish runs it first
npm run e2e              # Browser tests (builds into dist-e2e/, port 4317)
npm run format           # Prettier
npm run finish           # Merge: every check, the iPhone app's on this Mac, then main (only when the user says so)
npm run phone            # The app on the user's iPhone; -- --simulator also on the signed-in iPhone 17 simulator
npm run issue -- done 12 # A to-do and its card: list, new, start, done (scripts/issue.py)
npm run deploy           # The backend, migrations first (the user runs it)
npm run ios              # The project's address for a build from Xcode
npm run release:ios      # To TestFlight: docs/releases.md
scripts/native/ui-tests.sh   # Every UI test on six simulators; UI_TESTS=AppUITests/HomeUITests for one class
scripts/native/watch-ui-tests.sh  # Beside a run: each failed or hanging test the moment it happens
scripts/native/parity.sh     # Native screens beside the web's: docs/native-visual-parity.md

# From supabase/functions/. Deno rewrites the root deno.lock to match package.json: commit it
# only for a new function dependency, `git checkout deno.lock` otherwise.
deno test --node-modules-dir=none --allow-all _shared/
deno check --node-modules-dir=none */index.ts _shared/*.ts

# AI eval sets (#111): real calls, a cent or so per run; never in CI. The skills: supabase/evals/run.ts
ANTHROPIC_API_KEY=$(grep '^ANTHROPIC_API_KEY=' .env.local | cut -d= -f2-) \
  deno run --node-modules-dir=none --allow-net --allow-env --allow-read supabase/evals/run.ts [skill]
```

`swift test` in `ios/Packages/CasyCore` needs `TZ=America/New_York`. UI tests use their own simulators ("Casy Test 1" to "6"), never the iPhone 17, which is signed in as the user; say so before a run, as it pauses theirs.

## Where to read more

Before changing an area, read its doc; when the behaviour changes, update the doc in the same commit.

- **Design, before any new or changed screen:** `docs/architecture/design.md`
- **Scheduling** (the engine, who an event is for, votes): `docs/architecture/scheduling.md`. Main files: `src/lib/availability.ts`, `eventSearch.ts`, `scheduler.ts`, `candidates.ts`, `vote.ts`, `src/hooks/usePlanning.ts`, `src/components/planFromCalendar/`, `swipe/`
- **My calendar and Planlæg** (both layouts, the phone's home page and its sheets, the paper pile, sending): `docs/architecture/my-calendar.md`. Main files: `src/components/calendarView/`, `planFromCalendar/`, `swipe/MonthView.tsx`
- **AI** (foundation and consent, Planlæg med AI, sorting, labels, profiles, warnings, ranking, corrections, trips, occasions, Tell Casy): `docs/architecture/ai.md`. Main files: `supabase/functions/_shared/ai.ts` and the skills beside it, `src/hooks/useAiPlanner.ts`, `useEventLabels.ts`, `useTrips.ts`, `useTellCasy.ts`
- **Platform** (theme, hosting and CSP, tests, checks and merging, languages in the code, where every folder and file is, storage, live updates, the computer's ad, legal pages, sign-in helpers, connecting calendars): `docs/architecture/platform.md`
- **Backend** (every function's actions, invitations, report and block, events, accounts, auth emails, admin, data model, calendar writes, backups, retention, every secret and what it is for, sync): `docs/architecture/backend.md`
- **The native iPhone app** (the Swift packages beside the app, what keeps them equal to the web, their tests): `docs/architecture/native.md`; where it is going: `docs/native-ios-plan.md`. **Before porting or changing any native screen, follow `docs/native-visual-parity.md`:** the Swift screen is a translation of the web screen, done only when its screenshot matches the web's in the same simulator, light and dark (#281 redoes the screens built so far, #282 ports the rest)
- **The product tour** (what each page does today): `docs/architecture/overview.md`

## Rules that span the code

Each is explained in its area's doc; these hold everywhere.

- **Time:** all local-time arithmetic goes through `src/lib/zone.ts`, and every date shown is Danish time (`APP_TIME_ZONE`). Never step days by adding 86 400 000 ms, and never use a `Date`'s local getters (`getHours`, `new Date(y, m, d)`): the Vitest run is pinned to New York so such a slip fails.
- **One layout:** the website is a phone's (#273); there is no computer layout to keep in step. A computer sees `ComputerAd` (`showsComputerAd`, `lib/computerAd.ts`) and the help and legal pages, which must keep working there (the App Store, Google and the guides link to them).
- **Dark mode:** write colours as for light mode (the Tailwind families in `tailwind.config.js` mirror themselves in dark), keep white text on buttons in `cta`, check the page in dark; light mode stays pixel for pixel.
- **The browser's outside services:** a new one must be added to the Content-Security-Policy in `vercel.json` first, or it is blocked on the live site only.
- **The iPhone app:** a new Swift file goes in `ios/App/App/Native` or a package (`docs/architecture/native.md`), where Xcode finds it by itself; anywhere else it is added to `project.pbxproj`; the permission texts and `PrivacyInfo.xcprivacy` stay true; build into Xcode's default DerivedData, never a folder inside the repo (iCloud breaks code signing).
- **Edge Functions:** written with `serve()` (`_shared/http.ts`) and `requireCaller()`; never take a user id from a request body or query; a new function or action needs a case in `e2e/backend.ts`; shared data that should update live goes into `live_pulse()` with a `pulse_on_change()` trigger.
- **Personal data:** a new kind of stored data goes into `_shared/myData.ts` (Your data and the export) and the privacy policy, with a retention period there too; the periods in the privacy policy and the code change together.
- **AI:** every call goes through `runSkill()`; the AI is there for everyone but `runSkill()` refuses anyone without their yes (`aiContentAllowed`; the app asks with `useAiConsentGate` when an AI button is pressed, #147), and letting the AI do more raises `CONSENT_VERSION`, `AI_CONSENT_VERSION` and the app's `aiWording` together, with a number of its own for the new part (`docs/architecture/ai.md`); what is only for testing is for AI testers too; the privacy policy's "AI i Casy" stays true; eval cases are made up (the repo is public).
- **Pairs kept equal by tests, so change both sides:** `eventVocabulary` (src and `_shared`), the day scores (`supabase/testdata/dayScoreCases.json`), which votes wait for an answer (`waitingCases.json` beside it), the level an event counts at (`_shared/eventPriority.ts` and CasyCore's `EventLevels.swift`), the settings validation (`_shared/events.ts`), the trip note (`TRIP_NOTES`), and every module with parity fixtures, TypeScript and `ios/Packages/CasyCore` (`src/lib/parity`; `docs/native-ios-plan.md`).
- **The first load:** only the shell and Danish are in the entry chunk (#157). A new page goes through `lazyPages.ts`, app-only work through `AppBackground`, and anything heavy that opens on demand is `lazy()`; Casy's own random choices use `appRandom`/`oncePerLoad` (`lib/appRandom.ts`), never `Math.random`, so the browser tests stay the same on every load.
- **Remembered queries** (`queryPersistence.ts`) are only ever about the signed-in user themself.
- **The name and the voice (#267, #268):** Casy is being renamed "Vi finder lige en dag" ("Find en dag" under the icon). Text a person sees never writes "Casy": the app speaks as "vi" (or "appen" where iPhone's permissions are concerned), with a light play on "finde" at most once per screen and never in consent, privacy, legal, security or deletion text. Where the name itself must appear it comes from one setting: `APP_NAME`/`APP_LABEL` in `src/i18n/brand.ts`, `APP_NAME` in `supabase/functions/_shared/brand.ts`, `CasyStrings.appName`/`appLabel` in CasyUI; a line that sends someone to iPhone's Settings uses the label. Code names, casy.app and stored ids keep "casy".
- **Never change:** the `"autodate lookup hash v1"` label in `secretBox.ts`, or the auth storage key in `src/lib/supabase.ts` (everyone would be signed out).
- **Releases:** `package.json`'s version equals the Xcode project's `MARKETING_VERSION` (a test checks it); the backend keeps working for every app at or above `MIN_APP_VERSION`; a build reaches TestFlight only through `npm run release:ios` (`docs/releases.md`), never an archive made by hand.
- **Pages that make promises:** the computer ad's and the welcome's claims, Support, Terms and Privacy stay true to the code; a change to the terms updates its date, and one that matters is announced 30 days ahead.
- **Sign-in in the app:** no Google button unless Sign in with Apple comes first (App Store guideline 4.8).
- **Types:** `@/*` is `src/*`; strict TypeScript throughout. Pages behind `RequireAuth` read the user with `useSignedInUser()`, never null there.

## Auth and data access

- Every table has RLS enabled with **no** policies: the browser can't read or write any table. All data goes through Edge Functions using the service role. The one policy is on Realtime's own `realtime.messages`: a signed-in person may receive broadcasts on `pulse:<their id>` and nothing else (no insert policy, so no browser can send). Realtime's "Allow public access" setting is off.
- Every function the site calls is written with `serve()` from `_shared/http.ts`: CORS, the one method, the JSON body, and every error answer. Throw `HttpError` for anything the caller should read; anything else is logged under the function and action and answered with a plain 500, as is a missing secret (`requireEnv`, named in the log). Work after the answer goes through `afterResponse()`.
- Every Edge Function identifies the caller with `requireCaller()` (`_shared/auth.ts`, a 401 without a valid login), which verifies the `Authorization: Bearer <access token>` with Supabase Auth. Never take a user id from a request body or query string. `verify_jwt = false` in `supabase/config.toml` is intentional: the publishable key is not a JWT, so functions check the login in code.
- Every function's actions, invitations, report and block, accounts, auth emails and admin mode: `docs/architecture/backend.md`.

## Keys and secrets

All secrets live in `.env.local` (never committed); what each is for, and which are function secrets, is in `docs/architecture/backend.md` (Secrets).

Handling rules:
- Read the GitHub token into a shell variable inside the command; never write a token or key into a command line that gets saved (e.g. permission rules in `.claude/settings.local.json`) or print it.
- To hand a secret to the user, put it on the clipboard (`pbcopy`) and clear the clipboard afterwards; don't print it in the chat.

**If a required key is missing:** stop immediately and show this message. Do not attempt to work around it or proceed:

> "This action requires a key that isn't in your `.env.local`. You may not have access to this part of the project. Reach out to the project owner to get the correct credentials."

Never guess, hardcode, or substitute a missing key.

## Deploying

Every push to `main` deploys the website by itself. Changes under `supabase/` take effect only once deployed, and Claude Code can't change (or read) the live database and functions, so **the user runs `npm run deploy`** in their own terminal (it shows what changes and asks first); say when it is needed and what to expect, also before they can test something on a branch. A new secret is set before it, with `supabase secrets set`; give the exact command. Docker isn't installed, so migrations can't be tried on a local database: write them to fail safely (check preconditions, raise instead of guessing).

A new site address must also be added to Supabase Auth's Site URL and Redirect URLs, to `FRONTEND_ORIGINS`, and to the Google OAuth branding.

---

## Session workflow

**Steps 1 to 3 run at the start of every session, without being asked.**

1. **Read the code**, silently: the directory structure and the key files (`App.tsx`, `src/api/`, `src/context/`, `src/pages/`, `ios/App/App/Native/Screens/`).
2. **Git:** `git status`, then `git pull origin main`.
3. **Greet the user with exactly two options.** The to-do list is every open issue: `npm run issue -- list`.

   > **What would you like to work on today?**
   >
   > **Option 1 — Something new:** Tell me what you want to build, fix, or explore and we'll design it together.
   >
   > **Option 2 — Pick a TO-DO:** Here are all the open issues, grouped by theme (mark the ones In Progress):
   > - #XX — [title]: one or two sentences on what it is for
   >
   > *(list every open issue, never a capped number; if none exist, say so and default to Option 1. Point out issues that overlap and should be designed together.)*

4. **Agree on a plan** before writing any code. Be critical: push back on bad ideas, flag complexity, suggest robust alternatives. Go on only once the user has agreed.
5. **Set up:** `git checkout -b feature/[number]-[name]` from `main`. An existing to-do is cleaned up first when it is messy (a short title, a `## Problem / Feature` body of at most 5 lines; show the user and confirm); something new gets one with `npm run issue -- new "Title" < body.md`. Then `npm run issue -- start <number>`.
6. **While working:** one step at a time, saying what you are about to do. Commit on the branch once checks pass.
7. **Wrap up, only when the user says so** ("merge", "finish the workflow"): everything committed, then `npm run finish` in the background, watched as above and never waited for with `sleep`; you are told when it exits. If it stops, say why, fix it on the branch and run it again. Once it has succeeded, `npm run issue -- done <number>` with 3 to 5 lines on what was done.
