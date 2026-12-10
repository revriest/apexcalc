# CalcQI — Google Play submission pack

Everything here is prepared so the final build is one command. Read section 6
for the order of operations.

---

## 1. Ready-made assets (in this folder)

| File | Spec | Play requirement |
|---|---|---|
| `icon-512.png` | 512×512 PNG, **fully opaque**, full-bleed square | App icon — 512×512, 32-bit PNG ✅ |
| `feature-graphic.png` | 1024×500 PNG, no transparency | Feature graphic — 1024×500 ✅ |
| `screenshots/*.png` | 1080×1920 (9:16) | Phone screenshots — 2–8 required ✅ (4 supplied) |

**These three are the only files you upload.** Everything else (`tools/`, `twa-manifest.json`,
`.well-known/`) is build tooling, not a submission asset.

> **Icon note — don't add rounded corners.** `icon-512.png` is a solid indigo square with no
> transparency anywhere (verified: zero pixels below alpha 255). Google Play applies its own
> rounded mask to app icons, so a pre-rounded icon gets masked twice and shows a pale seam.
> The rounded-corner versions used inside the banners are generated separately for that purpose.

Screenshots were captured from the live site with headless Chrome, so they show
the app's real UI and real computed results:

| File | Page |
|---|---|
| `screenshots/1-home.png` | Calculator index |
| `screenshots/2-bmi.png` | BMI Calculator |
| `screenshots/3-ingredient.png` | Ingredient Weight Converter |
| `screenshots/4-tdee.png` | TDEE & Macro Calculator |

Optional: re-capture later for a dark-theme look, or swap in captures that show
a result being changed. Play rejects screenshots containing star ratings,
"install now" wording, or other-device frames — none of these have those.

---

## 2. Store listing copy

**App name** (≤30 chars)
```
CalcQI: 34 Calculators
```

**Short description** (≤80 chars)
```
34 free calculators in one app: everyday, maker, media, fitness and finance.
```

**Full description** (≤4000 chars)

```
CalcQI puts 34 focused calculators in a single, fast app.

Every calculation runs entirely on your device — no account, no sign-up, and
the numbers you type are never sent anywhere. Open it, get your answer, close it.

WHAT'S INSIDE

Everyday
Tip split, percentages, unit conversion, age and date difference, discounts,
fuel cost and mileage.

Maker & Craft
3D print cost estimator, pizza dough and NY-style dough formulas, sourdough
levain builder, laser cutting and CNC costing, resin casting volumes, and an
ingredient weight converter that handles different cup standards.

Creator & Media
Video bitrate and file size, depth of field, camera field of view and crop
factor, ND filter exposure, timelapse intervals, and inverse-square light
falloff.

Fitness & Body
BMI, body fat percentage, FFMI, TDEE and macros, one-rep max, calories burned,
Wilks and DOTS scores, heart rate zones, and running pace.

Finance & Trading
Compound interest, mortgage payments, position sizing and risk, dividend
reinvestment, crypto ROI, and average-down break-even.

WHY CALCQI

• Works offline once loaded
• No account, no sign-up, no ads
• Your inputs stay on your device
• Clear results with the reasoning shown, not just a number
• Light and dark themes, installs to your home screen

CalcQI is a utility for quick, well-explained numbers. Health and finance
calculators are estimates for general information, not medical or financial
advice.
```

---

## 3. Store settings

| Field | Value |
|---|---|
| App category | **Tools** |
| Contact email | `contact@calcqi.com` |
| Privacy policy URL | `https://www.calcqi.com/privacy.html` |
| Contains ads | **No** |
| In-app purchases | **No** |
| App access | All functionality available without login, no credentials needed |
| Target audience | **13+ / adults** (do not select any children age bands) |
| Government app | No |
| News app | No |

---

## 4. Data safety answers

The app loads Vercel Web Analytics — cookieless, aggregate, no user identifiers.

- **Does your app collect or share any required user data types?** → **Yes**
  (declare it — the honest answer, and the one the privacy policy states)
