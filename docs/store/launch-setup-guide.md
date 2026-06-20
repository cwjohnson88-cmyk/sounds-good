# Sounds Great — Launch Setup Guide (Lemon Squeezy + Google Play)

Current as of June 2026. Two parts: (1) the Windows desktop product on Lemon Squeezy with
license keys, (2) the phone app on Google Play.

---

## PART 1 — Lemon Squeezy: the Windows desktop product

You'll add this as a **new product in your existing Practical Path store** (no new account).
Lemon Squeezy is the merchant of record — it handles sales tax/VAT for you. Its fee is
**5% + $0.50 per sale**. License keys are built in (enabled per product variant).

### Steps
1. Sign in at **app.lemonsqueezy.com** → select your **Practical Path** store.
2. **Products → New product** (the "+ New product" button).
3. **Name:** `Sounds Great — Desktop (Windows)`. Add a description (reuse the selling points;
   keep it experiential — no health claims).
4. **Pricing:** one-time / single payment, **$19.99**. (Not a subscription.)
5. **Deliverable (the file they download):** under the product's files, **upload the Windows
   build** — zip the contents of the Release folder (the `.exe` + its DLLs/`data/` folder, or
   an installer if you make one) and upload that `.zip`. Lemon Squeezy hosts it and gives each
   buyer the download after purchase.
6. **Cover image:** use the lotus / feature graphic.
7. **Enable license keys** — in the product's **variant settings** (a simple product has one
   default variant), find the **License keys** section and toggle it **ON**
   ("Generate license keys for this product"). Then set:
   - **Activation limit: `3`** — one key can be activated on up to 3 machines, then no more.
     (Stops a buyer from sharing it with the whole internet; leaves room for their own PC +
     a reinstall/second machine.)
   - **License length: "Does not expire"** — so the key is perpetual (a one-time purchase,
     not a yearly thing).
8. **Save / Publish** the product.
9. **Copy the checkout URL** (Share / "Buy" link). That's the value to paste into `WINDOWS_URL`
   on the website page (`src/pages/apps/sounds-good/index.astro`) to turn the "Coming soon"
   Windows button into a real **Buy** button.
10. **Make a TEST key for me** so I can build + verify the in-app activation:
    - Flip the dashboard to **Test mode**, do a **test checkout** (test card), and copy the
      license key from the test order's receipt/confirmation. (Test-mode keys work with the
      License API for verification.) Send me that key.

### How the anti-piracy works (so you know what to expect)
- Each sale → a unique key, emailed in the receipt.
- The desktop app activates the key **online once** via Lemon Squeezy's License API
  (`activate`), stores the result, then runs offline; the **activation limit (3)** caps how
  many machines a key unlocks. This stops casual copying/sharing. It is not unbreakable (no
  downloadable file is), but it's the standard, sensible protection.

API endpoints the app will use (client-side, the key itself is the credential — no secret):
`POST /v1/licenses/activate`, `/v1/licenses/validate`, `/v1/licenses/deactivate`.

---

## PART 2 — Google Play: the phone app

### First, the big decision: account type (this sets your timeline)
- **Personal account** — needs only a government ID, but **new personal accounts must run a
  closed test with 12 testers opted-in for 14 continuous days** before you can apply for
  production (public) release. So: ~2+ weeks before it's public, and you need 12 real testers.
- **Organization account** — **exempt from the 12-tester rule** (can go straight to production
  after review), but requires a free **D-U-N-S number** from Dun & Bradstreet (can take a few
  days to a couple weeks to issue) + business details.

**Recommendation:** if Practical Path is something you can get a D-U-N-S for, the
**Organization** account is faster to *public launch* and looks more professional. If you want
to start *today*, go **Personal** and line up 12 testers (friends/family/communities) while the
rest is prepared — the 14-day clock can run in the background.

### Steps
1. Go to **play.google.com/console** → **Sign up** / Get started.
2. Choose **Personal** or **Organization** (per above).
3. **Pay the one-time $25 registration fee** (real, non-prepaid card).
4. **Identity verification:** upload your government ID (personal), or your D-U-N-S number +
   business documents (organization). Approval is usually a few hours to ~2 business days.
5. **Create app:** Dashboard → **Create app**. Name `Sounds Great`, default language, type
   **App**, **Free** (with in-app purchases).
6. **Work the "Set up your app" checklist** (Google walks you through it):
   - **Privacy policy URL:** `https://practicalpathpdfs.com/apps/sounds-good/privacy/` (live).
   - **Ads:** declare **No ads**.
   - **Content rating:** fill the questionnaire (this app rates Everyone).
   - **Target audience:** adults / 18+ (it's an adult tool; avoids the Kids/Families regime).
   - **Data safety:** declare **collects/shares nothing** (your data-safety.md covers this).
   - **App access:** all features available without a login (note the trial auto-starts).
   - **Government apps / Financial features / Health:** No.
7. **Store listing:** paste title + short + full descriptions (you have all four languages in
   `docs/store/store-listing.md`), upload the **icon (512×512)**, **feature graphic
   (1024×500)**, and **phone screenshots** (you still need to capture these — see
   `docs/store/screenshots-and-device-test.md`). Pick category (Music & Audio).
8. **Create the in-app product:** Monetize → **Products → In-app products → Create product**.
   - Product ID: `full_unlock` (we'll wire the app to this exact id).
   - Type: **one-time (managed) product**, price **$19.99**. Activate it.
   - (No subscription/trial here — the 7-day trial is handled inside the app, not by Play.)
9. **Upload the app (signed AAB):** build with `flutter build appbundle --release` (signed with
   your upload keystore, which you've backed up). Upload to a **Closed testing** track first.
10. **Closed testing (personal accounts):** add **≥12 testers** (an email list or a Google
    Group), share the opt-in link, and keep them opted-in **14 continuous days**. Then the
    Dashboard lets you **apply for production access**.
11. **Production release:** create a production release, upload the AAB, roll out → Google review
    (typically 1–7 days) → live.

### Code still required at launch (my side — I do these once the products exist)
- **Wire Google Play Billing** into `purchaseFullUnlock()` against product id `full_unlock`
  (only testable once the app is on a Play testing track).
- **Build + verify the desktop license-activation gate** against your Lemon Squeezy **test key**.
- Remove the dev unlock/tier toggle before the public build.

### What you still need to produce
- **Phone screenshots** for the Play listing (and nice-to-have for the website).
- The **Windows zip** uploaded to Lemon Squeezy.
- The **test license key** sent to me.
