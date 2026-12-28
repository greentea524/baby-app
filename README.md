# Baby App

A Flutter **web / PWA** for tracking a baby's feeding, diaper changes, and growth,
with Google sign-in and real-time sync across caregivers (Firebase Auth + Firestore).

## Stack

| Concern | Choice |
|---|---|
| UI / platform | Flutter Web (installable PWA); mobile targets ready to add |
| State management | Riverpod |
| Routing | go_router (auth-gated redirect) |
| Auth | Firebase Auth — Google sign-in |
| Data | Cloud Firestore, offline persistence enabled |
| Theme | Material 3, light/dark/system (persisted via shared_preferences) |

## Project layout

```
lib/
  core/
    auth/        # AuthRepository + Riverpod providers, auth state stream
    router/      # go_router config with login redirect guard
    theme/       # light/dark themes + persisted ThemeMode
  data/
    models/      # Baby, FeedingEvent, DiaperEvent (Firestore serialization)
    repositories/# Firestore repositories, scoped under users/{uid}
  features/
    auth/        # LoginScreen (Google sign-in)
    home/        # Home dashboard (feeding quick-log lands in KAN-130)
    timeline/    # Event timeline (KAN-132)
    settings/    # Appearance / theme switch
  firebase_options.dart   # PLACEHOLDER — regenerate (see below)
  main.dart
```

### Firestore data model

Each baby is a top-level document shared by its caregivers (`memberUids`),
with everything logged for it underneath:

```
babies/{babyId}                  profile, caregivers, daily checklist items
babies/{babyId}/feedings/{id}
babies/{babyId}/diapers/{id}
babies/{babyId}/pumps/{id}
babies/{babyId}/meds/{id}
babies/{babyId}/growth/{id}
babies/{babyId}/bottles/{id}     what is in the fridge now
babies/{babyId}/appointments/{id}
babies/{babyId}/checks/{id}      daily checklist ticks
babies/{babyId}/sleeps/{id}      sleeps; `end` null while still asleep
babies/{babyId}/invites/{email}
```

The fridge's two bottle sizes (Settings → Bottle sizes, 120 and 240 ml by
default) are not stored here: they are kept on each device, in its
preferences (`bottle_small_ml`, `bottle_large_ml`). A bottle holding more
than the small size is drawn as a large one.

## One-time setup — connect Firebase (required)

The app **will not start** until Firebase is configured (`firebase_options.dart`
is currently a placeholder that throws on purpose). Do this once:

1. Create a project at <https://console.firebase.google.com>.
2. In **Authentication → Sign-in method**, enable **Google**.
3. Install the CLIs (once per machine):
   ```bash
   npm install -g firebase-tools
   dart pub global activate flutterfire_cli
   ```
4. From the project root, generate the real config:
   ```bash
   flutterfire configure
   ```
   This overwrites `lib/firebase_options.dart` with your project's values.
5. Add your dev/prod domains under **Authentication → Settings → Authorized
   domains** (`localhost` is allowed by default).

## Who can use it — the invite allowlist

The app is private. Google sign-in itself cannot be restricted to a list of
addresses, so anyone can *sign in* — but without an entry in `allowedUsers`
they cannot create a baby, and they were never able to read one they are not a
member of. Signing in uninvited gets you a locked door, not a free tracker on
someone else's bill.

Two separate ways in, deliberately:

| | Who it covers | How they get in |
|---|---|---|
| `allowedUsers/{email}` | People who may **start** a household of their own | A document you create by hand |
| `babies/{babyId}/invites/{email}` | Caregivers joining an **existing** baby | The owner invites them in-app |

An invitee never needs an allowlist entry — accepting an invite is an update to
a baby the owner already vouched for. Only starting from nothing is gated.

To let a new address start its own household, create a document in the Firebase
console — **Firestore Database → Data → Start collection** `allowedUsers` — whose
**document ID is the lowercased email**, e.g. `someone@example.com`. The
document needs no fields; only its existence is checked. (There is no CLI
command for writing a single document; the console is the way.)

No email addresses live in this repository. The rules match on
`request.auth.token.email` against whatever documents exist, so the list is
data, not code — which is what keeps a public repo from publishing the guest
list. Rules let each signed-in user read **only their own** entry, so the
collection cannot be enumerated either.

