# Changelog

## 1.0 Beta 4

SakuraCord 1.0 Beta 4 adds a Game Collection board on profiles, wallpaper blur with optional per-chat settings, readable replies over bright wallpapers and spatial audio on AirPods, shows direct-message calls in the system call screen, and decodes Discord data faster with Rust networking. These notes are current as of Beta 4 Preview 4.

### New in Preview 4

- Added CallKit for direct-message calls while the app is running: an incoming ring shows the system call screen with Answer and Decline, and an active call shows the green call pill and lock-screen controls, with mute and hang-up wired to the call. A call that arrives while the app is closed still can't ring.
- Added a send time above the first bubble of each run of messages in one-to-one DMs, in your Time format setting.
- Added Same wallpaper for all chats, which shows the default wallpaper in every chat, and an Add Wallpaper option in a chat's wallpaper menu that picks a photo for it.
- Added Reply shadow to Settings > Interface > Replies, off by default, which darkens and widens the shadow under the glass reply bubble so it stands out from the wallpaper.
- Added Use Public Anisette Server to the built-in signer.
- Changed chat wallpapers to also show in threads and forums, and a newly chosen wallpaper photo now becomes the default wallpaper.
- Changed a thread or forum post's title on iPhone to list its members when tapped, and to take only the width its text needs.
- Changed the thread actions menu and the More menu on iPhone to grow out of their buttons, and the Back button on iPhone to match the menu button's size.
- Changed the media viewer to swipe between attachments and swipe down to close with one gesture over the whole stage, so it works on very small attachments too.
- Changed the forward picker on iPhone to open without raising the keyboard, which left the destination list a few rows tall.
- Changed the built-in signer to say why Apple refused a sign-in registration.
- Fixed the Game Collection board opening behind a profile; it now rises from the bottom above the profile card.
- Fixed header items on iPhone showing over pickers and sheets, and the + menu lifting the whole input bar instead of only its button.
- Fixed a Live Activity for a call left by a killed app still showing as ongoing; it now reads Call ended after about 90 seconds.
- Fixed the soundboard not scrolling because a tile press took the touch.

### New in Preview 3

- Added Reset Sign-in Data to the built-in signer, which deletes the device registration Apple was sent so the next run registers the phone afresh. Before, a rejected registration was sent again every run. Your password, pairing file and libraries are kept.
- Changed sign-in errors in the built-in signer to say Apple couldn't be reached when the cause was a network problem, instead of blaming the password, and to point to Reset Sign-in Data when Apple rejects the device's sign-in data.
- Changed the Apple ID field in the built-in signer to trim a stray space or line break left by pasting.
- Changed checking for updates to say that GitHub is limiting checks from the network when it hits GitHub's rate limit, instead of a generic failure.
- Fixed a sign-in library download cut short leaving a truncated file that the signer took for a complete one; files are now written under another name and moved into place, and the signer checks both libraries.
- Fixed automatic re-signing on a build that has no tagged release; it no longer runs, since signing again would have updated that build to the newest release.

### New in Preview 2

- Added a Game Collection board to profiles: the Game Collection button opens a board of Games in Rotation, Games I Like and Favourite Game, and tapping a game opens its page.
- Added wallpaper blur next to tint, and a Same tint and blur for all chats switch, on by default. Turn it off to set a chat's own tint and blur from the toolbar wallpaper menu; Reset Chats clears them.
- Added Adaptive reply colors and Glass reply bubble to Settings > Interface > Replies, both off by default, so a replied-to line stays readable over a bright wallpaper.
- Added swiping down to dismiss the media viewer for every kind of item; zoomed images still pan.
- Changed the iPhone + menu and other menus opened from a button to grow out of that button, and Schedule Message to open the scheduler directly.
- Changed Edit Profile on iPhone to stack the widget board under the profile and size the card to its content.
- Changed the profile card to sit 8 points in from the display edges so its corners show, and picker sheets to regular glass so text is readable over bright themes.
- Changed the voice grid to square tiles, with screen shares two tiles wide, and the Forum New Post composer to a glass surface without a black backdrop.
- Changed spatial audio to feed the environment node mono at the output's sample rate, which should reduce the fuzz heard on AirPods.
- Fixed the channel name and buttons drawing over the photo picker and other sheets on iPhone.
- Fixed a swipe that started lower and scrolled to the top closing the profile sheet.
- Fixed a stale connected voice channel showing after Discord reported you out of voice.
- Fixed the onboarding channel checkbox showing its name beside the box.
- Fixed the iPhone sign-in card growing taller than the screen when the QR code and an error showed, by removing the QR panel from the phone, and shortened the captcha panel. A captcha that ends in an error now retries once before it is reported as cancelled.
- Fixed attachments that report no dimensions showing as 16:9 in the gallery; they now use the loaded image's shape.

