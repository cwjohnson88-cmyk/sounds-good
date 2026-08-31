# Sounds Great

Frequency tuning, binaural tones, and music playback.
Flutter — Android and Windows.

This is a **personal build**. Play versionCode continues from the last phone
install (**37**, after build 36).

## Building

```bash
cd app
flutter pub get
flutter run
flutter build apk --release
flutter build windows --release
```

Release signing uses `app/android/key.properties` (git-ignored) and
`upload-keystore.jks`. Keep both off GitHub.

## AI / network

The release APK includes INTERNET so Lemon Squeezy license checks and the
buy page can work. There is no baked-in API key.
