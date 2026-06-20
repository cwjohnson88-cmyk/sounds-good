# Google Play — Data Safety form answers (Sounds Great)

This is the strongest selling point of the app, and it makes the form simple:
**Sounds Great collects nothing and shares nothing. Everything stays on the device.**

Fill the Play Console → App content → Data safety section as below. (Re-confirm against
the live Play policy wording at submission time; this reflects current app behavior.)

## Summary answers
- **Does your app collect or share any of the required user data types?** → **No.**
- **Is all of the user data encrypted in transit?** → N/A (no data is collected or
  transmitted; the app makes no network calls for user data).
- **Do you provide a way for users to request that their data be deleted?** → Data lives
  only on the device; users delete it by deleting their recordings/scenes in-app or
  uninstalling. (Select "No data collected"; no deletion request flow is needed.)

## Per-category (all = Not collected)
- Location — Not collected
- Personal info (name, email, etc.) — Not collected (no accounts, no sign-in)
- Financial info — Not collected (purchases handled by Google Play Billing; the app
  never sees payment data)
- Health & fitness — Not collected
- Messages — Not collected
- Photos / videos — Not collected
- **Audio files / voice recordings** — Not collected. Microphone is used **only on
  device** to record takes the user chooses to make; recordings are saved locally and
  are never uploaded or shared by the app.
- Files & docs — Not collected (imported audio is read locally for playback/mixing only)
- Calendar / Contacts — Not collected
- App activity / App info & performance — Not collected (no analytics, no crash
  reporting SDKs, no ads)
- Device or other IDs — Not collected

## Permissions to declare (and why)
- **RECORD_AUDIO (microphone)** — local voice recording in the Voice module only.
  Audio never leaves the device.
- (No INTERNET-dependent features; the app is offline-first. If the manifest includes
  INTERNET via a plugin, confirm it is unused for user data and note that in review.)

## Reviewer notes (optional, paste into review notes)
Sounds Great is fully offline. It has no accounts, no analytics, no ads, and no network
transmission of user content. Microphone access is used solely for on-device recording
that the user initiates; all recordings, presets, playlists, and exported MP3s are stored
locally and controlled by the user.

## TODO before submission
- Verify AndroidManifest permissions: only RECORD_AUDIO should be requested for a user
  reason. Remove any unused permissions pulled in by plugins.
- Confirm no analytics/ads SDKs are bundled.
- Privacy policy URL: host a short policy that states the above (Play requires a privacy
  policy URL even when no data is collected).