### New in Preview 1

- Added spatial audio on AirPods for videos, voice messages, app sounds and ringtones. Other routes stay stereo, and voice calls are unchanged.
- Improved Rust networking, in Experimental settings: it now decodes REST and Gateway data in Rust. In Rust-only measurements on a Mac, REST page decoding was 40% faster and the Gateway READY event 54% faster, and opening a channel from the cache was 21% to 25% faster. The Rust REST client was removed because URLSession was faster.
- Changed file icons to a coloured icon for each kind of file, such as video, audio, images, PDFs, archives, code and text, in file cards, the media viewer, the composer tray and attachment thumbnails. Before, some showed a faint gray icon that was hard to see.
- Fixed a black flicker and a stutter when the conversation slides aside to open the channel list.

## 1.0 Beta 3

SakuraCord 1.0 Beta 3 brings SakuraCord to Siri, Spotlight and Shortcuts, adds Favorites, pinned channels, scheduled and silent messages, quick reactions, chat wallpapers, bubble colours, in-app updates and a built-in signer, and shows role icons, gradient role colours and music cards. These notes are current as of Beta 3 Preview 7.

### New in Preview 7

- Added Stacked Typing Avatars to Experimental settings, off by default, which shows every typist as a stack inside the typing bubble in iPhone servers and group chats.
- Added swiping between images in the iPhone media viewer, and a tap on the image to hide and show its controls and thumbnail strip.
- Added holding a reaction on iPhone to see who reacted; a tap now toggles the reaction when you lift your finger.
- Changed group chat notifications to name the group, or its members when it has no name, and to show the sender's picture when the message has no image.
- Changed signing and update errors to lead with the likely cause, such as Apple refusing the device's sign-in, a wrong Apple ID or password, an unreadable pairing file, or an install that couldn't reach the phone.
- Moved Focus Sync settings to the Experimental page.
- Fixed the updater offering an older release when GitHub listed it above a newer one.
- Fixed toolbar search closing as soon as you started typing.
- Fixed friend request Accept and Ignore buttons showing only on the last tapped request on iPhone.
- Fixed a dark line across images in tall messages every 128 points.
- Fixed a channel mention at the end of an edited message drawing its pill again over the (edited) marker.

### Security and reliability in Preview 7

- Fixed guide, scheduled event, bot form, PDF and profile connection links opening without the link warning that message links show.
- Fixed an imported settings archive being able to turn off link warnings, media metadata stripping or diagnostics choices, or change the download folder; these are no longer exported or imported.
- Fixed attachment previews and saved media being able to write outside their folders, and saving media now asks before writing a dangerous file type in every case.
- Fixed another member's message being able to mark your pending send as delivered.
- Fixed pasting rich text loading remote content; paste now reads plain text and RTF only.
- Fixed Inbox forum loading following a server that kept reporting more pages.
- Fixed crashes when Discord repeated an ID in a list, or sent a very large mention or member count.
- Fixed crafted Markdown, Lottie stickers, animated images and component emoji being able to use excessive time or memory.

### New in Preview 6

