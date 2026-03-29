# Doggy Bag 🐾

A macOS utility to identify and package all data associated with a specific application into a portable zip archive for easy migration or backup.

## Usage

```bash
./doggybag.sh <path_to_app>
```

Example:
```bash
./doggybag.sh /Applications/Safari.app
```

## How it works

1.  **Extracts Bundle Identifier**: Reads the `CFBundleIdentifier` from the app's `Info.plist`.
2.  **Scans Library Folders**: Searches standard macOS locations (Application Support, Caches, Preferences, etc.) for files matching the bundle ID or app name.
3.  **Deep Search**: Uses `mdfind` (Spotlight) to locate files in `~/Library` that might have arbitrary names but are associated with the app.
4.  **Review & Prune**: Opens the list of found files in your default editor (`vim` by default) so you can remove any items you don't want to package.
5.  **Creates Doggy Bag**: Packages the selected files into a zip archive, preserving their relative paths.

## Restoration

The generated `.zip` file contains a `restore.sh` script. To restore the data on another machine:

1.  Unzip the doggy bag.
2.  Run `./restore.sh`.

Restoring may require `sudo` for system-wide files.
