# TabSwitch

TabSwitch returns you to recently used Safari tabs from the keyboard. Tap Control+Tab to jump to your last tab. Hold Control to see your recent tabs in a strip and pick one.

Requires macOS 15 or later. Built and tested on macOS 27.4 with Safari 27.4 and Xcode 27.3.

## Set up

There is no ready-made download yet. [Build the app](#build) with your own Apple development team first, then copy it to Applications.

1. Open TabSwitch from Applications.
2. In Safari, open Settings > Extensions and turn on TabSwitch.
3. Choose "Always Allow on Every Website" so tabs can show previews.
4. To use it in private windows, also allow it in Private Browsing on the same page.

## Keys

| Keys | Action |
| --- | --- |
| Control+Tab | Next recent tab |
| Control+Shift+Tab | Previous in the strip |
| Arrow keys, strip open | Move through the strip |
| Esc, strip open | Cancel |
| Not set | Close tab and go back |

Change these in TabSwitch Settings. They work only while Safari is the front app.

## Permissions

| Permission | Reason |
| --- | --- |
| Tabs | Read tab titles, addresses and order, and switch or close tabs |
| All websites | Take a picture of the visible tab, draw a preview of tabs not viewed yet, and get each page's icon |
| Storage | Remember tab order when Safari restarts |
| Native messaging | Talk to the TabSwitch app on this Mac |
| App group | Share tab lists and previews between the extension and the app |

TabSwitch does not need Accessibility or Screen Recording access.

## Privacy

TabSwitch has no analytics or accounts, and nothing about your tabs is sent to the developer or an icon service.

The only network requests are for page icons. Safari does not share its icons with extensions, so TabSwitch downloads each icon from the address the open page lists for it, or from `/favicon.ico` on the same site. These requests send no cookies or referrer. In private windows, only icons embedded in the page are used.

Tab titles, site names and previews are stored in `~/Library/Group Containers/TG73Q3A26K.tabswitch`. Full tab addresses are kept in the extension's own Safari storage so that order can be restored. A preview is deleted when its tab closes. Private-window titles and previews are passed to the app in memory and are never written to disk.

## Build

```bash
xcodebuild -project TabSwitch.xcodeproj -scheme TabSwitch -configuration Release -derivedDataPath build build
```

To sign with another team, change `DEVELOPMENT_TEAM` in the project and replace `TG73Q3A26K` in the source and entitlements. The app icon is `App/AppIcon.icon`, which opens in Icon Composer. To redraw the menu bar, toolbar and popup icons, run `swift Tools/MakeIcons.swift "$PWD"`.

`App/DebugDriver.swift` holds test hooks and is compiled only in Debug builds.

## Limits

- A tab that has not been viewed yet shows a preview drawn from its loaded content. Images from other domains appear as gray blocks, and some pages will look simplified. Once you view the tab, a real picture replaces it.
- A tab Safari has not loaded, such as one restored after a restart, keeps its last preview or shows a card with its icon and site name.
- A site with no usable icon shows a globe.
- Safari's start page and other restricted pages cannot be captured.
- If you turn on Mission Control's Control+arrow shortcuts, they may take priority over the arrow keys in the strip.

## Licence

[MIT](LICENSE)
