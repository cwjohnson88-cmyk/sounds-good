# Sounds Great — Google Play submission checklist

Last updated: 2026-06-14

## Build & signing (DONE)
- **Upload keystore created:** `app/android/app/upload-keystore.jks` (alias `upload`).
  Credentials in `app/android/key.properties` (git-ignored). **BACK BOTH UP somewhere safe** —
  if you lose the keystore you must reset the upload key via Play support.
- Release builds now sign with this key automatically (`app/android/app/build.gradle.kts`).
- **Signed App Bundle:** `app/build/app/outputs/bundle/release/app-release.aab` — this is the file
  you upload to Play (Play needs an `.aab`, not the `.apk` we side-load for phone testing).
- Version: `1.0.0+1` (pubspec `version:` — bump the `+N` build number for every new upload).
- App ID: `com.soundsgood.sounds_good`.

## Store assets (DONE — in docs/store/)
- App icon: 512×512 — export from `branding/icon_master.png` (or regenerate at 512).
- Feature graphic: `docs/store/feature_graphic.png` (1024×500). ✓
- Listing copy (title/short/full description, EN + ES): `docs/store/store-listing.md`.
- Data safety answers: `docs/store/data-safety.md`.
- Privacy policy (LIVE): https://practicalpathpdfs.com/apps/sounds-good/privacy/

## Store assets (TODO — needs the phone)
- **Screenshots:** 2–8 phone screenshots (min 2). Easiest: take them on the phone during testing
  (power + volume-down), or ask me to auto-grab a set with `adb screencap` while you hold on each
  screen. Good ones: Playground, My Music (with album art), Sleep · Drift, Composer, splash.

## Play Console steps (YOU do these, in order)
1. Create a Google Play **developer account** ($25 one-time) if not already.
2. **Create app** → name "Sounds Great", language English (US), app type: App, **Free or Paid**:
   - Plan is **free app + one-time in-app "Full unlock" ($19.99)** → choose **Free**.
3. **Internal testing** track → upload `app-release.aab` → add your email as a tester → install via the
   opt-in link. (Lets you test the real signed build + billing before public release.)
4. **Store listing:** paste copy from `store-listing.md`, upload icon + feature graphic + screenshots.
5. **Content rating** questionnaire (it's an entertainment/music app, no objectionable content).
6. **Data safety** form: fill from `data-safety.md` (recordings/music stay on device; no data collected).
7. **App content:** privacy policy URL (above), target audience (adults — NOT kids), ads = none.
8. **In-app product:** create a managed product, ID `full_unlock`, price $19.99 (see billing TODO below).
9. Roll out to internal testing → verify → then Production.

## Remaining code step — wire Google Play Billing (NEXT)
The purchase flow is currently a single swap-point: `purchaseFullUnlock()` in `app/lib/upgrade.dart`
(debug-only unlock today). To go live we add the `in_app_purchase` plugin and implement:
- query product `full_unlock`, launch purchase, listen to the purchase stream,
- on success call `Entitlements.instance.setFull()`, plus a **Restore purchases** button.
This only works once the app exists on Play (internal testing) with the matching product ID and the
app is signed with the upload key — which is why it comes after the upload above.

## Before public launch
- Remove the **dev "full unlock" toggle** in the About dialog (`app/lib/disclaimer.dart`) — keep it for
  now so you can test paid-tier features during your testing days.
- Final compliance copy pass (no health/medical claims — already enforced).
- Swap the practicalpathpdfs.com landing "Coming soon" for a real Play Store button once live.
