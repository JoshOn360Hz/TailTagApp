# TailTag

TailTag is an aircraft-spotting logbook for iOS. Save photos and details of each sighting, look up a tail number to see where you’ve spotted it before, and explore your spotting history.

## Features

- **Log a sighting.** Choose up to 10 photos and record the registration, airline, location, aircraft type, notes and time. TailTag can suggest the registration and airline using on-device text recognition and fill in the date from photo metadata.
- **Search your logbook.** Combine airlines, aircraft types, locations, notes and dates. Try `Emirates A380` or `Heathrow yesterday`. Registration searches work with or without hyphens.
- **Find spottings in Spotlight.** Open a matching sighting directly from iOS search.
- **Use Siri and Shortcuts.** Look up registration history, find your latest photo, count distinct aircraft, check your most spotted airline or open a prefilled spotting form. You review and save the entry yourself.
- **Personalize the app.** Choose an accent color, appearance and app icon.

## Storage and iCloud

TailTag stores spottings and photos locally using SwiftData. No TailTag account is required. Optional iCloud sync uses CloudKit to keep the library up to date across devices signed in to the same Apple Account.

Enable sync during onboarding or under **Settings → iCloud Sync**. If you change the setting after opening your library, close TailTag completely and reopen it. The same local library is used with sync on or off.

The banner below the header shows migration and sync activity. Settings shows the last successful import and export since launch. Changes can take time to appear on another device.

See the [library upgrade guide](iOS/LibraryUpgrade.md) for details on migration, recovery and testing upgrades from older releases.

## Build and run

The app targets **iOS 18 or later**. Use a Mac with Xcode 27.3 or later to build the project. Siri AI tools require iOS 27.3 or later on a supported device.

1. Open [TailTag.xcodeproj](iOS/TailTag.xcodeproj) in Xcode.
2. Select the **TailTag** scheme and an iPhone simulator or connected iPhone.
3. For a physical device, select your development team under **Signing & Capabilities**.
4. Press **⌘R** to run.

The project uses the bundle ID `com.Josh.TailTag` and CloudKit container `iCloud.com.Josh.TailTag`. If you use your own identifiers, update the signing configuration, [entitlements](iOS/TailTag/TailTag.entitlements) and [CloudKit container ID](iOS/TailTag/Models/PersistenceController.swift) together.

## Tests

Select the **TailTag** scheme and press **⌘U** in Xcode to run the [library and search tests](iOS/TailTagLibraryTests). They cover migration, photo preservation, search filters, statistics, Spotlight updates and shortcut routing.

For release testing, use the [device checklist](iOS/LibraryUpgrade.md#before-distributing-a-build) to verify upgrades and iCloud sync across two devices. Check [Siri and Spotlight](iOS/LibraryUpgrade.md#search-siri-and-shortcuts) on a supported device as well.
