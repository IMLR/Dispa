# Dispa

Dispa is a macOS menu bar app that helps you line up your Mac’s built-in display with one or more external monitors at a point you choose. Once aligned, Dispa leaves all pointer movement to macOS.

## Build and launch

You need macOS 14 or later and Xcode or the Xcode Command Line Tools with Swift 5.10 or later. If the command line tools are missing, run `xcode-select --install` and finish the installation first.

In Terminal, clone the repository and enter the project folder. Skip this step if you’re already in the repository.

```sh
git clone https://github.com/MichaelYuhe/Dispa.git
cd Dispa
```

Build and open the app from the project root.

```sh
bash scripts/build-app.sh
open build/Dispa.app
```

For later launches, double-click **Dispa.app** in the **build** folder or run `open build/Dispa.app` again. Closing the window leaves Dispa running. Click the crosshair icon in the menu bar to reopen it, or press **⌘Q** while Dispa is active to quit.

## Align your displays

1. Connect your external monitors. In **System Settings → Displays**, choose **Extended display**, turn off mirroring, and arrange the displays roughly where they sit on your desk.
2. With more than one monitor, pick the pair of neighbouring displays under the title. Dispa aligns each pair outwards from your Mac, and displays beyond the moved one move with it.
3. Click **Align**. Move the pointer to the edge of the external monitor closest to your Mac.
4. Match the guide on the external monitor to the crosshair on your Mac. Use the arrow keys or scroll to move the crosshair. Press **Space** to center it.
5. Click to apply the layout or press **Esc** to cancel. Use **Undo** in the main window to restore the previous layout.

## Save and reuse a layout

Under **Mac Position** (or the reference monitor’s name for a monitor pair), click **Click to save** on the highlighted card. The labels describe where your **Mac** sits relative to the monitor. For example, choose **Below** when the monitor is above your Mac.

Dispa remembers one layout each for **Left**, **Below**, and **Right**. When you reconnect the monitor, click a saved card to apply it.
