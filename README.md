# LETS ELEVATOR - Elevator Simulator

<div align="center">
  <img src="assets/images/menu/appIcon.png" alt="Let's Elevator Icon" width="120" height="120">
  <br>
  <strong>Play with your favorite elevator anytime, anywhere</strong>
  <br>
  <strong>Realistic elevator with only buttons operation</strong>
</div>

## 📱 Application Overview

LETS ELEVATOR is a Flutter app for Android and iOS that simulates operating an elevator.
It offers several modes and customization options for buttons, floors and backgrounds.

### 🎯 Key Features

- **Realistic Elevator Operation**: Authentic elevator-like operation experience
- **Multiple Modes**: Normal mode, 1000 Buttons Challenge, Shimada mode
- **Customizable**: Button shapes and styles, backgrounds, floor numbers and stops
- **Multi-language Support**: Japanese, English, Spanish, French, Korean, Chinese
- **Audio & Vibration Feedback**: Sounds, spoken announcements and haptics
- **Leaderboard**: Game Center and Google Play Games through `games_services`
- **Google Mobile Ads**: Banner ads and rewarded ads that unlock customization
- **In-app Purchase**: One-time premium unlock via RevenueCat
- **Firebase Integration**: Analytics

## 🚀 Technology Stack

### Frameworks & Libraries
- **Flutter**: 3.47.0+
- **Dart**: 3.13.0+
- **Firebase**: firebase_core, firebase_analytics
- **Google Mobile Ads**: google_mobile_ads
- **RevenueCat**: purchases_flutter
- **Game Services**: games_services

### Core Features
- **Widgets**: material_ui, cupertino_ui, imported instead of `package:flutter/material.dart` and `package:flutter/cupertino.dart`, which Flutter 3.47 deprecates
- **Audio**: just_audio
- **Text-to-Speech**: flutter_tts, vendored under `packages/flutter_tts`
- **Vibration**: vibration
- **State Management**: hooks_riverpod, flutter_hooks
- **Localization**: flutter_localizations, intl; `lib/main.dart` passes `AppLocalizations.delegate` and the `GlobalMaterialLocalizations.delegates` of material_ui
- **Environment Variables**: flutter_dotenv
- **Storage**: shared_preferences
- **WebView**: webview_flutter
- **Links**: url_launcher
- **Splash**: flutter_native_splash
- **Launch splash**: held for at least 3 seconds from launch (`lib/splash_hold.dart`); when initialization takes longer, it goes as soon as that finishes
- **Launch splash drawing**: iOS keeps the native splash; Android draws the same splash in Flutter (`SplashOverlay`), which blocks touches until it is removed
- **Ads and consent**: the banner's consent request and ad request start after the launch splash is removed; the Mobile Ads SDK starts at the first banner or rewarded ad load, once the consent check allows ad requests
- **Premium**: Premium users are never sent an ad request: neither the banner nor the rewarded ad loads, and the ads SDK is not started.

`flutter_tts` is a path dependency, not the pub.dev package.
The fork adds Swift Package Manager manifests and an Android Gradle Plugin 9 build, and `pubspec.yaml` records exactly what differs from the published 4.2.5.

## 📋 Prerequisites

- Flutter 3.47.0+ (required by Android Gradle Plugin 9: earlier versions force the Kotlin Gradle Plugin onto modules that AGP 9 compiles itself)
- Dart 3.13.0+
- Android Studio / Xcode
- A Firebase project (Analytics), since `main.dart` calls `Firebase.initializeApp` at startup
- A RevenueCat account for the premium purchase
- `firebase-tools` (`npm i -g firebase-tools`) and `flutterfire_cli` (`dart pub global activate flutterfire_cli`), then `firebase login`

## 🛠️ Setup

### 1. Clone the Repository
```bash
git clone https://github.com/fcb1899v/letselevator_flutter.git
cd letselevator_flutter
```

### 2. Install Dependencies
```bash
flutter pub get
```

### 3. Configuration Files Setup

**Environment variables.** Copy `assets/.env_example` to `assets/.env` and fill in the values.
The template lists every key with what it is for, and is the one place that list is maintained.
`pubspec.yaml` declares `assets/.env`, so the file has to exist or the build fails.
Release builds read the production AdMob ad unit ids from this file, and debug and profile builds use Google's demo ad units (see **Ad unit ids** below).

