# LoadTrack

A small, light system monitor for macOS. It shows CPU, GPU and RAM use on the desktop and in the menu bar, and which apps are using them.

![LoadTrack in its Large and Medium sizes, with sample data](docs/preview.png)

## Features

- **Desktop panel** in two sizes. It sits behind your windows, and you can drag it anywhere.
  - **Medium:** CPU, GPU and RAM, plus the performance (P) and efficiency (E) cores.
  - **Large:** also a 5-minute graph and a table of the top apps by CPU, GPU and RAM.
- **Menu bar text** with the same three values. The panel and the menu bar text can be turned on and off separately.
- **Light by design:** it updates every 5 seconds without animations, pauses while the display sleeps, and reads the app table only while it is visible.

## Requirements

- macOS 14 or later. GPU use per app and the P/E split need Apple silicon.
- To build it: Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Install

```bash
git clone https://github.com/mu5tafacool/LoadTrack.git
cd LoadTrack
./scripts/install.sh
```

The script runs the tests, builds the app and puts it in `/Applications`, replacing an older copy.

## Use

Click the text in the menu bar, or right-click the panel, to change the size, choose what is shown, or quit. If you turned both off, open LoadTrack again to bring the menu bar text back. There is no Dock icon.

To start it with your Mac, add it in System Settings > General > Login Items.

## Good to know

- LoadTrack is an app with its own panel, not a WidgetKit widget, so it is not in the macOS widget gallery. macOS limits how often widgets refresh, which is too rare for live values.
- CPU values are a share of **all** cores. Activity Monitor uses one core as 100%, so its numbers per app are higher.
- Apple silicon shares one memory between CPU and GPU. The GB value under GPU is already part of RAM.
- macOS does not let apps read the CPU and RAM use of system services such as WindowServer. The table shows "–" for them.
- For the same reason the app is not sandboxed. It makes no network connections and stores only its own settings.
- GPU values come from counters of the graphics driver that Apple does not document, so a macOS update could change them.

## Uninstall

Quit LoadTrack from its menu, then move `/Applications/LoadTrack.app` to the Trash.

## License

[MIT](LICENSE)
