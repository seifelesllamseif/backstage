# Skill Tree (phone app)

A companion app for Backstage. Every task your team marks **Done** grows a
branch on your 3D tree, one branch per label (skill). Habits are private
flowers at its foot. The team garden shows everyone who opted in, ordered by
this week's growth, with no rank numbers.

The app works with **any** self-hosted Backstage. You type your team's
address, sign in with your normal Backstage account, and that's it. Nothing
is baked in.

## Turn it on for a workspace

1. Deploy a Backstage that includes the `tree` plugin (`plugins/tree`).
   Its migration (`plugins/tree/migrations`) runs during `pnpm build`.
2. Admin: **Marketplace → Skill Tree → Install**.
3. Tell the team to get the app and sign in with the address shown in the
   Skill Tree panel on the website.

Branches come from task labels. Label tasks "Design", "Frontend" and so on,
and every labelled task marked Done grows that branch. Unlabelled work still
counts, as general growth.

## Develop

```sh
cd mobile
sh tool/sync_tree.sh     # copy ../public/tree (the shared renderer) into assets/
flutter run              # on a simulator; connect to localhost:3000
```

Run `tool/sync_tree.sh` after every change to `public/tree/`. The web panel,
the public share page and the app all draw the same scene from those files.

Debug builds may use plain `http` to local addresses (`localhost`,
`127.0.0.1`, `10.0.2.2` from the Android emulator, `192.168.*`). Release
builds need https, which every real deployment has.

## Team beta

**iOS (TestFlight)**

1. In App Store Connect, create the app with bundle ID `app.backstage.tree`.
2. In Xcode, open `ios/Runner.xcworkspace` and set your team under
   Runner → Signing & Capabilities.
3. Run `flutter build ipa`, then upload `build/ios/ipa/*.ipa` with Transporter
   (or `xcrun altool`).
4. In TestFlight, add internal testers. No review is needed for internal
   testers.

**Android (Play internal testing)**

1. Create an upload key once:
   `keytool -genkey -v -keystore ~/backstage-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`
2. Create `android/key.properties`. It is gitignored, so never commit it:
   ```
   storeFile=/Users/you/backstage-upload.jks
   storePassword=…
   keyAlias=upload
   keyPassword=…
   ```
3. Run `flutter build appbundle`, then upload
   `build/app/outputs/bundle/release/app-release.aab` to Play Console →
   Testing → Internal testing.

Before each build, bump `version:` in `pubspec.yaml`. The `+N` build number
must go up every upload.

**What to watch in the beta.** Do people open it on day 2 and day 7? Do they
turn on the garden? Do they share a card? If they open it only once, the
growth replay ("+N leaves since you were last here") is the thing to tune.

## Launch

Store accounts are needed: Apple Developer ($99/yr) and Google Play
($25 once). Submission happens from those accounts.

### Listing

- **Name:** Skill Tree for Backstage
- **Subtitle (iOS, 30 chars):** Grow a tree from shipped work
- **Short description (Play, 80 chars):** Every task you ship grows a branch. Watch your skills grow into a 3D tree.
- **Description:**

  > Your work, grown into a tree.
  >
  > Every task your team marks Done grows a branch on your 3D tree, one
  > branch per skill. Ship design work and your Design branch grows. Ship
  > frontend work and Frontend grows. Level up a skill and it bears fruit.
  >
  > • Your tree: watch new growth animate in each time you open the app
  > • Habits: private flowers at the foot of your tree, blooming as you tick them
  > • Team garden: everyone's tree side by side, by this week's growth
  > • Seasons: step away and your tree turns to autumn, then winter. It never
  >   dies. One shipped task brings spring back.
  > • Share cards: show off your tree with a QR to the live version
  >
  > Skill Tree connects to your team's Backstage workspace. You need a
  > Backstage account to sign in.

- **Category:** Productivity
- **Screenshots:** tree tab, habits, garden, share card. Take them at
  6.9" (iPhone Pro Max) and on a Pixel.
- **Review notes (important):** reviewers need a working login. Give them a
  demo workspace address, email and password with some done tasks, for
  example a demo Backstage seeded with a few labelled tasks.

### Privacy answers

- **Data collected:** email address (for sign-in only), linked to the user,
  not used for tracking.
- **Where data lives:** on the team's own Backstage server. The app has no
  backend, analytics or ads of its own.
- **Notifications:** scheduled on the device only. No push server.
- **Account deletion:** accounts belong to the team's Backstage, and an
  admin removes members there. Say this in the App Store "account deletion"
  answer and link the team's Backstage.
- **Privacy policy URL:** required by both stores. Host a short page saying
  the above.

### After launch

Put the store links in the "Get the phone app" box in
`plugins/tree/Panel.tsx` so every workspace's panel points to them.