**Android signing, release only.** The signing file lives outside the repository, at `~/key/keystore/key.properties` or at the path in the `ANDROID_KEY_PROPERTIES` environment variable.
Use `android/key.properties.example` as the template.
Nothing in it ships inside the app, and the two passwords are real secrets: together with the keystore they let anyone publish an update Play accepts as coming from you.
Keep the keystore outside the repository and back both up.
Only release builds read this file, so debug, profile, `flutter test` and `flutter analyze` do not need it.
Build the release with `flutter build appbundle`.
If you run Gradle yourself, give the full task name `assembleRelease` or `bundleRelease`, because an abbreviation such as `bR` stops the build.
A release build stops with a reason if the file cannot be read, a value is missing, or `storeFile` is not an absolute path.

**Ad unit ids, release only.** Release builds read the production AdMob banner and rewarded ad unit ids from `assets/.env`:

```text
ANDROID_BANNER_UNIT_ID=<your Android banner ad unit id>
ANDROID_REWARDED_UNIT_ID=<your Android rewarded ad unit id>
IOS_BANNER_UNIT_ID=<your iOS banner ad unit id>
IOS_REWARDED_UNIT_ID=<your iOS rewarded ad unit id>
```

A release build stops with a reason if either id for its platform is missing, is not an ad unit id, or is one of Google's demo units (publisher `ca-app-pub-3940256099942544`).
It also stops if `assets/.env` holds a key starting with `APPCHECK_`, or if one is passed with `--dart-define` or `--dart-define-from-file`.
Gradle runs these checks for Android, and the Xcode build phase `Verify release config` runs them for iOS.
An Xcode archive uses the defines of the last `flutter` command, so run `flutter build ios --release` right before archiving.
Debug and profile builds use Google's demo banner and rewarded units and ignore these keys.
The demo unit for an inline adaptive request is not the same id as the fixed-size one (`lib/constant.dart`).
No interstitial id is needed, because `lib/admob_interstitial.dart` is commented out in full.

### 4. Firebase Configuration

1. Create a Firebase project.
2. Run `flutterfire configure`.
   It writes the Android and iOS Firebase config files, `lib/firebase_options.dart` and `firebase.json`.
3. None of those files are in git.
   The Android build fails without the generated json, so a fresh clone has to run `flutterfire configure` before building.

### 5. Run the Application
```bash
# Android
flutter run -d <android-device-id>

# iOS (Swift Package Manager: there is no Podfile to install)
flutter run -d <ios-device-id>
```

## 🎮 Application Structure

```
lib/
├── main.dart                # Application entry point
├── homepage.dart            # Main elevator simulator interface
├── menu.dart                # Main menu interface
├── buttons.dart             # 1000 Buttons Challenge page
├── settings.dart            # Settings page
├── premium_page.dart        # Premium purchase page
├── purchase_manager.dart    # RevenueCat purchase and entitlement handling
├── plan_provider.dart       # Premium state provider
├── audio_manager.dart       # Audio management
├── tts_manager.dart         # TTS management
├── games_manager.dart       # Game services, sign-in and score submission
├── floor_manager.dart       # Floor management
├── analytics_manager.dart   # Firebase Analytics events
├── admob_banner.dart        # Banner advertisements
├── admob_interstitial.dart  # Interstitial advertisements (not in use)
├── admob_rewarded.dart      # Rewarded advertisements
├── common_widget.dart       # Common widgets
├── constant.dart            # Constant definitions
├── extension.dart           # Extension functions (UI, navigation, layout)
├── l10n_extension.dart      # Localization helpers, `part of extension.dart`
├── size_extension.dart      # Responsive layout size helpers, `part of extension.dart`
├── splash_hold.dart         # Keeps the launch splash up for at least 3 seconds
├── promo/                   # Cross-promo notice for LETS ELEVATOR ADVENTURE
│   ├── promo_banner.dart    # Notice card under the menu grid, with its close button
│   ├── promo_layout.dart    # Card and menu sizes from the screen size
│   ├── promo_card_text.dart # Heading and body fitting, and whether the card fits
│   ├── promo_video.dart     # Muted animated WebP playback and still image
│   ├── promo_links.dart     # Store links and platform switches
│   ├── promo_store.dart     # Native store sheet and installed check calls
│   ├── promo_config.dart    # Remote Config values and defaults
│   ├── promo_session.dart   # Launch steps and installed check
│   ├── promo_prefs.dart     # Stored counters and close records
│   └── promo_buckets.dart   # Analytics event buckets
└── l10n/                    # Localization
    ├── app_en.arb
    ├── app_es.arb
    ├── app_fr.arb
    ├── app_ja.arb
    ├── app_ko.arb
    ├── app_zh.arb
    └── app_localizations*.dart   # Generated by flutter gen-l10n

assets/
├── images/                # Image resources
│   ├── common/           # Shared images
│   ├── menu/             # Menu images
│   ├── button/           # Button images
│   ├── normalMode/       # Normal mode images
│   ├── 1000Mode/         # Shimada mode artwork
│   ├── realOn/           # Real mode (lit)
│   ├── realOff/          # Real mode (unlit)
│   ├── real1000On/       # 1000 Buttons Challenge (lit)
│   ├── real1000Off/      # 1000 Buttons Challenge (unlit)
│   ├── promo/            # Cross-promo notice videos, stills and the ADVENTURE logo
│   └── settings/         # Settings screen images
├── audios/               # Audio files
├── fonts/                # Font files
└── ja_zh_ko_translation.csv  # Japanese, Chinese and Korean text by key (reference table, not bundled)
```

