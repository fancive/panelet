# Release Panelet

Increment both version fields in `Info.plist` and push the reviewed main commit. Use the [release script](https://github.com/fancive/homebrew-tap#release-from-the-signing-mac) on a Mac with a local Developer ID Application certificate and a notarytool profile in Keychain.

```sh
export NOTARY_PROFILE="your-local-profile"
python3 ../homebrew-tap/scripts/release.py panelet --publish ~/panelet-notes.md
```

Omit `--publish` and the notes path to run the tests, universal build, signing, Apple notarization and archive verification without releasing. The publishing step creates a draft, compares GitHub's SHA-256 digests, publishes a versioned tag and updates the Homebrew cask. The installed app and its permissions are untouched.

Panelet requires cross-application Accessibility APIs for its core window actions. These APIs are [incompatible with App Sandbox](https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox).