Removing the document stops that address starting *new* households; it does not
evict them from babies they already belong to. Remove them from the baby's
caregiver list for that.

## Run

```bash
flutter run -d chrome
```

## Build the PWA

```bash
flutter build web
```

Output is in `build/web/` (installable — includes the manifest and icons).

### The loading screen

Opening the installed PWA is several seconds of work before Flutter can paint:
`main.dart.js` is ~1.1 MB gzipped and has to be parsed, CanvasKit is a ~2.8 MB
gzipped wasm module to fetch and compile, and then `main()` awaits Firebase and
the stored preferences. Stock Flutter shows a blank page for all of it.

`web/index.html` carries a loading screen — the app icon on the manifest's
`background_color`, so the Android splash hands over without a colour change —
and `web/flutter_bootstrap.js` takes it down.

The dismissal is triggered from Dart (`lib/core/web/loading_screen.dart`), not
from the bootstrap's own `runApp()` promise: that promise resolves once `main()`
is *invoked*, which is still before Firebase has initialised and before anything
has rendered. The bootstrap also arms a 25-second failsafe, outside the loader's
awaits, since a boot that fails usually fails by never returning.

Both files are stock Flutter templates with local edits, so re-running
`flutter create` over this project would discard them.

### Opening with no connection (#34)

Once it has been opened online, the installed app opens with no signal at
all: in a basement, a lift, on a plane. `web/app_sw.js`, the app's own service
worker, keeps a copy of the app; Firestore's offline cache keeps the data.

**What works offline**
- Opening the app, including from a cold start after the phone has closed it.
- Everything already synced to the device: the Home card, the timeline,
  Insights, the fridge.
- Logging anything. Writes queue on the device, survive the app being closed,
  and sync when the signal comes back — then they appear for other
  caregivers.

**What needs signal**
- The very first launch on a device, and signing in. After that, the sign-in
  is remembered.
- Seeing what *other* caregivers have logged since this device was last
  online.
- Inviting caregivers, exporting, and anything else that is a request to the
  server rather than a record on the device.

**How it works.** The worker caches two things:
- *The shell* — this build's own files (`index.html`, `main.dart.js`, the
  icons, fonts and assets), about 4 MB, fetched together when the worker
  installs and always served from the cache after that, as one version. The
  Firebase JS SDK files that build loads are saved with it, and so is its
  CanvasKit when a new Flutter version changes it, so an update to either also
  opens offline.
- *The CDN files* — CanvasKit and the fallback fonts, which Flutter loads from
  `www.gstatic.com` and `fonts.gstatic.com` rather than from our hosting. They
  sit under versioned paths and are cached the first time they are loaded. On
  the very first visit they load before the worker is running, so the page
  hands the worker the list once it is up (`warmOfflineCache` in
  `web/flutter_bootstrap.js`).

Requests to Firestore, Auth, push and any other API are never touched, and
neither is Hosting's own `/__/` (the sign-in helper).