```
packages/
└── flutter_tts/          # Fork of the published flutter_tts, used through a path dependency
```

`lib/firebase_options.dart` is generated by `flutterfire configure` and is not in git.

## 🎨 Customization

### Button Styles
- Shape: nine entries in `buttonShapeList`, the first three free and the rest unlocked one at a time
- Style: multiple design patterns
- Background: `backgroundStyleList` holds metal, dark, plastic, wood, marble and old

### Floor Settings
- Normal Mode: standard floor numbers (`initialFloorNumbers`)
- 1000 Buttons Challenge: 30-second speed challenge on a large button grid
- Shimada Mode: special configuration
- Every button except 1F can be renumbered.
  The picker offers only the gap between the neighbouring buttons, inside B12..163F, so the panel always reads bottom to top.
  With sixteen buttons the top therefore stops at 12F and the bottom at B4
- The top button always displays as R, whatever floor number it is set to
- Arriving at the top floor speaks the rooftop announcement, not a floor number, for the same reason
- Each button can be set to stop or to bypass, except 1F.
  At least one floor above 1F and one below it must stop, so the last remaining switch on a side is disabled
- Backgrounds unlock one at a time: the first two are free, each of the rest costs its own rewarded video
- Floors unlock one at a time as well.
  Above ground and below it are two independent orders (8F, 14F, 100F, 154F, R / B2, B7, B12), and each side offers its button only on the next one in its own order.
  One unlock covers both the floor number and the stop switch of that button
- Shimada mode keeps its own panel (`shimadaFloorNumbers`).
  It draws one artwork per floor from `assets/images/1000Mode/`, so it must not follow `initialFloorNumbers`.
  A mismatch shows up at runtime, not in `flutter analyze` or `flutter test`
- Button shapes unlock one shape at a time, and a best score of 100 in the 30-second challenge (`unlockAllBestScore`) opens every shape and the button style section at once

## 🏆 Launch and Leaderboard

- Sound, text to speech and Game Center initialise in the background after the first frame, so the first seconds are silent
- Sound and speech only play while the app is visible, and nothing is replayed when it comes back
- A score is submitted when a 30-second run finishes
- A best that fails to send is kept and resent later

## 💳 Premium

A single non-consumable purchase, sold through RevenueCat.
The app checks the entitlement `letselevator_premium` (`premiumEntitlementID` in `lib/constant.dart`), which must match the RevenueCat dashboard.
A premium launch re-checks the entitlement with RevenueCat after the splash and removes the unlock when it is gone (a refund); an unreachable RevenueCat keeps it.
A free device that opens settings asks RevenueCat once per visit and unlocks premium when the store already holds the purchase (a new device needs no Restore tap); an unreachable RevenueCat leaves the app free.

- Removes the banner ad and opens every lock at once
- Reached from the PREMIUM tile in the menu, and from any padlock in settings.
  The padlock is the paid path; the Unlock button beside it is the free one
