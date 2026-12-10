#!/usr/bin/env bash

WALLPAPER_DIR="$HOME/Pictures/Wallpapers"
STATE_FILE="$HOME/.cache/awww-current-wallpaper"

# --------------------------------
# Argument handling
# --------------------------------

DELETE=false
SHOW_CURRENT=false

case "$1" in
    -d|--delete)
        DELETE=true
        ;;
    -c|--current)
        SHOW_CURRENT=true
        ;;
    "")
        ;;
    *)
        echo "Usage: $0 [-d|--delete] [-c|--current]"
        exit 1
        ;;
esac

# --------------------------------
# Checks
# --------------------------------

if ! command -v awww &>/dev/null; then
    echo "Error: awww is not installed."
    exit 1
fi

if [[ ! -d "$WALLPAPER_DIR" ]]; then
    echo "Error: Wallpaper directory not found."
    exit 1
fi

mkdir -p "$(dirname "$STATE_FILE")"

# --------------------------------
# Collect wallpapers recursively
# --------------------------------

get_wallpapers() {
    mapfile -d '' WALLPAPERS < <(
        find "$WALLPAPER_DIR" -type f \
            \( -iname '*.jpg' -o -iname '*.jpeg' \
            -o -iname '*.png' -o -iname '*.webp' \
            -o -iname '*.bmp' -o -iname '*.gif' \) \
            -print0 | sort -zV
    )
}

get_wallpapers
TOTAL=${#WALLPAPERS[@]}

if (( TOTAL == 0 )); then
    echo "No wallpapers found."
    exit 1
fi

# --------------------------------
# Read current wallpaper
# --------------------------------

CURRENT=""

if [[ -f "$STATE_FILE" ]]; then
    IFS= read -r CURRENT < "$STATE_FILE" || true
fi

CURRENT_INDEX=-1

for i in "${!WALLPAPERS[@]}"; do
    if [[ "${WALLPAPERS[$i]}" == "$CURRENT" ]]; then
        CURRENT_INDEX=$i
        break
    fi
done

# --------------------------------
# Show current wallpaper
# --------------------------------

if $SHOW_CURRENT; then
    if (( CURRENT_INDEX == -1 )); then
        echo "No current wallpaper tracked."
    else
        echo "Current wallpaper: $CURRENT"
    fi
    exit 0
fi

# --------------------------------
# Delete current wallpaper
# --------------------------------

if $DELETE; then

    if (( CURRENT_INDEX == -1 )); then
        echo "Error: No current wallpaper tracked."
        exit 1
    fi

    echo
    echo "Current wallpaper:"
    echo "  $CURRENT"
    echo

    read -r -p "Delete this wallpaper? [y/N]: " CONFIRM

    case "$CONFIRM" in
        y|Y|yes|YES)
            if ! rm -- "$CURRENT"; then
                echo "Error: Could not delete wallpaper."
                exit 1
            fi

            echo "Wallpaper deleted."
            ;;
        *)
            echo "Deletion cancelled."
            exit 0
            ;;
    esac

    # Reload wallpaper list
    get_wallpapers
    TOTAL=${#WALLPAPERS[@]}

    if (( TOTAL == 0 )); then
        rm -f "$STATE_FILE"
        echo "No wallpapers remaining."
        exit 0
    fi

    # Next image occupies the deleted image's old index
    INDEX=$((CURRENT_INDEX % TOTAL))

else

    # --------------------------------
    # Select next wallpaper
    # --------------------------------

    if (( CURRENT_INDEX == -1 )); then
        INDEX=0
    else
        INDEX=$(((CURRENT_INDEX + 1) % TOTAL))
    fi

fi

# --------------------------------
# Apply wallpaper
# --------------------------------

NEXT="${WALLPAPERS[$INDEX]}"

echo
echo "Applying wallpaper:"
echo "  $NEXT"

if awww img "$NEXT" \
    --transition-type fade \
    --transition-duration 2; then

    printf '%s\n' "$NEXT" > "$STATE_FILE"
    echo "Wallpaper applied."

else
    echo "Error: Failed to apply wallpaper."
    exit 1
fi
