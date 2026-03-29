#!/bin/zsh

# Check if app path is provided
if [[ -z "$1" ]]; then
    echo "Usage: $0 <path_to_app>"
    echo "Example: $0 /Applications/Safari.app"
    exit 1
fi

# Remove trailing slash if present
APP_PATH="${1%/}"

# Validate app bundle
if [[ ! -d "$APP_PATH" || ! "$APP_PATH" == *.app ]]; then
    echo "Error: '$APP_PATH' is not a valid macOS application bundle."
    exit 1
fi

APP_NAME=$(basename "$APP_PATH" .app)
INFO_PLIST="$APP_PATH/Contents/Info.plist"

if [[ ! -f "$INFO_PLIST" ]]; then
    echo "Error: Info.plist not found in '$APP_PATH/Contents/'. Is this a valid app?"
    exit 1
fi

# Extract Bundle Identifier
BUNDLE_ID=$(defaults read "$INFO_PLIST" CFBundleIdentifier 2>/dev/null)

if [[ -z "$BUNDLE_ID" ]]; then
    # Try using PlistBuddy as fallback
    BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$INFO_PLIST" 2>/dev/null)
fi

echo "========================================================"
echo "Analyzing App: $APP_NAME"
echo "App Path:      $APP_PATH"
echo "Bundle ID:     ${BUNDLE_ID:-Unknown}"
echo "========================================================"
echo ""

# Create a temporary file for the list of discovered items
TEMP_FILE=$(mktemp /tmp/doggybag.XXXXXX)

if [[ ! -f "$TEMP_FILE" ]]; then
    echo "Error: Failed to create temporary file."
    exit 1
fi

# Common locations where macOS apps store data
SEARCH_PATHS=(
    "$HOME/Library/Application Support"
    "$HOME/Library/Caches"
    "$HOME/Library/Preferences"
    "$HOME/Library/Containers"
    "$HOME/Library/Group Containers"
    "$HOME/Library/Logs"
    "$HOME/Library/Saved Application State"
    "$HOME/Library/WebKit"
    "$HOME/Library/HTTPStorages"
    "$HOME/Library/LaunchAgents"
    "/Library/Application Support"
    "/Library/Caches"
    "/Library/Preferences"
    "/Library/Logs"
    "/Library/PrivilegedHelperTools"
    "/Library/LaunchDaemons"
    "/Library/LaunchAgents"
)

# Function to check and print if path exists
check_path() {
    local target="$1"
    if [[ -e "$target" ]]; then
        echo "  [FOUND] $target"
        echo "$target" >> "$TEMP_FILE"
    fi
}

echo "[*] Standard Library Locations:"

for base_path in "${SEARCH_PATHS[@]}"; do
    if [[ -n "$BUNDLE_ID" ]]; then
        check_path "$base_path/$BUNDLE_ID"
        check_path "$base_path/$BUNDLE_ID.plist"
        check_path "$base_path/$BUNDLE_ID.savedState"
        check_path "$base_path/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments/$BUNDLE_ID.sfl2"
    fi
    # Also check by app name since some apps don't use their bundle ID
    check_path "$base_path/$APP_NAME"
    check_path "$base_path/$APP_NAME.plist"
    check_path "$base_path/${APP_NAME} Helper"
done

echo ""
echo "[*] Spotlight Deep Search (~/Library) for '$APP_NAME':"
# Use mdfind to locate files associated with the app in ~/Library that might have arbitrary names
mdfind "$APP_NAME" -onlyin "$HOME/Library" 2>/dev/null | grep -iE "${BUNDLE_ID:-$APP_NAME}|$APP_NAME" | grep -v "$APP_PATH" | while read -r line; do
    echo "  [FOUND] $line"
    echo "$line" >> "$TEMP_FILE"
done

echo ""
echo "========================================================"
echo "Note: Some system directories may require root privileges (sudo) to search thoroughly."
echo "========================================================"

# Remove duplicates and resolve empty lines
sort -u "$TEMP_FILE" -o "$TEMP_FILE"

if [[ ! -s "$TEMP_FILE" ]]; then
    echo "No files found to package. Exiting."
    rm -f "$TEMP_FILE"
    exit 0
fi

echo ""
echo "========================================================"
echo "Opening file list in editor for you to review and prune..."
echo "Delete any lines you DON'T want to include in the doggy bag."
echo "Press [ENTER] to open the editor..."
read -r </dev/tty

# Open the file in editor
${EDITOR:-vim} "$TEMP_FILE" </dev/tty >/dev/tty

# Check if file is now empty after user edits
if [[ ! -s "$TEMP_FILE" ]]; then
    echo "No files left to package. Exiting."
    rm -f "$TEMP_FILE"
    exit 0
fi

# Create staging directory
STAGING_DIR=$(mktemp -d /tmp/app_doggybag_XXXXXX)
mkdir -p "$STAGING_DIR/Home"
mkdir -p "$STAGING_DIR/Root"

echo "Packaging files into doggy bag..."

while IFS= read -r item_path; do
    # Skip empty lines or files/directories that were deleted during vim or don't exist
    if [[ -z "$item_path" || ! -e "$item_path" ]]; then
        continue
    fi

    # Determine if it's Home or Root
    if [[ "$item_path" == "$HOME"/* ]]; then
        # It's a user file
        rel_path="${item_path#$HOME/}"
        dest_dir="$STAGING_DIR/Home/$(dirname "$rel_path")"
        mkdir -p "$dest_dir"
        cp -R "$item_path" "$dest_dir/"
    elif [[ "$item_path" == /* ]]; then
        # It's a root/system file
        dest_dir="$STAGING_DIR/Root/$(dirname "$item_path")"
        mkdir -p "$dest_dir"
        cp -R "$item_path" "$dest_dir/"
    fi
done < "$TEMP_FILE"

# Create restore.sh
cat << 'EOF' > "$STAGING_DIR/restore.sh"
#!/bin/zsh
# Restore script for App Doggy Bag

DIR="${0:A:h}" # Absolute path to directory of the script

echo "Restoring app data..."

if [[ -d "$DIR/Home" ]]; then
    echo "Restoring user data to $HOME..."
    rsync -av "$DIR/Home/" "$HOME/"
fi

if [[ -d "$DIR/Root" ]]; then
    echo "Restoring system data to /..."
    echo "You may be prompted for your password for sudo."
    sudo rsync -av "$DIR/Root/" "/"
fi

echo "Restore complete!"
EOF

chmod +x "$STAGING_DIR/restore.sh"

ZIP_NAME="$(pwd)/${APP_NAME}_doggybag.zip"
echo "Creating zip output file: $ZIP_NAME"

cd "$STAGING_DIR" || exit 1
zip -r "$ZIP_NAME" . > /dev/null
cd - > /dev/null

echo "Cleaning up..."
rm -rf "$STAGING_DIR"
rm -f "$TEMP_FILE"

echo "========================================================"
echo "Done! 🎉 Doggy bag created at:"
echo "$ZIP_NAME"
echo "========================================================"