- Restoring is offered on the same page, as the store guidelines require
- The page stays open until the purchase or restore leaves the user premium, so a cancelled or failed purchase can be retried at once
- While the store answers, a loading cover takes every tap, and the close button and the back gesture do nothing

## 📣 Cross-Promo Notice

The menu shows a notice card under the tile grid that promotes LETS ELEVATOR ADVENTURE.
On the left is a silent video at 3:4, shown whole inside its box (`BoxFit.contain`).
On the right, from top to bottom, are a heading, the ADVENTURE name logo, a short description and a button.
A round close button sits at the top right of the card.
The card is one button: tapping anywhere on it except the close button opens the store page of ADVENTURE.
On Android it opens the Google Play inline install sheet, and when that cannot be opened it opens the Play store page by URL outside the app.
On iOS it opens the App Store sheet inside the app, and when that cannot be opened it opens the App Store URL outside the app.

Files: `lib/promo/` holds the card (`promo_banner.dart`), its sizes (`promo_layout.dart`), its text fitting (`promo_card_text.dart`), the video (`promo_video.dart`), the store links and the native calls (`promo_links.dart`, `promo_store.dart`), the Remote Config values (`promo_config.dart`), the launch steps and the installed check (`promo_session.dart`), the stored counters and close records (`promo_prefs.dart`) and the event buckets (`promo_buckets.dart`).
The menu wiring is in `lib/menu.dart`.

### When the notice is shown

The notice is shown only when all of these hold:

- The platform switch is on.
  Android uses `promoAndroidEnabled` in `lib/promo/promo_links.dart`.
  iOS uses `promoIosEnabled`, and also needs a non-empty `promoAdventureIosAppId` and `promoAdventureIosPt` (`promoShowOnIos()`).
  All three are set, so the switch is on for iOS as well as Android.
- Remote Config `promo_menu_enabled` is true.
- The installed check below has ended and found that ADVENTURE is not installed on the device.
  The check runs after the Remote Config fetch at launch, and no card is built before it ends (`PromoSession.installedChecked` in `lib/promo/promo_session.dart`).
- The card has not been closed today, and has been closed fewer than three times on this device (see "Close button" below).
- The card fits on the screen (see "Card size and text" below).

With the card, the tile grid sits at the top of the space and the card under it.
Without the card, the grid is centred in the space with wider gaps between its rows.

The installed check uses the platform:

- Android asks the native side whether the package `nakajimamasao.appstudio.elevator3d` exists.
  That package must stay in the `<queries>` block of `android/app/src/main/AndroidManifest.xml`, or Android hides it.
- iOS calls `canLaunchUrl` on `nakajimamasao.appstudio.elevator3d://`.
  The same string must stay in `LSApplicationQueriesSchemes` in `ios/Runner/Info.plist`.
  `promoAdventureIosUrlName` in `promo_links.dart` holds that name, but the link builders do not use it.

The check runs at launch and again each time the app is resumed.
Once ADVENTURE is found, the notice is removed from the menu.

For development, `flutter run --dart-define=PROMO_FORCE_IOS=true` turns the iOS switch on in a debug build even when `promoShowOnIos()` is false, such as with `promoIosEnabled` set to `false`.
The define has no effect in profile or release builds, or while `promoShowOnIos()` is true.
A tap on the iOS notice opens a store page only when both `promoAdventureIosAppId` and `promoAdventureIosPt` are non-empty.

### Card size and text

Every size of the card comes from `PromoLayout` (`lib/promo/promo_layout.dart`), which works only from the screen width and height, so the card keeps its proportions on every device.
The card is centred and as wide as the screen allows, up to a cap.
The video is as tall as both the room under the grid and a minimum width for the text column allow, and the text column takes the rest of the card's width.

`planPromoCard` (`lib/promo/promo_card_text.dart`) measures the text with the app's font and decides what the column shows:

- The heading (`promoHeading`) stays on one line and shrinks to fit in Japanese and Chinese, and takes up to two lines in the other languages.
  A heading that needs more than two lines leaves the card out.
- The body is the full text (`promoBody`) when it fits, then the short text (`promoBodyShort`), and otherwise no body.
  A body fits when the space left between the rows of the column stays above a fixed minimum.