- Added Update and Sign, under General, in place of Software Updates. It shows the newest release with the app icon, size, date and notes, offers Update Now and Re-sign Now, and shows each download, sign-in, signing and install step as it happens.
- Added Automatic Updates, which installs new releases and re-signs SakuraCord when you open it, using the built-in signer.
- Added alerts for updates that fix a security vulnerability, with a notification and a red Fixed Security Vulnerability tag on the update and its notes.
- Added Focus Sync on iPhone, which sets your Discord status while a Focus is on and restores your previous status and custom status when it ends. Add the SakuraCord Status Focus filter to choose Do Not Disturb, Idle or Invisible and an optional custom status, and turn it on in Experimental settings.
- Added Dismiss to messages that failed to send, after Retry when the message can be retried.
- Fixed the bubble tail starting at the top of a sent message and jumping down when the send animation ended on iPhone.
- Fixed the built-in signer stopping with "unsupported instruction 0x0d4091cb".
- Fixed release notes showing raw headings, bullets and hidden markers.
- Fixed update alerts appearing on development builds, and an update alert staying in Notification Center after updating.
- Removed the Mac's update controls and Browse Pull Request Builds from iPhone Settings and its search.

### Siri, Spotlight and Shortcuts

- Added App Intents for DMs, group DMs and server channels, so Siri, Spotlight and Shortcuts can find a conversation's latest message or file, join or start a call, send a message with an optional file, add a message to Calendar or Reminders with its date, send a friend request, and join a server from an invite.

### Channels and Favorites

- Added Discord Favorites, synced with your account: add or remove a channel from its context menu.
- Added Pin Channel to Top for server channels, synced with Discord, which moves pinned channels into a Pinned Channels section.
- Changed the iPhone quick switcher to spring in from the top, and added its search button to server channel lists.

### Messages

