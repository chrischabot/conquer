#!/usr/bin/env bash
# fetch_starter_assets.sh — downloads the CC0 starter asset pack
#
# Pulls the assets identified in CnC_Godot_Proposal/04_Asset_Catalog.md
# into ProjectConquer/art/. All files are CC0 (Kenney + Poly Haven) or SIL OFL
# (Google Fonts: Orbitron). See each pack's License.txt after extraction.
#
# Sources used (all script-automated):
#   - Kenney (kenney.nl)              CC0       — direct .zip from kenney.nl/media/...
#   - Poly Haven (polyhaven.com)      CC0       — direct .jpg from dl.polyhaven.org
#   - Google Fonts (github.com/...)   SIL OFL   — raw .ttf from raw.githubusercontent.com
#
# Manual download instructions for Quaternius / AmbientCG / Mixamo are printed
# at the end (these vendors don't expose stable direct URLs).
#
# The art/ tree is gitignored; this script is idempotent.

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ART_DIR="$PROJECT_DIR/art"
DL_DIR="$ART_DIR/_downloads"
mkdir -p "$DL_DIR"

# Poly Haven asks every API/CDN client to send a unique User-Agent.
PH_UA="ProjectConquer-fetcher/1.0 (https://github.com/example/ProjectConquer)"

echo "== Project Conquer asset fetcher =="
echo "Target: $ART_DIR"
echo

# Reusable helper: atomic download via .tmp + rename.
download_atomic() {
    local url="$1"
    local out="$2"
    local ua="${3:-}"
    local args=(-L --fail --silent --show-error)
    if [[ -n "$ua" ]]; then args+=(-A "$ua"); fi
    curl "${args[@]}" --output "$out.tmp" "$url"
    mv "$out.tmp" "$out"
}

# -----------------------------------------------------------------------------
# Kenney zipped kits (direct downloads — CC0)
# Each entry: "<pack-slug>|<filename>|<url>"
# -----------------------------------------------------------------------------

KENNEY_ASSETS=(
    "tower-defense-kit|kenney_tower-defense-kit.zip|https://www.kenney.nl/media/pages/assets/tower-defense-kit/a402493eaa-1726471567/kenney_tower-defense-kit.zip"
    "particle-pack|kenney_particle-pack.zip|https://www.kenney.nl/media/pages/assets/particle-pack/f8fe0f8cb8-1677578741/kenney_particle-pack.zip"
    "car-kit|kenney_car-kit.zip|https://www.kenney.nl/media/pages/assets/car-kit/1a312ec241-1775131960/kenney_car-kit.zip"
    "mini-characters|kenney_mini-characters.zip|https://www.kenney.nl/media/pages/assets/mini-characters/bfc7e272b4-1774770718/kenney_mini-characters.zip"
    "modular-space-kit|kenney_modular-space-kit_1.0.zip|https://www.kenney.nl/media/pages/assets/modular-space-kit/8261428a47-1771146076/kenney_modular-space-kit_1.0.zip"
    "nature-kit|kenney_nature-kit.zip|https://www.kenney.nl/media/pages/assets/nature-kit/37ac38a37b-1677698939/kenney_nature-kit.zip"
    "game-icons|kenney_game-icons.zip|https://www.kenney.nl/media/pages/assets/game-icons/1ebf9c14af-1677661579/kenney_game-icons.zip"
    "impact-sounds|kenney_impact-sounds.zip|https://www.kenney.nl/media/pages/assets/impact-sounds/87b4ddecda-1677589768/kenney_impact-sounds.zip"
    "voiceover-pack|kenney_voiceover-pack.zip|https://www.kenney.nl/media/pages/assets/voiceover-pack/3f7f168698-1677589897/kenney_voiceover-pack.zip"
    "ui-audio|kenney_ui-audio.zip|https://www.kenney.nl/media/pages/assets/ui-audio/490d233f68-1677590494/kenney_ui-audio.zip"
    "sci-fi-sounds|kenney_sci-fi-sounds.zip|https://www.kenney.nl/media/pages/assets/sci-fi-sounds/6b296f9ecf-1677589334/kenney_sci-fi-sounds.zip"
)