- When even the heading, the logo and the button do not fit with that spacing, the card is not shown.
- Japanese breaks lines only between the phrases in `jaBodyPhrases` and `jaBodyShortPhrases`, which must join to exactly the texts in `app_ja.arb`; otherwise the body is measured as one line.
  The other languages break where Flutter's text layout breaks.
- The card ignores the system font size setting, so the drawn text matches the measured text.

The card's texts are the `promoHeading`, `promoBody`, `promoBodyShort`, `promoButton`, `promoAdventureName` and `promoClose` keys in `lib/l10n/app_*.arb`.
The name logo shows the app name, so `promoAdventureName` is read only by screen readers, as part of the card's label with the heading, the body shown and the button.
`promoClose` is the screen reader label of the close button.

### Close button

Tapping the close button removes the card at once and never opens the store.
The card stays away for the rest of that day by the device's local date, and comes back the next time the menu opens on a later day.
After the third close, the card is not shown on that device again.
The close count and the date of the last close are stored under `adventureDismissCountKey` and `adventureDismissedDateKey` (`lib/promo/promo_prefs.dart`), and the app never resets the count.

### Remote Config

The app reads three keys, with the defaults given in `PromoConfig` (`lib/promo/promo_config.dart`).
The app uses these defaults until a fetch succeeds.

- `promo_menu_enabled` (boolean, default `true`): turns the notice on or off.
- `promo_video_patterns` (string, default `p1,p2,p3`): the video patterns to play, separated by commas, in play order.
  Unknown names and repeated names are dropped, and when nothing valid is left all patterns play.
- `promo_video_enabled` (boolean, default `true`): when false, the notice shows only the still image.

The fetch runs at launch, after the first frame, and only when the platform switch is on.
The fetch waits at most 10 seconds (`fetchTimeout`).
The app asks the server only when the last fetch is more than 1 hour old (`minimumFetchInterval`), so a change reaches a device on the first launch after that.
When the fetch fails or times out, the values stay at their defaults for that launch.
The menu reads the values when it builds, so a value that arrives later applies on the next build.

`firebase_core`, `firebase_analytics` and `firebase_remote_config` are a set that must fit the same Firebase iOS SDK version, and `pubspec.yaml` gives each one a minimum version (`^`).
When you raise one minimum, raise all three together, to releases made for the same Firebase iOS SDK version.
`flutter pub get` does not report a mismatch between them, but the iOS build can then fail to resolve the SDK.

### Video

The notice plays three patterns, `p1`, `p2` and `p3`, from `assets/images/promo/`.
Each pattern is an animated WebP at 864x1152 (3:4) with no sound, and each has a `_still` image of its first frame at the same size (`p1_still.webp` and so on).
Frames are 67 ms apart (about 15 fps), and where the same picture repeats, `img2webp` merges it into one longer frame.
The list of known pattern names is `PromoConfig.allPatterns`, so a new pattern needs a new file and a new name in that list.
The name logo is `assets/images/promo/adventure_logo.png`, a 600x141 PNG; the card sizes it with `promoLogoAspect` (`lib/promo/promo_layout.dart`), so a replacement has to keep that aspect ratio.

- The frames are decoded one at a time with `dart:ui` `Codec`.
  No video plugin or audio session is used, so the sound of other apps keeps playing.
- The animation stops when the app is not in front or when the ticker is off, and it resumes where it stopped.
- The still image is shown instead of the animation when the device asks for reduced motion or when `promo_video_enabled` is false.
- Each time a pattern starts, the next pattern is saved, so the next menu opening starts from there.

To make new files, extract the frames at 864x1152 and encode them with the commands below.
Replace the placeholders with your own source file, start time, frame count and crop.
Crop to 3:4 before scaling.

```bash
# Extract frames as PNG at 15 fps, cropped to 3:4 and scaled to 864x1152
ffmpeg -ss <start-seconds> -i <source-file> -frames:v <frame-count> \
  -vf "fps=15,crop=<w>:<h>:<x>:<y>,scale=864:1152:flags=lanczos" f%03d.png

# Animated WebP: 67 ms per frame (about 15 fps), loops forever, lossy quality 75, every frame a keyframe
img2webp -loop 0 -kmax 1 -lossy -q 75 -d 67 f*.png -o p1.webp

# Still image: the first frame
cwebp -q 80 f001.png -o p1_still.webp
```

