# Sounds Great — Google Play setup, step by step

A do-it-tomorrow walkthrough. Plain language, in order. Check each box as you go.
Anything marked **[DECIDE]** is a choice we should make together first; **[I DO]** is
a code step I handle, not you.

---

## What's already done (so you're not starting cold)
- Signed **App Bundle** to upload: `app/build/app/outputs/bundle/release/app-release.aab`
- **App icon** 512×512 (from `branding/icon_master.png`)
- **Feature graphic** 1024×500: `docs/store/feature_graphic.png`
- **Screenshots**: `docs/store/screenshots/` (6 phone shots)
- **Listing copy** (title / short / full description, EN + ES): `docs/store/store-listing.md`
- **Data safety answers**: `docs/store/data-safety.md`
- **Privacy policy (live)**: https://practicalpathpdfs.com/apps/sounds-good/privacy/
- App package name (fixed, can't change later): `com.soundsgood.sounds_good`

Keep this folder open tomorrow — almost everything you paste comes from `docs/store/`.

---

## Two decisions to make BEFORE we start
1. **[DECIDE] Account type — Personal or Organization.**
   - *Personal*: fastest, free of extra paperwork. Good if it's just you.
   - *Organization*: shows a company as the developer; needs a **D-U-N-S number**
     (free but can take days to get). Only pick this if you want a registered
     business as the seller of record.
   - Recommendation: **Personal** now — you can still set the *public* developer
     name buyers see (e.g. "Practical Path").

2. **[DECIDE] Heads-up on the new-account testing rule.**
   Google now requires brand-new **personal** developer accounts to run a
   **closed test with ~12 testers for 14 continuous days** before you're allowed
   to publish to **production** (the public store). So the realistic timeline is:
   set up → internal/closed test now → ~2 weeks of testers → then go public.
   We'll line up testers (you, friends, a few emails) as part of this.

---

## Phase 1 — Create the developer account  (~30–45 min, mostly waiting)
1. Go to **play.google.com/console** and sign in with the Google account you want
   to own this (use a long-term one — this account *is* the developer identity).
2. Click **Create account / Get started**, choose **Personal** (per decision #1).
3. Pay the **one-time $25** registration fee.
4. Complete **identity verification** — Google will ask for legal name, address,
   and usually a **government ID** + sometimes a selfie. Have your ID ready.
   - This can take anywhere from minutes to a couple of days to approve.
5. Set your **public developer name** (what shows under the app) — e.g.
   "Practical Path". Add a support email (cwjohnson88@gmail.com is fine).

> If approval is pending, you can still do most of Phase 2–3 in the meantime.

---

## Phase 2 — Create the app
1. In Play Console: **All apps → Create app**.
2. Fill in:
   - **App name:** Sounds Great
   - **Default language:** English (United States)
   - **App or game:** App
   - **Free or paid:** **Free**  (we sell the $19.99 unlock *inside* the app)
3. Accept the declarations (developer program policies, US export laws).
4. Create. You'll land on the app dashboard with a setup checklist — we'll work
   down it.

---

## Phase 3 — Upload the app (Internal testing first)
Internal testing is the fast lane: it gets the real signed app onto phones in
minutes, before any public review.
1. Left menu → **Testing → Internal testing → Create new release**.
2. **App signing:** when prompted, **let Google manage app signing** (recommended).
   You upload with our upload key; Google re-signs for distribution. (Our upload
   keystore + password are saved in `app/android/key.properties` — keep that
   backed up; you generally won't need it again once Google holds the app key.)
3. **Upload** `app-release.aab`.
4. **Release name / notes:** "1.0.0 – first internal build" (anything).
5. **Save → Review release → Start rollout to Internal testing.**
6. **Testers tab:** create an email list, add your address (and any friends).
   Copy the **opt-in link**, open it on the phone, accept, then install from Play.
   - This replaces the side-loaded APK with the real store build.

---

## Phase 4 — Fill out the required declarations
(Play won't let you publish until these are green. All answers come from our docs.)
1. **Store listing** (Grow → Store presence → Main store listing):
   - Short + full description: paste from `docs/store/store-listing.md`
   - App icon (512), feature graphic (1024×500), phone screenshots — upload from
     `docs/store/`.
   - (Optional) add the Spanish listing from the same file.
2. **App content** (Policy → App content) — work through each:
   - **Privacy policy:** paste https://practicalpathpdfs.com/apps/sounds-good/privacy/
   - **Ads:** No ads.
   - **Data safety:** answer from `docs/store/data-safety.md` (nothing collected,
     recordings/music stay on device).
   - **Content rating:** fill the questionnaire — it's a music/entertainment app,
     no objectionable content (expect "Everyone").
   - **Target audience:** **adults / 18+** (NOT children — keeps us out of the
     Kids/Families rules; the app is a tool for adults).
   - **Government app / news / etc.:** No.
3. **App access:** "All functionality available without special access" (no login).

---

## Phase 5 — The $19.99 in-app unlock  **[I DO + you create the product]**
The purchase button in the app currently only unlocks in debug. To take real
money it needs two halves:
1. **[You, in Play Console]** Monetize → **Products → In-app products → Create**:
   - **Product ID:** `full_unlock`  (must match exactly — don't change it)
   - **Name:** Full Unlock
   - **Price:** $19.99
   - Activate it.
2. **[I DO, in code]** wire the `in_app_purchase` plugin into the existing single
   swap-point (`purchaseFullUnlock()` in `app/lib/upgrade.dart`) + a "Restore
   purchases" button, then build a new AAB for you to upload.
   - This can only be *tested* once the app + product exist on Play (above), which
     is why it comes after Phase 3–4.

---

## Phase 6 — Test, then go public
1. Confirm on the phone (from the internal build): play music, the soundscapes,
   and the purchase flow once billing is wired.
2. **Closed test** (if required for a new personal account): Testing → Closed
   testing → add your ~12 testers → keep it running **14 days**.
3. After the test window, Play Console will offer **Apply for production access** —
   fill the short form.
4. **Production → Create release → upload the final AAB → roll out.**
5. Google review (often 1–3 days, sometimes longer for a first app).

---

## Phase 7 — After it's live  **[I DO]**
- Swap the "Coming soon" on practicalpathpdfs.com/apps/sounds-good for a real
  **Google Play** button.
- Remove the dev "full unlock" toggle from the About dialog before that final
  production build.
- Flip the social campaign's "Coming soon to Google Play" lines to "Now on
  Google Play" (one edit + regenerate).

---

## Quick cheat-sheet of what you'll paste tomorrow
| Field | Where it's from |
|---|---|
| App name | Sounds Great |
| Short/full description | `docs/store/store-listing.md` |
| Icon / feature graphic / screenshots | `docs/store/` |
| Privacy policy URL | practicalpathpdfs.com/apps/sounds-good/privacy/ |
| Data safety answers | `docs/store/data-safety.md` |
| App bundle | `app/build/app/outputs/bundle/release/app-release.aab` |
| In-app product ID | `full_unlock` ($19.99) |
| Package name | com.soundsgood.sounds_good |

Have your **government ID** and a **payment method** ready for Phase 1.
