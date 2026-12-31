# StorageDock

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A small dock for the edge of your Mac's screen that shows where your disk space goes, and helps
you clear it.

| Overview | Largest items | Dynamic Island style |
|:---:|:---:|:---:|
| ![Overview panel](docs/images/overview.png) | ![Downloads panel](docs/images/category.png) | ![Dynamic Island style](docs/images/island.png) |

The pictures use made-up data.

- **Overview:** free space, a usage bar, every category, and memory.
- **Categories:** Applications, Developer, Documents, Downloads, Messages and Photos. Click one to
  list its largest items with their size and when they were last opened.
- **Clean up:** select items, then **Move to Trash** or **Show in Finder**. Moving asks first, and
  **Undo** stays up for 8 seconds. Nothing is ever deleted for good.
- **Your style:** left or right edge, or a Dynamic Island at the top. Solid, glass, frosted, or
  matched to your wallpaper. Auto-hide tucks it away until you hover.

## Install

You build it on your own Mac. You need macOS 14 or later and Xcode (free, from the App Store; open
it once so it can finish installing).

1. Click the green **Code** button, then **Download ZIP**, and open the ZIP.
2. In Terminal, type `cd `, drag the folder in, and press Return.
3. Run `./build.sh`.
4. Move `StorageDock.app` to Applications and open it. Look for the drive icon in the menu bar.

macOS may ask to let StorageDock see your Documents, Desktop and Downloads. To measure Messages and
some Library folders too, add it under System Settings → Privacy & Security → **Full Disk Access**.
After a rebuild, macOS may ask for these again.

## Using it

- Click a bubble to open it. Click outside or press Esc to close it.
- Drag the handle under the edge dock to move it up or down.
- The gear bubble has the style, theme, placement, auto-hide and Start at login.
- The drive icon in the menu bar shows or hides the dock, rescans, and quits.

**Whole libraries are protected.** Your Photos library and the Messages attachments folder show
their size but can't be moved to the Trash from here. Remove items in the Photos or Messages app.

## Privacy

StorageDock makes no network connections. It reads file names, sizes and dates to build its lists,
and keeps only your dock settings.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Released under the [MIT license](LICENSE).
