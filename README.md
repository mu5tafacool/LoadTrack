# LoadTrack

A small, light system monitor for macOS. It shows CPU, GPU and RAM use on the desktop and in the menu bar, which apps are using them, and how much network data you used today.

![LoadTrack in its Large and Medium sizes, with sample data](docs/preview.png)

<img src="docs/menu-bar.png" width="384" alt="The menu bar values and the top 10 apps and network use that open below them, with sample data">

## Features

- **Desktop panel** in two sizes. It sits behind your windows, and you can drag it anywhere.
  - **Medium:** CPU, GPU and RAM, plus the performance (P) and efficiency (E) cores.
  - **Large:** also a 5-minute graph and a table of the top apps by CPU, GPU and RAM, and today's network use.
- **Menu bar text** with the same three values, stacked in one narrow column. Click it to see the top 10 apps and today's network use. The panel and the menu bar text can be turned on and off separately.
- **Network today:** received (↓) and sent (↑) data, below the top apps. It starts again at midnight, or when you reset it.
- **Light by design:** it updates every 5 seconds without animations, pauses while the display sleeps (only the network total is still counted), and reads the app table only while it is visible.

## Lighter than Activity Monitor

Measured side by side on a Mac with an M4 chip and macOS 27, with the Large panel fully visible and the menu bar text on:

| | CPU (share of one core) | Memory |
|---|---|---|
| **LoadTrack** | about 0.8% | about 40 MB |
| **Activity Monitor** | about 2.6% | about 135 MB |

That is about a third of the CPU and a third of the memory. LoadTrack's memory can briefly be higher after it starts or draws. Activity Monitor also shows far more detail, and the values vary with the Mac and what it is doing.

## Install

Paste this into Terminal:

```bash
git clone https://github.com/mu5tafacool/LoadTrack.git && ./LoadTrack/scripts/install.sh
```

It builds the app in under a minute, puts it in `/Applications` (replacing an older copy) and opens it. You can delete the `LoadTrack` folder afterwards.

- You need macOS 14 or later. GPU use per app and the P/E split need Apple silicon.
- You do **not** need Xcode, only Apple's free Command Line Tools. If they are missing, macOS offers to install them. Accept, wait until it is done, and paste the command again.

## Use

- **Click** the text in the menu bar to see the top 10 apps. Click again, or anywhere else, to close them.
- **Click the list** of top apps to open Activity Monitor for more detail.
- **Double-click** (or right-click) the text, or right-click the panel, to open the settings.

To start the network total again, choose **Reset Network Usage** in the settings. There you can also change the size, choose what is shown, and quit. If you turned both off, open LoadTrack again to bring the menu bar text back. There is no Dock icon.

To start it with your Mac, turn on **Open at Login** in the settings. It is off at first.

## Good to know

- LoadTrack is an app with its own panel, not a WidgetKit widget, so it is not in the macOS widget gallery. macOS limits how often widgets refresh, which is too rare for live values.
- CPU values are a share of **all** cores. Activity Monitor uses one core as 100%, so its numbers per app are higher: on a Mac with 10 cores, 13% there is 1.3% here. It also lists every process on its own, while LoadTrack adds helper processes to their app.
- Apple silicon shares one memory between CPU and GPU. The GB value under GPU is already part of RAM.
- macOS does not let apps read the CPU and RAM use of system services such as WindowServer. The table shows "–" for them.
- **Network today** counts Wi-Fi and Ethernet traffic, including traffic inside your local network, and only while LoadTrack is running.
- Because it reads the use of other apps, the app is not sandboxed. It makes no network connections and stores only its own settings and the network total of the day.
- GPU values come from counters of the graphics driver that Apple does not document, so a macOS update could change them.

## Development

The tests need Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`):

```bash
xcodegen generate
xcodebuild -project LoadTrack.xcodeproj -scheme LoadTrack -destination platform=macOS test
```

## Uninstall

Turn off **Open at Login** if you use it, quit LoadTrack from its menu, then move `/Applications/LoadTrack.app` to the Trash.

## License

[MIT](LICENSE)
