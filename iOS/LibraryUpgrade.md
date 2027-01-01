# TailTag library upgrade

## What happens on first launch

TailTag creates `TailTagLibrary.store` in Application Support. Both sync settings use this file. A CloudKit setup failure leaves the same library available locally. First-time onboarding asks whether to enable sync before opening the library. Sync is off by default. After the library has opened, changing the preference in Settings or replaying onboarding requires a full relaunch.

The banner below the screen title shows “Migrating spottings” and verified counts for the archive currently being imported or recovered. Counts restart when the importer moves to another archive. For iCloud, the banner follows setup, import and export events. It does not estimate a percentage or claim that changes have reached another device.

The importer checks `TailTagLocal.store`, `TailTagSync.store`, `default.store`, `SpottingModel.sqlite` and the original `SpottingEntries` preference. It preserves the source files and preferences. Allow free space for an additional copy of the photos and SQLite working files. No automatic cleanup of the old libraries is scheduled.

The importer saves ten entries at a time and verifies each new entry and its photo bytes using another context. An interrupted run rescans the sources, skipping UUIDs already saved. For a conflicting UUID, an existing destination record takes priority, then the first record in the source order above. Alternate versions stay in their original libraries. Missing photos cannot be reconstructed from empty attachments.

A successful run writes `TailTagLibrary.import.json` atomically. This records the on-device import only. Removing that file can replay the import and restore deleted entries. Preserve it with the database, SQLite sidecars and external storage directories.

If an older version marked the Core Data migration complete, TailTag checks IDs before offering recovery. **Settings → Recover Missing Spottings** adds records missing from the current library, including possible intentional deletions. It never replaces an existing UUID. It can also bring back archived records after a reset.

## Before distributing a build

- Run the TailTag scheme’s library tests. Use a test account and test libraries on physical devices. Keep a backup of the original data.
- Install over 4.0 with sync both enabled and disabled. Compare IDs, metadata, attachment order and bytes. Interrupt a large import midway, relaunch, then delete an entry and relaunch again. Check for duplicates and unintended restorations.
- Check the production schema for `iCloud.com.Josh.TailTag` in CloudKit Console. Verify both SwiftData model types, fields and relationships, including binary assets. Compare the development and production schemas before deploying any changes. See [Apple’s SwiftData sync guide](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices).
- Use two signed-in devices on the same test account with a TestFlight build. Confirm existing data uploads after enabling sync. Add a multi-photo spotting on device A, verify it on B, edit the notes on B, and verify the photos and notes on both devices. Check offline edits, relaunches with sync off and back on, and deletion propagation. Check the actual records on both devices in addition to the event times.
- Exercise low storage and signed-out iCloud. Check that a failed save leaves the form open and a failed upload does not advance its success time. During an incomplete upgrade, available imported records can be browsed read-only.

## Search, Siri and Shortcuts

Spotlight uses a disposable cache of IDs and a SwiftData history token. The first launch after updating replaces TailTag’s spotting index and generates small previews in batches. The cache has no role in migration or iCloud sync. Removing only this cache triggers a rebuild on the next refresh. Spotlight includes spotting notes in the searchable text.

On a test device, verify these paths with the library both open and closed.

- Start with an empty library, let iCloud import a spotting, find its registration in Spotlight, then open it. Rename and delete it on a second device and check that the local result follows each change. Check the thumbnail after a photo arrives separately.
- Try “Show my Emirates A380s” and “What did I spot at Heathrow yesterday?” with matching sample data. Tap individual preview tiles and use **Show More in TailTag** when more than four match. Check **Find Spottings** in Shortcuts for structured results.
- Compare **Count Aircraft** with repeated sightings of one registration. The action returns the number of distinct registrations and speaks both counts. Verify **Registration History**, **Last Spotting**, **Top Airline** and **Latest Photo**. The latest photo action can also return a numbered photo from a specific spotting.
- Try “Log G-XWBA at Heathrow” and check the prefilled form. Cancel and verify no spotting was saved. Repeat and add a photo and airline before saving.
- Check older supported iOS versions with Shortcuts and Spotlight. Verify natural-language Siri AI requests separately on a supported device with Siri AI enabled. The built-in relative-date phrases are English and use the device calendar.

## Support

Ask affected users to keep TailTag installed and avoid resetting it. For an incomplete import, free space outside TailTag and retry. For a persistent failure, collect the app and iOS versions, the on-screen error, approximate library size and any TailTag crash or memory termination report. Preserve the original app container before attempting recovery.
