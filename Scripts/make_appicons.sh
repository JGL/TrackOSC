#!/bin/bash
#
# Renders the Mac app icons with Design/render_icons.swift and writes each
# app's Icon Composer document, <app folder>/AppIcon.icon: a background
# gradient (a fill in icon.json) under one full-bleed layer holding the
# figure, the arcs and the badge. macOS draws the icon's shape itself, so
# every icon is full size (a ready-made squircle picture in an asset
# catalogue is only shown full size when macOS recognises its outline, and
# it did not for the amber icons, which ended up small inside a grey box).
# Xcode also makes the fallback AppIcon.icns for macOS 15 from the same
# document. The README copies in Images/ are rendered from the documents
# by Icon Composer's ictool, so they show what the Dock shows.
#
# Usage: Scripts/make_appicons.sh [icon names…]     (all when none given)
#
# Icon name → app folder → Images basename.

set -euo pipefail
cd "$(dirname "$0")/.."

MAP=(
    "receiver:Receiver:icon-mac-receiver"
    "sender-mac:SenderMac:icon-mac-sender"
    "recorder:Recorder:icon-mac-recorder"
    "speaker:Speaker:icon-mac-speaker"
    "router:Router:icon-mac-router"
    "colours:Colours:icon-mac-colours"
    "particles:Particles:icon-mac-particles"
    "text:Text:icon-mac-text"
    "synth:Synth:icon-mac-synth"
    "costumes:Costumes:icon-mac-costumes"
    "costumes3d:Costumes3D:icon-mac-costumes3d"
)

WANTED=("$@")
RENDER_DIR=$(mktemp -d)
trap 'rm -rf "$RENDER_DIR"' EXIT

ICTOOL="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"

# The renderer prints one "fill <name> <top colour> <bottom colour>" line per Mac icon.
FILLS=$(swift Design/render_icons.swift "$RENDER_DIR" ${WANTED[@]+"${WANTED[@]}"} | grep '^fill ')

for entry in "${MAP[@]}"; do
    IFS=: read -r NAME FOLDER IMAGE <<< "$entry"
    if [[ ${#WANTED[@]} -gt 0 ]] && ! printf '%s\n' "${WANTED[@]}" | grep -qx "$NAME"; then
        continue
    fi
    [[ -d "$FOLDER" ]] || { echo "skip $NAME: no $FOLDER/ yet"; continue; }
    case "$NAME" in
        receiver) STEM="AppIcon-macOS" ;;
        sender-mac) STEM="AppIcon-macOS-sender" ;;
        *) STEM="AppIcon-macOS-$NAME" ;;
    esac
    read -r _ _ TOP BOTTOM <<< "$(grep "^fill $NAME " <<< "$FILLS")"

    ICON="$FOLDER/AppIcon.icon"
    rm -rf "$ICON"
    mkdir -p "$ICON/Assets"
    cp "$RENDER_DIR/$STEM-layer-1024.png" "$ICON/Assets/figure.png"
    cat > "$ICON/icon.json" <<JSON
{
  "fill" : {
    "linear-gradient" : [
      "$TOP",
      "$BOTTOM"
    ]
  },
  "groups" : [
    {
      "layers" : [
        {
          "glass" : false,
          "hidden" : false,
          "image-name" : "figure.png",
          "name" : "figure"
        }
      ],
      "shadow" : {
        "kind" : "neutral",
        "opacity" : 0
      },
      "specular" : false,
      "translucency" : {
        "enabled" : false,
        "value" : 0.5
      }
    }
  ],
  "supported-platforms" : {
    "squares" : [
      "macOS"
    ]
  }
}
JSON

    if [[ -x "$ICTOOL" ]]; then
        "$ICTOOL" "$ICON" --export-image --output-file "Images/$IMAGE.png" --platform macOS --rendition Default \
            --width 512 --height 512 --scale 1 > /dev/null
    else
        echo "no ictool in this Xcode: Images/$IMAGE.png is the plain squircle render"
        sips -z 512 512 "$RENDER_DIR/$STEM-1024.png" --out "Images/$IMAGE.png" > /dev/null
    fi
    echo "wrote $ICON and Images/$IMAGE.png"
done