for entry in "${KENNEY_ASSETS[@]}"; do
    IFS='|' read -r slug fname url <<< "$entry"
    zip_path="$DL_DIR/$fname"
    extract_dir="$ART_DIR/kenney/$slug"

    if [[ -d "$extract_dir" ]] && [[ -n "$(ls -A "$extract_dir" 2>/dev/null)" ]]; then
        echo "[skip] kenney/$slug"
        continue
    fi
    if [[ ! -f "$zip_path" ]]; then
        echo "[fetch] kenney: $url"
        download_atomic "$url" "$zip_path"
    else
        echo "[cache] $zip_path"
    fi
    mkdir -p "$extract_dir"
    echo "[unzip] -> $extract_dir"
    unzip -q -o "$zip_path" -d "$extract_dir"
    echo "[ok]    kenney/$slug   license=CC0"
done
echo

# -----------------------------------------------------------------------------
# Poly Haven PBR ground textures (direct CDN — CC0)
# diff/nor_gl/rough/ao at 2K JPG; nor_gl = OpenGL convention (Godot 4 native).
# -----------------------------------------------------------------------------

PH_TEXTURES=(
    "aerial_grass_rock"
    "aerial_sand"
    "aerial_mud_1"
    "aerial_rocks_02"
    "aerial_asphalt_01"
)
PH_MAPS=("diff" "nor_gl" "rough" "ao")

for tex in "${PH_TEXTURES[@]}"; do
    tex_dir="$ART_DIR/polyhaven/$tex"
    mkdir -p "$tex_dir"
    all_present=true
    for map in "${PH_MAPS[@]}"; do
        [[ -f "$tex_dir/${tex}_${map}_2k.jpg" ]] || { all_present=false; break; }
    done
    if $all_present; then
        echo "[skip] polyhaven/$tex (all maps present)"
        continue
    fi
    for map in "${PH_MAPS[@]}"; do
        fname="${tex}_${map}_2k.jpg"
        target="$tex_dir/$fname"
        [[ -f "$target" ]] && continue
        url="https://dl.polyhaven.org/file/ph-assets/Textures/jpg/2k/${tex}/${fname}"
        echo "[fetch] polyhaven: $url"
        download_atomic "$url" "$target" "$PH_UA"
    done
    echo "[ok]    polyhaven/$tex   license=CC0   maps=${PH_MAPS[*]}"
done
echo

# -----------------------------------------------------------------------------
# Google Fonts — Orbitron (SIL OFL 1.1)
# Variable font (single .ttf that covers all weights).
# -----------------------------------------------------------------------------

FONTS_DIR="$ART_DIR/fonts"
mkdir -p "$FONTS_DIR"

ORBITRON_PATH="$FONTS_DIR/Orbitron-VariableFont_wght.ttf"
if [[ ! -f "$ORBITRON_PATH" ]]; then
    url="https://raw.githubusercontent.com/google/fonts/main/ofl/orbitron/Orbitron%5Bwght%5D.ttf"
    echo "[fetch] font: $url"
    download_atomic "$url" "$ORBITRON_PATH"
    echo "[ok]    fonts/Orbitron-VariableFont_wght.ttf   license=SIL OFL 1.1"
else
    echo "[skip] fonts/Orbitron-VariableFont_wght.ttf"
fi
echo

# -----------------------------------------------------------------------------
# Manifest
# -----------------------------------------------------------------------------

echo "== Manifest =="
find "$ART_DIR" -mindepth 1 -maxdepth 3 -type d 2>/dev/null | sort
echo
echo "Total downloaded size:"
du -sh "$ART_DIR/kenney" "$ART_DIR/polyhaven" "$ART_DIR/fonts" 2>/dev/null

cat <<'EOF'

== Manual downloads (no stable direct URL — visit the page and click Download) ==
- Quaternius — Ultimate Animated Tanks / Cars / Buildings / Modular Men packs
                                           https://quaternius.com/   (browse, click Download)
- AmbientCG — gravel/dirt/sand/decals      https://ambientcg.com/list?type=Material&category=Ground
- Poly Haven HDRIs (per biome)             https://polyhaven.com/hdris
- Mixamo character animations              https://www.mixamo.com/   (free Adobe sign-in)
- Freesound CC0/CC-BY SFX                  https://freesound.org/   (filter Free Cultural Works)

After downloading, extract into ProjectConquer/art/<vendor>/<pack-name>/
and add entries to ProjectConquer/ATTRIBUTIONS.md.
EOF