`web/app_sw.js` is a template. `tool/stamp_service_worker.dart` fills in its
version (a hash of the shell's files), file list, Firebase files and engine
after `flutter build web`, and the CI workflow runs it. Unstamped — under
`flutter run`, or a build someone forgot to stamp — the worker installs and
does nothing. To try offline locally:

```bash
flutter build web --release
dart run tool/stamp_service_worker.dart build/web
firebase serve --only hosting   # http://localhost:5000
```

Open it once, then stop the server (or tick *Offline* in DevTools →
Application → Service workers) and reload.

**Updates.** Because the app is served from its saved copy, a deploy does not
take effect just by opening the app. The browser checks for a new worker on
every launch (and whenever the app comes back to the foreground); a new
version downloads in the background, and the app shows *A new version of the
app is ready · Reload*. Tapping Reload switches to it; old copies are then
deleted. It asks rather than reloading by itself, because a reload in the
middle of typing a note would lose it. A device that stays offline keeps the
version it has, and is offered the new one when it next has signal.

Every push to `main` is a new version, so several in one afternoon would mean
several reloads. Two things keep it to one: Reload first checks for anything
newer still and goes straight to the last version, and for 12 hours after a
reload the app does not ask again. Versions that come out in that time still
download, and take over the next time the app is opened from closed. To switch
sooner, use *Newer version ready · Reload* at the bottom of Settings.

**Push notifications** are unaffected: the Firebase SDK registers
`firebase-messaging-sw.js` at its own scope,
`/firebase-cloud-messaging-push-scope`, so the two workers do not replace
each other.

**iPhone.** Home-screen apps support all of this, but iOS may clear a web
app's stored data after a few weeks of not being opened. The next launch then
needs a connection, like a first one.

**Turning it off.** If the worker ever needs removing, deploy an `app_sw.js`
whose `activate` handler calls `self.registration.unregister()`. Browsers
always fetch the worker script itself from the network, so the replacement
reaches every device the next time it opens online.

## Installing on iPhone, and the privacy policy

**Add to Home Screen.** iOS never offers to install a web app, and web push
only reaches one opened from the Home Screen (iOS 16.4+), so the app explains
it itself (`lib/features/install/`). In an iPhone or iPad browser tab — and
nowhere else — it shows:

- on the login screen, a banner saying to add it *before* signing in (the
  Home Screen app has its own storage, so signing in first means doing it
  twice);
- on Home, the same banner, which **Not now** puts away on that device;
- in Settings, an **Add to Home Screen** row, and the Background reminders
  switch replaced by a pointer to the guide.

The guide's steps follow the browser: Safari, Chrome/Edge/Firefox, or an
in-app browser (Gmail, Instagram…) that has to hand over to Safari first.
Detection is `lib/core/web/install_hint.dart`, tested in
`test/install_hint_test.dart`.

**Privacy policy.** `web/privacy.html` is a static page served at
`/privacy.html`, linked from the login screen and Settings. Before deploying,
**replace both `CONTACT_EMAIL` placeholders** with a real address. Use the
URL for Google Cloud → OAuth consent screen → *Privacy policy link*, and
`/privacy.html#delete-account` wherever a store asks for an account-deletion
page. The service worker serves it like the rest of the app, so it opens
offline; it loads nothing external.

## The marketing page and its screenshots

`web/website.html` is a static page served at `/website.html`: what the app
does, for a store listing or anyone deciding whether to try it. It shows real
screenshots, in `web/screenshots/`, and they are generated rather than
taken by hand:

```bash
dart run tool/screenshots/run.dart
```

That draws the real screens (Home in light and dark, Insights, Growth, the
timeline, the fridge, nursery mode on a tablet) through the app's own router
and theme, over a demo household in `tool/screenshots/demo_household.dart`,
and writes the PNGs. Nothing touches Firebase. Re-run it after a UI change and
commit the new images.

- **The time of day is fixed** at 3:40 pm by running in a time zone where it
  is that now, so "today" always has an afternoon in it. The demo data is
  relative to the clock, so it never goes stale.
- **It lives in `tool/`, not `test/`**, so the suite and CI never run it; it
  writes files and checks nothing.
- **Fonts** are Roboto and the Material icons from the Flutter SDK, and the
  system's colour emoji font for the baby's avatar: Segoe UI Emoji on
  Windows, where this was made. It looks for Apple's and Noto's on macOS and
  Linux too; without one, the avatar draws as a box.
- **The service worker leaves `screenshots/` out** of the offline copy
  (`tool/stamp_service_worker.dart`): the app never shows them, and
  re-taking them should not look like a new version of the app.

## Native mobile builds (Android / iOS)

The `android/` and `ios/` projects are scaffolded and the auth code already
handles native sign-in (`signInWithProvider`), but **native builds will not
run until you generate the platform Firebase config** — `firebase_options.dart`
deliberately throws for every non-web platform, and the config files contain
project-specific keys that can't be committed generically.

1. Register the apps: `flutterfire configure` and select **android** and
   **ios** alongside web. This rewrites `lib/firebase_options.dart` and drops
   `android/app/google-services.json` + `ios/Runner/GoogleService-Info.plist`.
2. **Android** — add your signing SHA-1 and SHA-256 under Firebase console →
   Project settings → your Android app. Google sign-in fails without them:
   ```bash
   cd android && ./gradlew signingReport
   ```
3. **iOS** — add the reversed client ID from `GoogleService-Info.plist` as a
   URL scheme in `ios/Runner/Info.plist`, so the OAuth redirect can return to
   the app.
4. Run:
   ```bash
   flutter run -d android
   flutter run -d ios
   ```

The generated config files are gitignored by default — keep them out of the
repo and regenerate per machine.

## Test & analyze

```bash
flutter analyze
flutter test
```

### Firestore security rules tests

`firestore.rules` carries all the multi-caregiver access control, so it has
its own emulator-backed suite in `rules-tests/`:

```bash
cd rules-tests && npm ci && npm test
```

It needs Node 24 (`@firebase/rules-unit-testing` 6 requires it) and Java 25
for the emulator, the versions CI uses.

`package.json` overrides `@grpc/grpc-js` to 1.14.6 or later: Firebase 13's
Firestore pins 1.9, which has two published advisories, and the suite runs
against the emulator through the patched one. Drop the override once
Firebase ships a fixed version itself.

This boots the Firestore emulator, runs the real rules against it, and checks
that non-members are locked out, that only the owner can delete a profile or
manage invites, that invite acceptance can't be forged, and that FCM tokens
stay private.

Run it after any rules edit. The wildcard `match /{sub}/{docId}` covers every
subcollection, and Firestore allows an operation if **any** rule permits it —
so a narrower rule written above it can be silently overridden by the wildcard
below. The suite catches that; reading the rules does not.

Passing tests only mean the rules are correct, not that they are live — see
[deploying them](#security-rules-deploy).

## Continuous deployment

`.github/workflows/ci.yml` does everything. Every pull request and every push
to `main` runs three jobs of checks side by side:

| Job | Checks |
|---|---|
| `app` | formatting, analyze, tests, release web build |
| `functions` | the functions compile |
| `firestore-rules` | the `rules-tests/` emulator suite |

On a push to `main`, and only if **all three pass**, the `deploy` job publishes
the Firestore indexes, then the app, then the rules. It publishes the files the
`app` job built rather than building again.

**One-time setup** — add a Firebase service-account key as a repo secret so
the Action can deploy:

1. Firebase console → **Project settings → Service accounts → Generate new
   private key** — downloads a JSON file.
2. Store it as the `FIREBASE_SERVICE_ACCOUNT` secret (don't commit it):
   ```bash
   gh secret set FIREBASE_SERVICE_ACCOUNT --repo greentea524/baby-app < path/to/serviceAccountKey.json
   ```

After that, a push to `main` deploys automatically once the checks pass. (To also
inject the push VAPID key, add `--dart-define=VAPID_KEY=${{ secrets.VAPID_KEY }}`
to the build step and set that secret too.)

### Security rules deploy

`firestore.rules` ships with the app. If any check fails, neither is published.
When `firestore.rules` hasn't changed, the deploy reuses the ruleset already
live and creates nothing new.

**One-time setup: let the service account release rules and indexes.** The key in
`FIREBASE_SERVICE_ACCOUNT` was set up for Hosting and may not be allowed to
touch either. Open Google Cloud console → **IAM**, find the account (the
`client_email` in the key file), and grant it three roles:

- **Firebase Rules Admin** — to release the rules, through the Firebase
  Rules API.
- **Service Usage Consumer** — since firebase-tools 15, the deploy first
  asks the Service Usage API whether Firestore is enabled, billed to the
  project, and stops with *403, Permission denied to get service
  [firestore.googleapis.com]* if it may not. This role lets it ask; it
  cannot turn APIs on or off.
- **Cloud Datastore Index Admin** — to publish `firestore.indexes.json`.

If a role is missing, the run goes red but the app still ships. A failed index
step does not stop the app or the rules.

Runs are queued one at a time in push order (`concurrency` in `ci.yml`), so
two merges close together cannot finish out of order and leave older rules in
force.

Afterwards, **Firestore → Rules** in the Firebase console shows the ruleset
actually live. The reminder function in `functions/` (`npm run deploy`) is still
deployed by hand.

#### By hand, when you need to

```bash
firebase deploy --only firestore:rules
```

`.firebaserc` in the repo root points the CLI at the project, so no `--project`
flag is needed. It only maps an alias to a project ID — nothing secret — which
is why it is committed rather than left for each machine to recreate.

If you ever see *"No currently active project"*, that file is missing or you
are running from outside the repo root. Pass the project for one command:

```bash
firebase deploy --only firestore:rules --project baby-6f5b0
```

or recreate the file with `firebase use --add`, picking the project and
aliasing it `default`. Note that `--project` is a one-off flag and writes
nothing — only `firebase use --add` creates `.firebaserc`.

#### The app first, then the rules

Rules validate what gets written (#22), so a rule that is stricter than the
running client rejects writes the client still thinks are fine — and since
sheets no longer wait for the write (#21), the caregiver sees the entry save
and gets an error minutes later. Ship the app first, then the rules. That is
the order the workflow runs them in.

The cost falls on the other kind of change. A brand-new collection is purely a
loosening, and until the rules step finishes — shortly after the app goes
live — writes to it are refused: anything added in that window appears to
save and is rejected on sync. If that matters for a particular change, release
its rules by hand before merging. Releasing a loosening early is always safe.

`rules-tests/` has a whole `describe("what the app writes today")` block whose
job is to fail if a rule stops accepting a payload the client still sends.
The workflow runs it before every release; run `npm test` in `rules-tests/`
before a manual one.

### Why `authDomain` follows the page rather than the project

`sameOriginAuth` in `lib/core/auth/auth_domain.dart` rewrites the generated
`authDomain` to whatever host is serving the page, and `main.dart` passes every
`FirebaseOptions` through it. This is deliberate — do not "fix" it back to the
value `flutterfire configure` writes.

Firebase Auth does its browser work through a helper served at `/__/auth/` on
the `authDomain`. Generated, that is `<project>.firebaseapp.com`, which is a
*third party* to a page served from `<project>.web.app` or a custom domain — and
Safari will not give a third party IndexedDB, where Firebase Auth keeps the
session. Signing in on an iPhone failed with `An unknown error occurred: Error:
Database is closing/hidden [unknown]` on exactly that.

Firebase Hosting serves `/__/auth/` on every site in the project, so following
the page's own host makes the helper same-origin whatever domain is in use.
`localhost` is excluded: a dev server is not Hosting and serves no helper, so it
keeps the generated domain.

Two separate lists have to know about every host the app is served from, and
they live in different consoles:

1. **Firebase → Authentication → Settings → Authorized domains.** `web.app` and
   `firebaseapp.com` are there by default; a custom domain has to be added.
   Forgetting shows up as `unauthorized-domain`.
2. **Google Cloud Console → APIs & Services → Credentials → the OAuth 2.0
   client** ("Web client (auto created by Google Service)"). Its *Authorized
   redirect URIs* must contain `https://<host>/__/auth/handler`, and its
   *Authorized JavaScript origins* `https://<host>`.

The second is the one that catches people, because moving `authDomain` moves
the redirect URI with it. Firebase registers only the `firebaseapp.com` handler
when it creates the OAuth client — never the `web.app` twin — so an app served
from `web.app` gets:

```
Error 400: redirect_uri_mismatch
redirect_uri=https://<project>.web.app/__/auth/handler
```

Add that exact URI to the OAuth client. Google's propagation is not instant; a
few minutes of the same error afterwards is expected rather than a sign it did
not take.

Serving the app from `<project>.firebaseapp.com` instead avoids the console
step entirely — both domains serve the same Hosting site, so the helper is
still same-origin and that handler is already registered. It costs a permanent
URL change, including any installed PWA, which is usually the worse trade.

Mobile browsers also sign in by redirect rather than popup
(`AuthRepository.redirectSignIn`): a popup backgrounds the page that opened it,
and iOS closes a hidden page's IndexedDB connections. The two changes go
together and in that order — `signInWithRedirect` is *more* dependent on a
same-origin helper than the popup was, so redirecting without the domain fix
would make an iPhone worse rather than better.

### Why hosting sends `Cache-Control: no-cache`

`firebase.json` sets `no-cache` on every hosted file. Without it, Hosting
defaults to `max-age=3600` on *everything* — including `index.html` and the
service worker — so a returning device wouldn't even ask whether a new build
exists until an hour after a deploy.

`no-cache` means "revalidate before using", not "don't store". Hosting sends
strong ETags, so unchanged files come back as tiny `304`s. It applies to
everything because none of Flutter's web output is content-hashed in its
filename (`main.dart.js` is always `main.dart.js`), so a stale HTTP cache
could hand the service worker an old copy of a file while it is installing a
new version — it asks for each with `cache: 'reload'` as well, for the same
reason.

It does not make the app depend on the network: offline, the service worker
serves its own copy, and the headers only decide how fresh an *online* load
is. See [Opening with no connection](#opening-with-no-connection-34).

## Background push notifications (KAN-156) — built, not deployed

> **Status: dormant.** The code is complete and merged, but the Cloud Function
> has never been deployed, so **the live app does not send notifications** and
> the reminder switches are hidden. Nothing here is described as a feature of
> the running app — treat it as ready to enable, not as working.
>
> Kept rather than deleted because enabling it is a billing decision, not a
> development one: the three steps below are all that stand between this and
> working. Do not describe it as a shipped feature until they are done.

Feed reminders can be delivered while the app is closed, via Firebase Cloud
Messaging + a scheduled Cloud Function. This needs a few one-time steps that
**can't be automated** (billing + a device permission):

1. **Upgrade to the Blaze plan** — Cloud Functions require it (there's a free
   tier; a scheduled 15-min job is well within it).
2. **Generate a Web Push key** — Firebase console → Project settings → Cloud
   Messaging → *Web configuration* → **Generate key pair**. Build the web app
   with it:
   ```bash
   flutter build web --dart-define=VAPID_KEY=<your-web-push-public-key>
   ```
3. **Deploy the function** (the reminder engine, in `functions/`):
   ```bash
   cd functions && npm install && npm run deploy
   ```
   It runs every 15 minutes: for each baby it takes the last feed that resets
   the clock — skipping snacks and solids — adds each caregiver's own reminder
   interval, and pushes anyone now overdue whose device token is registered
   (`fcmTokens/{token}`), respecting their quiet hours and grace period.
4. In the app, open **Settings → Background reminders** and toggle it on to
   grant notification permission and register this device.

### Why the reminder switches may not be there

**Settings → Background reminders** and **Quiet hours** are hidden unless the
build carries a `VAPID_KEY`. Both only govern pushes sent by the function
above, so without that setup they are switches with nothing behind them — and
quiet hours would read "no reminders 10 PM – 7 AM" when no reminder can arrive
at any hour. Supplying the key at build time (step 2) brings both back;
`backgroundRemindersAvailable` in `lib/features/notifications/push_service.dart`
is the single check.

The key stands in for the whole setup because it is the part the app can see.
It does **not** prove the function is deployed — if the switches appear but no
notification ever arrives, check step 3.

The in-app "next feed" chip works with none of this: it is computed on the
device from the last feed plus your chosen interval. The above only adds
notifications when the app isn't open.

## Security & billing protection (#78)

Public web deployments (`a-baby-app` / `a-babyapp.web.app`) are self-serve, so
enable **Firebase App Check** before sharing the URL widely to stop automated
scripts from hammering Firestore:

1. **Create a free reCAPTCHA v3 key** at
   <https://www.google.com/recaptcha/admin/create>:
   - Choose **Score based (v3)** (free, works on Firebase Spark without billing).
   - Add domain `a-babyapp.web.app` (plus any custom app domain).
   - Copy both the **Site Key** (public) and **Secret Key** (private).
2. **Register it in Firebase Console** (`a-baby-app`):
   - **Build → App Check → Apps** → select your web app → **reCAPTCHA v3** →
     paste the **Secret Key** → Save.
3. **Add the public Site Key to GitHub Actions Variables** (not Secrets — site
   keys ship in the browser bundle):
   - Repo **Settings → Secrets and variables → Actions → Variables → New
     repository variable**:
     - Name: `PUBLIC_APP_CHECK_RECAPTCHA_SITE_KEY`
     - Value: `<your reCAPTCHA v3 Site Key>`
   - *(Optional)* Set `PUBLIC_APP_CHECK_RECAPTCHA_PROVIDER` to `enterprise` if
     using reCAPTCHA Enterprise instead of v3.
4. **Deploy and verify before enforcing:**
   - Run **Actions → Deploy Public → Run workflow**.
   - Sign in on `https://a-babyapp.web.app` and log an entry.
   - In **Firebase Console → App Check → APIs → Cloud Firestore**, confirm
     verified requests appear in the metrics, then click **Enforce** on **Cloud
     Firestore** (and **Authentication** if shown).
5. **Billing guardrails (if you ever upgrade off Spark to Blaze):**
   - In **Google Cloud Console → Billing → Budgets & alerts**, create email
     budget alerts at **$5, $20, and $50**.
   - Keep **SMS Phone Auth** disabled and **Cloud Storage** media uploads off
     (emoji avatars + JSON-only Firestore records keep costs near zero).
