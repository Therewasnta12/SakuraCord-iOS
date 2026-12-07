# Changelog

## 1.0 Beta 2

SakuraCord 1.0 Beta 2 makes reactions, threads and long-press menus work properly on iPhone, smooths out scrolling, typing and search, and adds an in-app changelog.

### Messages and reactions

- Added a full-height emoji picker sheet for reactions on iPhone, replacing the cramped popover.
- Improved timeline scrolling by drawing messages in reusable tiles instead of a window that jumped as you scrolled, and by cutting the work done on every scrolled frame.
- Fixed typing lag by no longer rebuilding the keyboard on every composer update.

### Threads, menus and toolbar

- Changed the thread browser to open as a sheet on iPhone, without opening the keyboard straight away.
- Changed the phone's More (») button to use a system menu that closes properly.
- Fixed app commands escaping the Apps menu on iPhone; they now stay inside it.
- Added a closing animation to long-press menus, so they shrink back into the item you pressed instead of vanishing.
- Changed menu submenus to open as nested menus on iPhone.
- Fixed popovers appearing underneath the toolbar's glass.
- Improved the search button so the search bar opens straight away instead of stalling while the keyboard appears.

### Servers

- Fixed the server guide banner making the guide wider than the screen.
- Fixed the Channels & Roles switcher disappearing on Browse Channels.

### Profiles and friends

- Fixed profile frame art being cut off by the edge of the phone's profile card.
- Fixed the Add Friend tab waiting for the keyboard before opening.

### About and changelog

- Added the SakuraCord logo, the 1.0 Beta 2 version and Source links to the About page.
- Added release notes for every iOS beta to the in-app Changelog, shown on your theme background.

**Full Changelog:** [beta...Sakuracord-beta2](https://github.com/Therewasnta12/SakuraCord-iOS/compare/beta...Sakuracord-beta2)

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
