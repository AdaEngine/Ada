#!/bin/zsh
set -euo pipefail

source_binary="${BUILT_PRODUCTS_DIR}/AdaEditor"
app_resources="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
destination_binary="${TARGET_BUILD_DIR}/${EXECUTABLE_PATH}"
editor_resources="${BUILT_PRODUCTS_DIR}/AdaEditor_AdaEditor.bundle"

if [[ ! -x "$source_binary" ]]; then
    print -u2 "error: Ada Mirror SwiftPM executable is missing at $source_binary"
    exit 1
fi
if [[ ! -d "$editor_resources" ]]; then
    print -u2 "error: Ada Mirror resource bundle is missing at $editor_resources"
    exit 1
fi

/bin/mkdir -p "${destination_binary:h}" "$app_resources"
/usr/bin/ditto "$source_binary" "$destination_binary"
/bin/chmod +x "$destination_binary"
/usr/bin/ditto "$editor_resources" "${app_resources}/AdaEditor_AdaEditor.bundle"
