# Trio Sprint

**[Play in the browser](https://trio-sprint.floitsch.workers.dev/)** ·
**[Download for Android](https://github.com/floitsch/trio-sprint/releases/latest/download/trio-sprint.apk)**

A Flutter pattern game: find **five sets** with a two-second countdown before
cards appear and the stopwatch starts. Start with 12 cards; each found set is
replaced by three cards while the other nine stay in place. Abandon returns to
the start screen without restoring seed eligibility. During play, choose
Interrupted or Too slow to distinguish interruptions from difficult boards.

The board fits all 12 cards to the available width and height. Portrait phones
prefer three columns for a consistent layout. Short or wide views can use four
or six columns to keep the cards large. Landscape places the run controls beside
the board.

For every feature — number, shape, color, fill — the three cards must be all the
same or all different. Wrong trios count as mistakes while the clock continues.
Leaving the app does not pause the stopwatch.

- **Beat my best:** once you have a personal best, enable this beside **Start
  run** in five-set mode. Each attempt gets a fresh seed and automatically starts
  over at 1.2× your personal best. Finishing without strictly beating your best
  also starts a fresh attempt immediately. The loop stops on a new personal best,
  or when you choose **Stop**. Normal countdowns, history, score syncing and
  first-attempt rules still apply; a timed-out attempt is kept for difficult-board
  practice, and an interrupted attempt is excluded.
- **Daily challenge:** a new five-set challenge opens at midnight in your
  device’s time zone. Everyone playing the same calendar date gets the same seed.
  Open **Daily challenge** to play, see today's times, or choose an earlier date
  on the leaderboard. Your first ranked finish uploads automatically under your
  nickname or a guest name. A nickname you choose later also appears on those
  guest entries. **Play privately** keeps that run on this device and uses your
  first attempt. You can publish older unnamed scores individually under
  **Profile → My scores**. Replays are practice. Daily scores are separate from
  the regular sprint leaderboard and personal best.
  **Yes / No scores** are available directly from **High scores**.
- **Timed runs:** choose **1 min** or **3 min** on the start screen to find as
  many sets as you can before time runs out. Boards keep evolving the same way.
  Results include a colored time bar. Tap it for each set’s solving time and
  the time spent on the final unsolved board.
  Tap a set in the time breakdown to review its original board with your chosen
  trio highlighted. The unfinished interval also opens its board for review.
  Results appear immediately; buttons appear after one second to prevent
  accidental taps while finishing a set.
  After timeout, **Review last unsolved board** opens the exact last layout,
  with solutions hidden until you choose to reveal them. Use the arrows to
  browse every valid set; the counter shows how many solutions the board has. You can try solving
  it without changing scores or statistics.
  More sets rank higher; ties go to the earlier last set. Runs without a set
  cannot be submitted. Timed seeds start with `1m-` or `3m-`, so each seed
  belongs to exactly one mode, with its own high scores and personal best. They
  deal by the `s2` rules from a different starting state, so the same digits
  in another mode reveal nothing.

- **Seeds:** every sprint uses a versioned seed, such as `s2-1234abcd`. Share a
  link or paste a seed/link into **Run a seed**. A seed fixes the starting board
  and deck for the entire five-set run. The sets
  you choose affect later boards; replaying the same choices reproduces the run.
  Dealing follows board positions, not tap order. If no set remains, only newly
  dealt positions are changed until the board is solvable. Seed algorithm
  versions are
  permanent; changing the algorithm requires a new prefix. Old `s1` links retain
  their original five-board rules. Their scores are accessible by seed, separate
  from the current leaderboard and personal best. **Restart** starts a fresh
  seed; **Replay seed (practice)** repeats the same one.
- **High scores:** fastest 100 runs (or most sets for timed runs), across
  current seeds of a mode or for one seed. Toggle
  **Only each player’s best** to hide additional runs from the same player ID.
  Tap a score to play its seed or copy its link. Set or change your nickname
  at the top of the high scores. The leaderboard shows your current nickname
  on existing scores too.
  **Total sets** ranks the top 100 players by their uploaded solved-board history
  across all modes, including Training, hinted solves, replays, and sets found in
  unfinished runs. Each solve counts once; upload retries do not add to the total.
  Linked devices share one total. Set a nickname to appear, even if you only
  train; nickname changes also update the name on this leaderboard. Offline
  solves count after syncing. History predating saved board attempts cannot be
  recovered and does not count toward this total.
  Deployments preserve the D1 database and its existing scores.
  Nicknames and random player IDs are remembered on each device, without login.
  First-attempt personal bests also persist locally.
- **Link devices:** open **Link devices** on your computer and scan its QR code
  with your phone, then tap **Link this device**. Or type the six-character code
  into **Link devices** on the other machine; no cross-device clipboard needed.
  Pairing links open the linking screen with the code already filled in.
  Codes stay the same between visits, and old long codes still work.
  Their existing and future scores
  then count as one player, including for **Only each player’s best**. You can
  link more devices using any already-linked device's code. Original score rows
  are preserved; if both devices submitted a seed, the earliest submission counts.
  Personal bests, nicknames, seed-attempt history and the displayed statistics
  remain device-specific; linking does not import another device’s board history.
  This uses the same honor system as scores and does not require a login.
- **First attempts only:** starting a seed consumes its eligibility, including
  abandoned runs and countdown restarts. Replays are practice. Browser IndexedDB
  transactions serialize claims across tabs and remember them across visits.
  Android uses persistent preferences. Storage failures make runs practice-only.
  Runs of freshly generated seeds are first attempts by construction. For any
  other seed (typed, linked or from the high scores) that this device has not
  started yet, the app asks before the countdown whether it is the player's
  first time, including on other devices. Finished ranked attempts are saved
  to a durable queue and upload automatically when the app is online. Regular
  sprints and timed runs wait for a nickname, which you can add in Offline & sync.
  The server validates all solutions and allows only one score per player
  (including linked devices) and seed; retries of the same submission are safe. This is an honor system:
  clearing site data or switching devices creates a new identity, and submitted
  solo times are trusted. Identical nicknames do not merge different identities.
- **Training:** choose 1–4 different features, then find sets on full boards or
  complete pairs. Correct answers automatically bring fresh cards until you
  quit. Portrait cards fit the available screen; hints and skipping are available.
  **Cards I was slow on** revisits the 20 hardest of your last 100 saved boards
  from sprints, races and training. Ranking uses active viewing time, plus five
  seconds per mistake and 15 seconds for a hint, skip or difficulty-related restart. Repeated boards keep
  the latest attempt. History stays on this device and works offline; time in
  the background does not affect this practice ranking or pause a sprint score.
- **Is this a set?** shows three random, distinct cards and asks for Yes or No.
  Each question first chooses its answer with equal probability, then generates
  matching cards. Select **Yes / No** in the main mode row, then choose a **30 s**,
  **1 min** or **3 min** race, starting after a two-second
  countdown. Each answer immediately deals a new trio: correct answers give a
  short haptic click and earn 1 point; wrong answers give a stronger haptic and
  lose 1 point. **Abandon** returns to the race settings without saving an
  incomplete score; during play, confirm or choose **Keep playing**. The clock
  keeps running while confirming and in the background. Results show your
  score and correct/wrong counts. **Difficult only** limits both
  valid and invalid trios to at most one property shared by all three cards.
  Each duration and difficulty has its own personal best and top-100 high scores.
  Scores rank by correct minus wrong, with fewer mistakes breaking ties. Set a
  nickname to publish; the existing device-linking and best-per-player filter
  also apply. Completed races with at least one answer save locally before
  upload and retry automatically, including after offline play or a lost reply.
  The server checks each answer and calculates the score. As with solo sprint
  times, the elapsed race time is trusted. Recognition answers are kept separate
  from solved-board statistics and Total sets. On the results screen, **Review
  trios** lets you browse every answered trio and the final unanswered trio,
  see your answer and the correct answer, and filter to **Wrong only**.
  The results also show a versioned seed such as `q1-30-n-1234abcd`, with a copy
  link and **Replay seed (practice)**. A recognition seed fixes the duration,
  difficulty (`n` normal, `h` difficult) and entire sequence independently of your
  answers. Paste a seed or shared link into **Run a seed** to replay it. These
  replays are practice and do not change personal bests or publish high scores.
- **Statistics:** every new board attempt is saved locally with its layout,
  actual solution when solved, active viewing time, mistakes, assistance, mode,
  timestamp and outcome. Statistics shows solved counts, median unassisted
  solving time and the fastest unassisted set with its layout. Recent runs show
  the number of sets for completed timed runs, finish times for sprints, and an
  abandoned label for unfinished runs. Completed timed runs also have an average
  score for the selected period, including runs with zero sets. Individual board
  attempts can be expanded for review. Hints are available in Training, including
  **Cards I was slow on**, and hinted solves are counted separately.
  Filter modes to separate sprint, timed runs, replays and training; choose all
  time, today, the last 7/30/90 days, or custom inclusive dates to compare progress.
  Older runs are recovered from saved board history and scores where possible;
  sprint times recovered only from boards are labeled as active time, and undated
  old scores only appear under all time. Existing
  training history is preserved but cannot be retroactively counted as solves.
  Interrupted attempts never affect difficult-board ranking; **Restart** and
  **Abandon → Too slow** retain the unfinished board for training. Timed-out
  boards retain the time actually spent on them, even for a short final board.
  Unfinished attempts never count as solved or enter solving-time medians.
  Training Quit and race forfeits/disconnects are treated as interruptions.
  Statistics remain available locally and board history also uploads when online.
  Linking devices does not combine their displayed statistics.
- **1 vs 1:** share a room link/code, ready up, and race to find five sets
  on a shared board and seeded deck. The first valid claim earns that player
  one point and replaces the three cards for both players. Claims from an older
  board are ignored, so simultaneous claims cannot score twice. Reconnecting
  on the same device restores the current board and score. Rooms already open
  before this change retain their original independent-board rules.
  The board fills the available play area, with compact scores above it.
  After a game, both players choose **Play again** to start a fresh seeded game
  in the same room, keeping their names and delays. Your saved nickname is reused.
  Before readying, each player can set their own **answer delay** in 0.1-second
  steps (0–30 seconds). All cards remain visible. A submitted trio is checked and
  scored only after the delay, including across reconnects. If the other player
  claims first, the pending answer for the old board is discarded. Changing a
  delay resets both players' readiness.
  With at least five unassisted full-board solves each, a suggested delay is the
  positive difference between the players' recent median solving times (up to
  100 solves each; excludes replays and training reviews). It is a starting
  estimate and can be adjusted. A Cloudflare room validates claims and chooses
  the winner. Leaving forfeits a
  started race. Rooms expire
  after one hour. Race boards count as seen seeds and do not award solo scores.

Solo play, timed runs, training, board review and statistics work offline once
all app assets have downloaded. Before a flight, open **Offline & sync** and
check **Ready for offline play** (Android installs already contain the assets).
You can close and reopen the installed app while offline.

Each eligible completed score is saved **before** a network request, including
scores without a nickname. Full board attempts (solved, interrupted, timed out,
restarted and skipped) remain local and upload separately from public scores.
The persistent queue survives app restarts. It retries on startup/resume, on a
browser online event, and every 30 seconds while the app is open. If the app was
closed when connectivity returned, open it to sync. Lost responses are safe to
retry without duplicate scores or board records. You can keep playing during
uploads. Offline & sync shows pending counts, a possible offline indication and any rejected
scores; a rejected score stays saved locally and does not block later runs.
Unconfigured development builds retain all records locally until a server is
configured. Board history uploads separately. A daily run played privately
keeps its board history on the device and does not count towards Total sets.

Browser saves use IndexedDB, so growing history no longer fills the small
`localStorage` quota and prevents new first attempts. Existing local saves,
player identity, seed claims and upload progress migrate automatically on
startup. Old copies are removed only after the migration commits. Keep site
data intact when updating; clearing it deletes the device identity and history.

Live leaderboards and multiplayer require the Cloudflare backend described below.
New server deployments must apply migration `0005_attempts.sql` for board history
uploads (the deployment workflow applies migrations automatically).
Migration `0006_player_names.sql` adds nickname storage for Total sets.

Trio Sprint is an unofficial fan project. It is not affiliated with, endorsed
by, or sponsored by PlayMonster or Set Enterprises. SET® is a registered
trademark of its owner.

## Install

- **Android:** download the APK above and open it. Allow your browser or file
  manager to install apps when Android asks.
- **iPhone and iPad:** open the browser version in Safari and choose
  *Share → Add to Home Screen* and enable *Open as Web App* if shown.
- **Android web app:** use **Install app** in the game, or Chrome’s menu →
  *Install app / Add to Home screen*. No app store account is needed.

The offline cache is downloaded on the first visit. A new deployment downloads
in the background and takes over without reloading open windows, so it cannot
interrupt an active run. Windows show it on their next load; the start screen
offers **Reload** once it is ready. Installed apps check for updates when they
return to the foreground.

## Run

The Flutter SDK, Android Studio, Android SDK and build caches live in the ignored
`.tooling/` folder. The launchers configure their paths for this project.

```sh
./toolw flutter run -d chrome
# Or connect an Android phone with USB debugging enabled:
./toolw flutter run
# Open this project in Android Studio:
./studio
```

Select `.tooling/flutter` as the Flutter SDK in the IDE if prompted. The Flutter
IDE plugin can be installed from Android Studio's Plugins settings.

## Check and build

```sh
./toolw flutter analyze
./toolw flutter test
./toolw flutter build apk --debug --target-platform android-arm,android-arm64
./toolw flutter build web --no-web-resources-cdn --dart-define=API_URL=https://YOUR-WORKER.workers.dev
python3 tool/build_web.py
```

The Android debug APK for ARM phones is written to
`build/app/outputs/flutter-apk/app-debug.apk`. Omit `--target-platform` to also
include x86_64 emulator support.
The browser build is written to `build/web/`; serve it over HTTP rather than
opening `index.html` directly.

`lib/game.dart` contains the deck, rules, streak and solvability logic.
`lib/card_view.dart` draws the cards. `lib/main.dart` and `lib/set_quiz.dart`
implement each game's card interactions, scoring and seed eligibility rules.
Both use `lib/run_session.dart` for the ready/countdown/playing/results lifecycle,
stopwatch, deadlines, resume checks and result input lock. `lib/run_scores.dart`
shares score-save state and upload status; `lib/run_ui.dart` shares abandonment,
seed entry/copying and leaderboard lists. Seed algorithms and score payloads
remain versioned separately so existing replays and high scores stay compatible.

## Release

Every push to `main` is checked, built and deployed to Cloudflare.
GitHub Pages serves a redirect that preserves seed and room links. To publish
a new Android APK, bump `version` in `pubspec.yaml` (including the `+build`
number, which Android uses to recognize updates) and push a matching tag:

```sh
git tag v1.0.1
git push origin v1.0.1
```

The release workflow signs the APK with the key in the `ANDROID_KEYSTORE`
(base64-encoded PKCS12, alias `upload`) and `ANDROID_KEYSTORE_PASSWORD`
repository secrets. Android only installs updates signed with the same key, so
keep a backup of it. Without `android/key.properties`, release builds use the
debug keys.

## License

The code is available under the [BSD Zero Clause License](LICENSE). The Roboto
fonts in `assets/fonts/` are under the Apache License 2.0; see
`assets/fonts/LICENSE.txt`.

## Cloudflare backend

Production app and API: **https://trio-sprint.floitsch.workers.dev**. The GitHub
repository variable `API_URL` points to this Worker.

One Cloudflare Worker serves the Flutter assets and API together, with
D1 for scores and a SQLite-backed Durable Object per race room. No secrets go
into the app. `API_URL` is a public base URL without a trailing slash. If omitted,
solo/training still work and online actions explain that they are unconfigured.

To deploy locally, first build Flutter for the root path and generate its offline
worker using the web build commands above. Then run `npm ci` and `npm run deploy`
in `backend/`. This publishes both the website and API in one deployment.
Apply any new D1 migrations with `npx wrangler d1 migrations apply trio-sprint-scores --remote`.

Automatic deployment uses `.github/workflows/cloudflare.yml`. Set the repository
secret `CLOUDFLARE_API_TOKEN` to a token restricted to the personal Cloudflare
account, with Account permissions: Workers Scripts Edit, D1 Edit, and Account
Settings Read. Keep the token in GitHub secrets, never in the repository.
The local Wrangler OAuth login is separate from this CI credential.

For a fresh deployment in another account, update `account_id` in the config,
then run from `backend/`:

```sh
npm ci
npx wrangler login
npx wrangler d1 create trio-sprint-scores
# Copy the returned database_id into backend/wrangler.jsonc.
npx wrangler d1 migrations apply trio-sprint-scores --remote
npm run deploy
```

Set the GitHub repository variable `API_URL` to the deployed Worker URL. The
Cloudflare and Android release workflows pass it to Flutter. Rebuild/deploy the web
app after setting it. For manual Android builds, also pass
`--dart-define=API_URL=https://YOUR-WORKER.workers.dev`.

For local development, from `backend/`:

```sh
mkdir -p ../build/web # Or build the Flutter website first.
npx wrangler d1 migrations apply trio-sprint-scores --local
npm run dev
```

Then run Flutter with `--dart-define=API_URL=http://localhost:8787`. A physical
phone needs the development machine’s reachable address rather than localhost.

Backend checks (integration tests write only to the configured test server;
use a disposable local database):

```sh
cd backend
npm test
# Browser storage migration and concurrent-claim regression tests (Chrome):
npm run test:browser
# With npm run dev running in another terminal:
npm run test:integration
```

`tool/build_web.py` must run after every production web build. It fingerprints
and precaches that build’s local assets in `sw.js`, including CanvasKit and fonts.
It supports deployment in a subdirectory and offline navigation via seed links.
It does not cache scores or room traffic. The Cloudflare workflow runs it automatically.

`redirect/` is the GitHub Pages site. It forwards old links to Cloudflare,
preserving their query and fragment. Its service worker replaces the old offline
cache so existing installs also redirect. Home-screen shortcuts should be
reinstalled from the Cloudflare address. Browser-local nicknames, personal bests,
and attempt records belong to the old origin and do not move with a redirect;
the first-attempt honor rule still applies across both addresses.

## Reviewing account merges

Players can request a merge from **Profile → Request account merge**. Requests
are pending until reviewed. A matching nickname is not evidence that both
accounts belong to the same person. Verify ownership before approving, using
the requester's note and information you can independently confirm.

Open the [merge review page](https://trio-sprint.floitsch.workers.dev/players/merge-admin)
in the browser where you play. Choose **Get connection code** and give the
connection code to Codex for Trio Sprint. Once the browser is connected, new
requests appear as a badge on **Profile** while the game is open. The inbox shows
both accounts and the player's note. Copy the request reference and tell Codex
whether to approve or decline it.

The repository owner runs these operations through the **Review account merges**
GitHub workflow by creating a branch from `main` named
`merge-review/connect/<connection-code>`, `merge-review/disconnect/<connection-code>`,
`merge-review/approve/<request-reference>`, or `merge-review/decline/<request-reference>`.
The workflow uses the existing Cloudflare deployment credential. The branch and
its logs carry references and operation outcomes. Player names and notes stay in
the private inbox. A connection code identifies one browser and grants no access
on its own.

You can also review requests in the authenticated Cloudflare D1 console for
`trio-sprint-scores`. List pending requests with
`SELECT id, source_name, target_name, note FROM merge_requests WHERE state = 'pending';`.
After verifying ownership, set `state` to `approved` or `declined` on the pending row
by its exact `id`. The database applies approval atomically and refuses requests
if either account has changed.