Do not use `-min_size`: it writes partial frames that the Flutter engine cannot decode, and the animation stops.
`test/promo_assets_test.dart` decodes every frame of the bundled files and checks that each is 864x1152, so run it after re-encoding.

Check each animated file with `webpmux -info`: every frame duration should be a multiple of 67 ms and the loop count 0.

### Analytics events

The events go through `AnalyticsManager` (the Cross-Promo Events section of `lib/analytics_manager.dart`) to Firebase Analytics.
Counts are sent as bucket names from `lib/promo/promo_buckets.dart` (for example launch count `1`, `2`, `3_5`, `6_20` or `21_plus`), and booleans are sent as `0` or `1`.

- `cross_promo_shown`: sent each time the notice appears on the menu, with the launch, ride, day and shown-count buckets, the language, the first pattern, `video_mode` (`video` or `still`) and `body_form`.
  `body_form` is the body the card shows: `full`, `short` or `none`.
- `cross_promo_video_played`: sent once per pattern run, with `completed` set to `1` after the last frame or `0` when the notice leaves before it.
  Pausing does not end a run.
- `cross_promo_tapped`: sent after each tap, once the store open has been tried, with the values of `cross_promo_shown`, the pattern and position of the video, the patterns seen, the visible time, `target_area` (`video`, `text` or `button`), `open_method` set to `sheet`, `market`, `url` or `none`, and `opened`.
- `cross_promo_dismissed`: sent when the close button removes the card, with the values of `cross_promo_shown`, `method` set to `close_x`, `dismiss_count` (this device's close count including this close), and the pattern and position of the video, the patterns seen and the visible time at that moment.
- `cross_promo_store_returned`: sent once after a tap, when the user comes back from the store.
  On iOS the sheet reports `storeClosed`; the other methods count the app resuming.
- `cross_promo_view_ended`: sent when the notice leaves the menu, with the visible time bucket, the patterns seen, whether it was tapped, and `dismissed` set to `1` when the close button removed it.
- `cross_promo_target_found`: sent once per device, the first time ADVENTURE is seen installed.

### Native channel

The Dart side and the native side talk over the method channel `nakajimamasao.appstudio/store_promo`.

- Android (`MainActivity.kt`): `isInstalled` with no arguments returns a boolean.
  `openPlay` with a `url` argument opens the Play inline install and returns `false` when no activity can take the intent.
  The intent targets the package `com.android.vending`.
- iOS (`AppDelegate.swift`): `openAppStore` with `appId`, `ct` and `pt` shows the store sheet and returns whether the product loaded.
  The native side sends `storeClosed` to Dart when the user closes the sheet.

The store links are built in `promo_links.dart`:

- Android inline install: `https://play.google.com/d?id=nakajimamasao.appstudio.elevator3d&referrer=...`, where the referrer carries `utm_source` (the app name), `utm_medium=in_app` and `utm_campaign` (the placement, `menu`).
- Android store page: the same package and referrer on `https://play.google.com/store/apps/details`.
- iOS store page: `https://apps.apple.com/app/id<appId>?pt=<pt>&ct=promo_menu&mt=8`.

## 🌐 Localization

- ARB files live in `lib/l10n/` (en, es, fr, ja, ko, zh)
- Configuration is managed by `l10n.yaml`
- UI code reads strings through `context.xxx()`, defined in `lib/l10n_extension.dart` (a `part of` `lib/extension.dart`), instead of calling `AppLocalizations.of(context)!` directly
- Supported languages: English, Spanish, French, Japanese, Korean, Chinese
- To add a language:
  1. Create `app_xx.arb`
  2. Add the locale to `supportedLocales` if needed
  3. Run `flutter pub get` and rebuild

## 📱 Supported Platforms

- **Android**: API 29+ (Android 10, `minSdkVersion` in `android/app/build.gradle`), compiled and targeted at API 37
- **iOS**: iOS 15.0+ (the Runner target's `IPHONEOS_DEPLOYMENT_TARGET`; the project-level value is 17.0)

## 🔧 Development

### Code Analysis
```bash
flutter analyze   # expected: No issues found!
```

`analysis_options.yaml` leaves out the generated `lib/l10n/app_localizations*.dart`, because the gen-l10n template still writes the deprecated localization delegates.

### Run Tests
```bash
flutter test      # expected: All tests passed!
```

### Build

Release builds read the ad unit ids from `assets/.env`, and Android release builds also need the signing file, both described in **Configuration Files Setup**.
```bash
# Android APK
flutter build apk

# Android App Bundle
flutter build appbundle

# iOS
flutter build ios --release
```

## 📄 License

This project is not open source.
The source is published so that it can be read, and all rights are reserved.
See [LICENSE](LICENSE) for what that permits.
Third-party components keep their own licenses, listed below.

## 🤝 Contributing

Issue reports are welcome.
Pull requests are not accepted, because the code is not licensed for redistribution.

## 📞 Support

If you have any problems or questions, please create an issue on GitHub.

## Licenses & Credits

This app uses the following third-party components:

- Flutter (BSD 3-Clause License)
- material_ui, cupertino_ui (BSD 3-Clause License)
- firebase_core, firebase_analytics (BSD 3-Clause License)
- google_mobile_ads (Apache License 2.0)
- Google Mobile Ads Android SDK (Android Software Development Kit License): `play-services-ads`, pulled in by google_mobile_ads
- Google Mobile Ads iOS SDK (proprietary Google binary; its CocoaPods spec declares only a Google copyright notice, with no open-source license): `Google-Mobile-Ads-SDK`, pulled in by google_mobile_ads
- User Messaging Platform, the consent SDK (Android Software Development Kit License): `com.google.android.ump:user-messaging-platform`, pulled in by google_mobile_ads
- User Messaging Platform on iOS (proprietary Google binary, declared the same way as the iOS ads SDK): `GoogleUserMessagingPlatform`, pulled in by `Google-Mobile-Ads-SDK`
- purchases_flutter (MIT License)
- shared_preferences (BSD 3-Clause License)
- flutter_dotenv (MIT License)
- flutter_tts (MIT License)
- just_audio (MIT License), which bundles ExoPlayer on Android: `androidx.media3:media3-exoplayer` (Apache License 2.0)
- vibration (BSD 2-Clause License)
- games_services (MIT License)
- hooks_riverpod, flutter_hooks (MIT License)
- url_launcher (BSD 3-Clause License)
- webview_flutter (BSD 3-Clause License)
- cupertino_icons (MIT License)
- flutter_svg (MIT License), draws the star padlock in settings
- flutter_launcher_icons (MIT License)
- flutter_native_splash (MIT License)
- path (BSD 3-Clause License)
- intl (BSD 3-Clause License)
- flutter_localizations (BSD 3-Clause License)
- Noto Sans JP Bold (SIL Open Font License 1.1), the Japanese font: `assets/fonts/NotoSansJP-Bold.ttf`, license text in `assets/fonts/OFL_NotoSansJP.txt`
- Noto Sans SC Bold (SIL Open Font License 1.1), the Simplified Chinese font: `assets/fonts/NotoSansSC-Bold.ttf`, license text in `assets/fonts/OFL_NotoSansSC.txt`
- Roboto Bold (SIL Open Font License 1.1), the font for other languages: `assets/fonts/Roboto-Bold.ttf`, license text in `assets/fonts/OFL_Roboto.txt`
- BM DoHyeon (SIL Open Font License 1.1), © Woowa Brothers Corporation, the Korean font: `assets/fonts/bm-dohyeon.regular.ttf`, license text in `assets/fonts/OFL_BMDoHyeon.txt`
- DSEG7 Classic Bold Italic by keshikan (SIL Open Font License 1.1), the floor-number display font: `assets/fonts/DSEG7Classic-BoldItalic.ttf`, license text in `assets/fonts/OFL_DSEG7Classic.txt`
- 5x8 LCD HD44780U A02 by vader381, https://fontstruct.com/fontstructions/show/310233, unmodified (Creative Commons Attribution-ShareAlike 3.0), the LCD-style display font: `assets/fonts/5x8_lcd_hd44780u_a02.ttf`, license text in `assets/fonts/LICENSE_5x8LCD.txt`
- Kaisu Segment by Nakajima Masao App Studio (all rights reserved), the alphabet font of the floor display and the PREMIUM board: `assets/fonts/KaisuSegment-Regular.ttf`, license text in `assets/fonts/LICENSE_KaisuSegment.txt`

For details of each license, please refer to [pub.dev](https://pub.dev/) or the LICENSE file in each repository.