- **Data types:** *App activity → App interactions*
- **Collected or shared?** → **Collected** (not shared with third parties)
- **Purpose:** *Analytics*
- **Is this data required or optional?** → Collected automatically
- **Is the data encrypted in transit?** → **Yes** (HTTPS)
- **Do you provide a way to request data deletion?** → No account or stored
  personal data exists; the privacy policy gives `contact@calcqi.com` for requests
- **Are any of these data types used for advertising?** → **No**
- **Is any data used to track users across other apps/websites?** → **No**

Calculator inputs are **not** transmitted and should **not** be declared as
collected — state that in the description if asked.

---

## 5. Content rating questionnaire

- Violence, sexuality, language, controlled substances → **No** to all
- User-generated content or social features → **No**
- Shares user location → **No**
- Purchases → **No**
- Expected rating: **Everyone / PEGI 3**

---

## 6. Build and submission order

**Prerequisites:** Play Console account (one-time **$25**), Node.js 18+, JDK 11+
(all present on this machine). Android SDK is downloaded by Bubblewrap on first
run.

```powershell
# From the repository root
powershell -ExecutionPolicy Bypass -File tools\build-twa.ps1
```

That script:
1. Detects Java and sets `JAVA_HOME`
2. Creates `android.keystore` if missing (you choose the password)
3. Runs Bubblewrap `init` + `build` → produces the `.aab`
4. Reads the SHA-256 signing fingerprint and writes `.well-known/assetlinks.json`
5. Prints the commit/deploy steps

Then:

1. **Deploy the asset links file** — commit `.well-known/assetlinks.json` and push.
   Verify `https://www.calcqi.com/.well-known/assetlinks.json` returns JSON
   containing your SHA-256. **Without this the app shows a browser URL bar.**
2. **Upload** `android/app/build/outputs/bundle/release/*.aab` to Play Console
   (Internal testing track first). Enrolling in **Play App Signing** happens here.
3. **⚠️ Add the Play signing fingerprint.** Google **re-signs** your bundle, so the
   certificate Android checks is Google's, not your upload key. Copy it from
   **Test and release → Setup → App signing key certificate → SHA-256**, then:

   ```powershell
   powershell -ExecutionPolicy Bypass -File tools\build-twa.ps1 -ExtraFingerprint <PLAY_SHA256>
   git add .well-known/assetlinks.json && git commit -m "Add Play signing fingerprint" && git push
   ```

   Both fingerprints then live in `assetlinks.json` (safe — Android accepts a list).
   Skip this and the installed app will show a URL bar even though your upload
   key is listed correctly.
4. Complete listing, Data safety (section 4) and content rating (section 5).
5. Roll out to **Internal testing**, install from the opt-in link, and confirm
   there is **no URL bar** before promoting further.

## 6b. Account-wide reality check

A **new personal** developer account must run a **closed test with 12+ testers for
14 continuous days** before it can apply for production. Organisation accounts are
exempt. This is the longest lead time in the whole process — start it early.

---

## 7. Expectations to set before you start

- **New personal developer accounts must run a closed test with at least 12
  testers for 14 days** before you can promote to production. Plan for it; it is
  the most common surprise.
- **Identity verification** can take a day or two.
- **Keep `android.keystore` safe and private.** It is git-ignored. Lose it and
  you cannot publish updates to the same listing — you would have to ship a new
  app with a new package name.
- **Back up** the keystore and its password in a password manager.

## 8. Why this approach (TWA) and not a rewrite

- One codebase: the app renders the live site, so every website update ships to
  the app instantly with **no second release**.
- Bubblewrap is Google's own tool for exactly this.
- Play supports TWAs; the Digital Asset Link is what makes it feel native
  (no URL bar, real splash screen, home-screen icon).
- **Apple:** a WKWebView wrapper of an existing site is routinely rejected under
  Guideline 4.2. Don't attempt the App Store without genuine native features.