- Added Schedule Message to the composer's + menu, with quick times and a custom time up to Discord's 8-day limit.
- Added @silent messages, sent without notifications and marked with a bell-slash.
- Added relative phrases such as "in 5 minutes" to the @time picker.
- Added role icons beside names in the chat, only in servers with the Role Icons perk, and gradient role colours on names.
- Added the typist's picture beside the phone's typing bubble, in channels and DMs.
- Changed sending to convert :name: emoji shortcodes, aliases and skin tones into emoji.
- Changed outgoing bubbles on iPhone to Discord blurple (#5865F2).
- Added quick reactions to the top of the iPhone and iPad message long-press menu, using your most-used emoji.
- Added (edited) after the text of edited messages.
- Fixed the send animation stopping early when the timeline scrolled itself after sending.
- Fixed mention pills in the composer drawing upside down on iOS.
- Fixed the slash-command list not scrolling with a finger drag.
- Fixed unread messages held above the newest staying unread when you scrolled down by touch.
- Fixed the Forward popup's message field sitting under the iPhone keyboard.
- Fixed the slowmode countdown not lining up with the input pill's edge on iPhone.
- Fixed one-character messages getting a wide bubble instead of a round one on iPhone.
- Fixed incoming bubble avatars sitting further from the screen edge than outgoing bubbles.
- Fixed a sent message with a shortcode not matching its pending send.
- Removed the Esc and Return key hints from the iPhone edit bar.

### Appearance

- Added optional chat wallpapers, off by default, with built-in wallpapers, your own photo, a tint slider and per-chat wallpapers.
- Added a message Font size setting in Interface settings.
- Added an outgoing bubble colour setting: Blurple, iMessage, SMS, Theme or Custom.

### Profiles and activity

- Added Listening to Spotify and Apple Music cards on profiles, and showed every activity on profiles instead of only music.
- Added Focus Sync on iPhone, which sets your Discord status while a Focus is on and restores your previous status and custom status when it ends. Add the SakuraCord Status Focus filter to choose Do Not Disturb, Idle or Invisible and an optional custom status, and turn it on in Live Activities settings.
- Added an opt-in Share Apple Music switch, off by default, that shares the song playing in Apple Music as your Listening status.
- Fixed the iPhone profile card springing back instead of closing when swiped down.

### Calls and layout

- Fixed a voice channel's call stage disappearing on iPhone.
- Fixed a side chat's toolbar items getting stuck at the screen edge after the drawer closed on iPhone.

### Media and files

- Fixed a pinched image jumping back to the center when you lift your fingers.
- Fixed the channel pill and » menu showing over the media viewer on iPhone.
- Fixed blank file tiles by drawing an icon for each file type.
- Fixed missing emoji shortcodes, sounds and icons in the iOS build.

### Updates and diagnostics

- Added Update and Sign, which checks GitHub for new releases, notifies you of one, and installs it with the built-in signer or through SideStore or AltStore.
- Added opt-in automatic crash reporting in Diagnostics, off by default.
- Changed Diagnostics and issue reports to name your iPhone or iPad instead of a Mac.
- Added the build's signature expiry date to Update and Sign, with a reminder two days before it expires.
- Added a Beta built-in signer in Update and Sign that signs in with your Apple ID, installs updates, and re-signs the app five days after it was signed.
- Fixed the built-in signer's RSA code being open to the Marvin timing attack, by moving it to the patched RSA library.

### Experimental

- Added an Experimental settings page with an opt-in Rust networking switch, which decodes Discord's message history and Gateway traffic in Rust and connects the Gateway through a Rust WebSocket.

### Performance

- Improved typing by copying the composer's text once per keystroke.
- Improved timestamp updates by caching date formats and parsing timestamp tokens once.
- Improved scrolling and opening conversations by drawing off-screen timeline tiles one per frame instead of all at once.

### Maintenance

- Improved iOS PR check times with Xcode's compilation cache, by booting the test simulator during the build, and by removing the separate dependencies job.
- Updated CI actions to their Node 24 releases.
- Fixed several Beta 3 build failures.
- Improved named releases to publish as soon as the IPA builds, without waiting for simulator tests.
- Fixed changelog entries with inline code crashing the app on iOS.

**Full Changelog:** [Beta2...Beta3](https://github.com/Therewasnta12/SakuraCord-iOS/compare/Beta2...Beta3) · Preview 6: [Security-Patch-Beta-3-Preview-5...Beta-3-Preview-6](https://github.com/Therewasnta12/SakuraCord-iOS/compare/Security-Patch-Beta-3-Preview-5...Beta-3-Preview-6)

## 1.0 Beta 2

SakuraCord 1.0 Beta 2 makes reactions, threads and context menus work properly on iPhone, enhances and optimizes performance across scrolling, typing and search, and fixes a set of phone layout, media, sign-in and first-launch problems.

### Performance

- Enhanced and optimized performance throughout the app, with smoother scrolling, faster typing and quicker menus.
- Improved timeline scrolling by drawing messages in reusable tiles instead of a window that jumped as you scrolled.
- Improved scrolling further by cutting about 2 ms of layout work from every scrolled frame.
- Fixed typing lag by no longer rebuilding the keyboard on every composer update.
- Fixed the search capsule freezing while it opened.

### Messages and media

- Added a full-height emoji picker sheet for reactions on iPhone, replacing the cramped popover.
- Changed scroll edges to use a soft blur everywhere, including under the phone Settings title.
- Changed the phone timeline's top blur to end at the middle of the Dynamic Island, so messages under the toolbar buttons stay sharp.
- Changed pinch-to-zoom in the media viewer to zoom around your fingers instead of the image's centre.
- Fixed tapping an @, # or : suggestion in the composer doing nothing.
- Fixed the text caret sitting a few points off the text in the composer.
- Fixed the composer footer slipping under the keyboard on iPhone.
- Fixed the gap beside message bubbles on iPhone.
- Fixed finger drags on iPhone starting a text selection before a reply swipe or opening the sidebar.
- Fixed the typing indicator being hard to read over the wallpaper on iPhone.
- Fixed the back swipe on iPhone starting a message edit; swipe-to-edit now stays on iPad.
- Fixed the channel pill and toolbar sitting over the media viewer's buttons.

### Threads, menus and toolbars

- Added animations when context menus close, and stopped the closed menu's preview from lingering.
- Changed context-menu submenus, such as Mute Server, to open as nested menus on iPhone instead of expanding inline.
- Changed the thread browser to open as a sheet on iPhone, without opening the keyboard straight away.
- Changed the phone's More (») button to use a system menu that closes properly.
- Changed the Messages header buttons to match the toolbar icons, and added a back button over the phone's member list and search.
- Redesigned the channel topic popover to show the channel's icon and name above the topic, with long topics scrolling instead of growing the popover.
- Fixed thread and forum post toolbars on iPhone pushing the title under the Follow Post bell.
- Fixed app commands escaping the Apps menu on iPhone; they now stay inside it.
- Fixed popovers appearing beneath the phone's toolbar glass.
- Fixed the Threads icon showing black in the iPhone overflow menu.
- Fixed the search magnifier sitting off-centre in the collapsed search capsule.

### Servers, profiles and friends

- Fixed the first channel category missing its glass pill on iPhone.
- Fixed server folder icons poking out of the folder's rounded corners on iPhone.
- Fixed server guide banners stretching the page past the screen edge.
- Fixed the Channels & Roles switcher disappearing on Browse Channels, which left no way back, and made it fit on iPhone.
- Fixed the last member in member lists sitting under the home indicator.
- Fixed profile frame art being cut off by the edge of the phone's profile card.
- Fixed the Add Friend tab waiting for the keyboard before opening.

### Settings, sign-in and About

- Added the SakuraCord logo, the version and Source links to the About page, and an in-app changelog with these release notes.
- Changed the accent colour picker to use swatches instead of a wheel, with larger tap targets, and kept the accent separate from the theme gradient.
- Changed the update warning to mention iOS and link to this app's releases.
- Fixed a crash when opening a release in Settings › About › Changelog.
- Fixed the Reset App confirmation briefly turning into the Sign Out one as it closed.
- Fixed the Theme Designer growing wider than the screen at larger interface sizes.
- Fixed first launch stalling on the restoring screen until the notification permission prompt was answered.
- Fixed the phone sign-in page not scrolling when an error pushed the QR code off screen.
- Fixed the captcha panel opening larger than its checkbox before the challenge starts.
- Fixed the empty Changelog and Acknowledgements pages hiding the theme.

### Accessibility

- Improved VoiceOver labels for the media picker's tabs and the GIF favourite star.
- Fixed two-digit rank numbers being cut off in the Live Activity priority list at larger text sizes.

### Maintenance

- Changed the app to target iPhone only.
- Added an unsigned device IPA built with Xcode 27.3, committed after each merged PR and attached to tagged releases, and a workflow for publishing named releases.
- Split iOS CI into dependency, build-and-test and IPA stages with cached Swift packages, arm64-only builds, and no duplicate runs for branches with an open PR.
- Fixed the IPA build failing on a data-race error in the animated emoji overlay and on a type-check timeout in the media viewer.
- Fixed incomplete HTML comment stripping in the issue-context agent script.

**Full Changelog:** [beta...Beta2](https://github.com/Therewasnta12/SakuraCord-iOS/compare/beta...Beta2)

## 1.0 Beta 1

SakuraCord 1.0 Beta 1 is the first iOS build of SakuraCord, ported from the macOS app.

### Phone layout

- Added the iOS port, built from its own Xcode project with the shared app code under `macOS/`.
- Added glass category pills with the chevron at the trailing edge, glass selection rows, and an inline Customize / Browse Channels picker.
- Kept the toolbar and title pills visible, with extra actions behind the » menu.
- Changed the drawer to open onto server pages, with rounded onboarding answer rows.

### Profiles

- Opened profiles as a bottom card from member lists that closes with a full swipe down, with glass and content moving together.
- Hid Add Friend on bot profiles and fixed role dot colours.

### Calls and Live Activities

- Added a live mic-level waveform for calls, a reworked Dynamic Island and a wrapping call dock.
- Added a Live Activities switch (on by default) and padded the scheduled-event Dynamic Island with a wider countdown.

### Composer and appearance

- Added animated emoji in the composer that stay in step with edits.
- Added an accent colour hue and saturation wheel.
- Showed server events by default.

### Maintenance

- Added an iOS build and test workflow, and updated vulnerable JavaScript and Go dependencies used by tooling.
