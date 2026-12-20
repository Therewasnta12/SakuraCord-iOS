# SakuraCord for iOS: Privacy Policy

Last updated: 2026-12-19

SakuraCord for iOS ("SakuraCord", "the app") is an unofficial, open-source
(GPL-3.0) Discord client. It is ported from SakuraCord for macOS, the original
project, to iOS; the iPadOS port is a separate project by someone else. It is not
affiliated with, endorsed by, or sponsored by Discord Inc. This policy explains what the app does with your data.

In short: SakuraCord has no servers of its own, no accounts, no ads and no
analytics or crash-reporting services. Your data stays on your device, except
where the app has to talk to Discord or to a service you choose to use.

## 1. Data we collect

The developer does not collect, receive, store or sell any personal data. There
is no SakuraCord backend and no analytics, tracking or crash-reporting SDKs in
the app.

## 2. Data stored on your device

- **Discord login token and account details.** Stored in the iOS Keychain so you
  stay signed in. They are never sent anywhere except to Discord.
- **Apple ID credentials (only if you use the built-in signer).** If you use the
  app's built-in sideloading signer, your Apple ID email and password are stored
  in the Keychain and sent only to Apple to sign the app. If you don't use the
  built-in signer, this does not apply.
- **Settings, themes, message cache and media cache.** Stored locally so the app
  works quickly and offline. You can clear them by signing out, resetting the
  account in Settings, or deleting the app.

## 3. Data sent to other services

The app connects to the following, and only for the reasons given:

- **Discord** (discord.com, discordapp.com, cdn.discordapp.com,
  media.discordapp.net, discord.gg). Needed for messages, voice and video, media
  and everything else a Discord client does. Discord's own
  [Privacy Policy](https://discord.com/privacy) applies to this data, and your
  use of Discord is governed by Discord's Terms of Service.
- **GitHub** (github.com). The app checks the project's GitHub releases for
  updates and downloads updates from there.
- **GIF providers** (Tenor, Klipy). When you use the GIF picker, your search
  terms are sent to the provider to fetch results.
- **Link and media previews.** Links in messages can cause the app to load
  content from the linked site (for example YouTube or other websites), which
  lets those sites see your IP address. Discord's own proxy is used where
  Discord provides one.
- **External file hosts (optional).** If you turn on an external upload service
  (such as Catbox or Litterbox), the files you upload go to that service and are
  governed by its policy. This is off unless you enable it.

## 4. Device permissions

The app only asks for access when you use the related feature:

- **Camera and microphone:** video calls, voice channels, and photos you attach.
- **Photos:** attaching photos to messages and saving images you choose.
- **Calendar and Reminders:** adding events from messages, only when you ask.
- **Apple Music:** showing your current song as your Discord status, only if you
  turn on Share Apple Music.
- **Focus status:** reading your Focus state to sync it with your Discord
  status, if you allow it.
- **Notifications and Live Activities:** calls and scheduled events.

You can change these at any time in iOS Settings.

## 5. Security and your control

Sensitive credentials are kept in the iOS Keychain. No system is perfectly
secure, and as an unofficial client the app comes with no warranty (see the
[GPL-3.0 license](../LICENSE)). Signing out and deleting the app removes the
data the app holds on your device. To delete your Discord account or its data,
use Discord's own tools.

## 6. Risk of using a third-party client

Using an unofficial client may break Discord's Terms of Service and could lead
to action against your Discord account. You use SakuraCord at your own risk.

## 7. Children

Discord requires users to be at least 13 (or the minimum age in your country).
SakuraCord is not intended for anyone below that age.

## 8. Changes

If this policy changes, the new version will be published in this repository
with an updated date.
