#!/usr/bin/env bash
#
# Caelestia notification button
#
# Adds a bell to the status icons in the Caelestia bar (next to speaker,
# network and Bluetooth):
#   - left click:  toggle the notification panel (the sidebar)
#   - right click: toggle Do Not Disturb
#   - the bell turns into a slashed bell while Do Not Disturb is on
#   - a small dot appears while anything is waiting in the notification panel
#
# Needs Caelestia shell 2.7 or newer (it uses PersistentState.doNotDisturb).
# Never needs sudo. Safe to run more than once; running it again upgrades an
# older version of the button.
#
# Usage:
#   ./install.sh                install or upgrade
#   ./install.sh --uninstall    remove it again
#   ./install.sh --no-config    install the code but leave shell.json alone
#
# CAELESTIA_STOCK_DIR=/path/to/caelestia  overrides where the stock shell is found.

set -euo pipefail

REL="modules/bar/components/StatusIcons.qml"
MARK='roleValue: "notifications"'
BAK=".bak-notifbutton"

CFG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
QS_DIR="$CFG_HOME/quickshell/caelestia"
CAE_CFG="$CFG_HOME/caelestia"
OVERLAY="$CAE_CFG/shell-overlay"

ACTION=install
DO_CONFIG=1
for arg in "$@"; do
    case "$arg" in
        --uninstall) ACTION=uninstall ;;
        --no-config) DO_CONFIG=0 ;;
        -h|--help) sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unknown option: $arg (try --help)" >&2; exit 2 ;;
    esac
done

info() { printf '  %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[[ $EUID -ne 0 ]] || die "Do not run this as root or with sudo. It only touches files in your home folder."
for tool in python3 patch diff cmp; do
    command -v "$tool" >/dev/null 2>&1 || die "'$tool' is required but was not found."
done

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# ---------------------------------------------------------------- python helpers

cat > "$TMP/edit.py" <<'PY'
import re, sys, textwrap

mode, src, dst = sys.argv[1], sys.argv[2], sys.argv[3]
text = open(src).read()

# Earlier releases of the button, kept so an upgrade can replace them cleanly.
BLOCK_V1 = """DelegateChoice {
    roleValue: "notifications"
    delegate: EntryWrapper {
        margin: Tokens.spacing.extraSmall / 2

        MaterialIcon {
            animate: true
            text: PersistentState.doNotDisturb ? "notifications_off" : "notifications"
            color: root.colour
            fontStyle: Tokens.font.icon.medium
            fill: 1

            MouseArea {
                anchors.fill: parent
                anchors.margins: -4
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: event => {
                    if (event.button === Qt.RightButton)
                        PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
                    else
                        Quickshell.execDetached(["qs", "-c", "caelestia", "ipc", "call", "drawers", "toggle", "sidebar"]);
                }
            }
        }
    }
}
"""

# Current release: adds the dot for waiting notifications.
BLOCK = """DelegateChoice {
    roleValue: "notifications"
    delegate: EntryWrapper {
        margin: Tokens.spacing.extraSmall / 2

        MaterialIcon {
            animate: true
            text: PersistentState.doNotDisturb ? "notifications_off" : "notifications"
            color: root.colour
            fontStyle: Tokens.font.icon.medium
            fill: 1

            // Dot while anything is waiting in the notification panel.
            Rectangle {
                visible: Notifs.list.length > 0
                anchors.top: parent.top
                anchors.right: parent.right
                width: 8
                height: 8
                radius: 4
                color: Colours.palette.primary
                border.width: 1
                border.color: Colours.tPalette.surfaceContainer
            }

            MouseArea {
                anchors.fill: parent
                anchors.margins: -4
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: event => {
                    if (event.button === Qt.RightButton)
                        PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
                    else
                        Quickshell.execDetached(["qs", "-c", "caelestia", "ipc", "call", "drawers", "toggle", "sidebar"]);
                }
            }
        }
    }
}
"""
OLD_BLOCKS = [BLOCK_V1]

existing = re.search(r'^([ \t]*)DelegateChoice \{\n[ \t]*roleValue: "notifications"\n', text, re.M)

def drop_known(text, indent):
    for blk in [BLOCK] + OLD_BLOCKS:
        exp = textwrap.indent(blk, indent)
        if exp in text:
            return text.replace(exp, "", 1)
    return None

if mode == "add":
    if existing:
        indent = existing.group(1)
        if textwrap.indent(BLOCK, indent) in text:
            sys.exit(3)  # already installed and up to date
        stripped = drop_known(text, indent)
        if stripped is None:
            sys.exit("the notification entry in this file has been edited by hand, so I will not replace it automatically")
        text = stripped  # older release removed; the current one is inserted below
    pat = re.compile(r'^([ \t]*)DelegateChoice \{\n[ \t]*roleValue: "battery"\n.*?^\1\}\n', re.M | re.S)
    found = list(pat.finditer(text))
    if len(found) != 1:
        sys.exit("could not find the battery entry in StatusIcons.qml exactly once "
                 "(this file looks different from the stock one)")
    m = found[0]
    text = text[:m.end()] + textwrap.indent(BLOCK, m.group(1)) + text[m.end():]
    if "import Caelestia.State" not in text:
        text, n = re.subn(r'^import Caelestia\.Config\n', lambda mm: mm.group(0) + "import Caelestia.State\n",
                          text, count=1, flags=re.M)
        if n != 1:
            sys.exit("could not find 'import Caelestia.Config' in StatusIcons.qml")
    open(dst, "w").write(text)
elif mode == "remove":
    if not existing:
        sys.exit(3)  # nothing to remove
    stripped = drop_known(text, existing.group(1))
    if stripped is None:
        sys.exit("the notification entry in this file has been edited by hand, so I will not remove it automatically")
    open(dst, "w").write(stripped)
PY

cat > "$TMP/config.py" <<'PY'
import json, os, shutil, sys

action = sys.argv[1]
main_cfg = sys.argv[2]
paths = sys.argv[2:]
BAK = ".bak-notifbutton"
entry = {"id": "notifications", "enabled": True}

for p in paths:
    if not os.path.isfile(p):
        continue
    try:
        with open(p) as f:
            data = json.load(f)
    except Exception as e:
        print(f"  skipped {p}: not valid JSON ({e})")
        continue
    bar = data.get("bar") if isinstance(data, dict) else None
    icons = bar.get("statusIcons") if isinstance(bar, dict) else None
    if not isinstance(icons, list):
        if action == "add" and p == main_cfg:
            print(f"  NOTE: {p} has no bar.statusIcons list, so the shell is using its built-in defaults.")
            print("        To show the bell, add it to bar.statusIcons in that file. A custom list replaces the")
            print("        defaults, so include every icon you want to keep. The icon ids are:")
            print("        lockStatus, audio, microphone, kbLayout, network, bluetooth, battery, notifications")
            print('        and the new one is:  {"id": "notifications", "enabled": true}')
        continue
    has = any(isinstance(e, dict) and e.get("id") == "notifications" for e in icons)
    if action == "add" and has:
        print(f"  {p}: already has the notifications entry")
        continue
    if action == "remove" and not has:
        continue
    if not os.path.exists(p + BAK):
        shutil.copy2(p, p + BAK)
    if action == "add":
        icons.append(dict(entry))
        print(f"  {p}: added the notifications entry")
    else:
        bar["statusIcons"] = [e for e in icons if not (isinstance(e, dict) and e.get("id") == "notifications")]
        print(f"  {p}: removed the notifications entry")
    with open(p, "w") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
PY

# ---------------------------------------------------------------- locate things

find_stock() {
    if [[ -n "${CAELESTIA_STOCK_DIR:-}" ]]; then
        [[ -f "$CAELESTIA_STOCK_DIR/$REL" ]] && { echo "$CAELESTIA_STOCK_DIR"; return 0; }
        return 1
    fi
    local dirs d
    IFS=: read -ra dirs <<< "${XDG_CONFIG_DIRS:-/etc/xdg}:/etc/xdg:/usr/share"
    for d in "${dirs[@]}"; do
        if [[ -f "$d/quickshell/caelestia/$REL" ]]; then
            echo "$d/quickshell/caelestia"
            return 0
        fi
    done
    return 1
}

config_files() {
    echo "$CAE_CFG/shell.json"
    local f
    for f in "$CAE_CFG"/monitors/*/shell.json; do
        [[ -f "$f" ]] && echo "$f"
    done
    return 0
}

run_config() {  # add|remove
    [[ $DO_CONFIG -eq 1 ]] || { info "Skipping shell.json (--no-config)."; return 0; }
    local files=() f
    while IFS= read -r f; do files+=("$f"); done < <(config_files)
    python3 "$TMP/config.py" "$1" "${files[@]}"
}

if [[ -f "$OVERLAY/build.sh" ]]; then
    MODE=overlay
else
    MODE=copy
fi
PATCH_FILE="$OVERLAY/patches/$REL.patch"
TARGET="$QS_DIR/$REL"

echo "Caelestia notification button: $ACTION ($MODE mode)"

# ---------------------------------------------------------------- overlay mode

overlay_install() {
    local stock
    stock="$(find_stock)" || die "Could not find the stock Caelestia shell (looked in /etc/xdg and /usr/share). Set CAELESTIA_STOCK_DIR."
    grep -rq 'PersistentState.doNotDisturb' "$stock/services/" 2>/dev/null \
        || die "This Caelestia looks older than 2.7 (PersistentState.doNotDisturb not found). Update the shell first."

    if [[ -e "$OVERLAY/src/$REL" ]]; then
        die "The overlay already replaces $REL with its own copy ($OVERLAY/src/$REL). Merge by hand."
    fi
    if [[ -f "$PATCH_FILE" ]] && ! grep -q "$MARK" "$PATCH_FILE"; then
        die "The overlay already patches $REL for something else. An overlay can hold only one patch per file, so merge by hand."
    fi

    cp --no-preserve=mode "$stock/$REL" "$TMP/orig.qml"
    python3 "$TMP/edit.py" add "$TMP/orig.qml" "$TMP/new.qml" || die "Could not edit the stock file (see above)."
    diff -u --label "a/$REL" --label "b/$REL" "$TMP/orig.qml" "$TMP/new.qml" > "$TMP/change.patch" || true

    cp --no-preserve=mode "$stock/$REL" "$TMP/check.qml"
    patch --silent --no-backup-if-mismatch --fuzz=3 "$TMP/check.qml" "$TMP/change.patch" \
        && cmp -s "$TMP/check.qml" "$TMP/new.qml" \
        || die "The generated patch did not verify. Nothing was installed."

    if [[ -f "$PATCH_FILE" ]]; then
        if cmp -s "$PATCH_FILE" "$TMP/change.patch"; then
            info "Already installed and up to date in the overlay."
            return 0
        fi
        info "Updating the existing overlay patch."
    fi

    mkdir -p "$(dirname "$PATCH_FILE")"
    cp "$TMP/change.patch" "$PATCH_FILE"
    info "Wrote overlay patch: $PATCH_FILE"
    "$OVERLAY/build.sh" --force
}

overlay_uninstall() {
    if [[ -f "$PATCH_FILE" ]] && grep -q "$MARK" "$PATCH_FILE"; then
        rm -f "$PATCH_FILE"
        info "Removed overlay patch."
        "$OVERLAY/build.sh" --force
    else
        info "No notification-button patch found in the overlay."
    fi
}

# ---------------------------------------------------------------- copy mode

copy_checks() {
    [[ -d "$QS_DIR" ]] || die "No user copy of the shell at $QS_DIR.
  This installer edits a real copy of the shell in your config folder, so that package updates
  cannot silently undo it. Create one first with:
      cp -r /etc/xdg/quickshell/caelestia ~/.config/quickshell/
  (a copy does not receive shell updates by itself: re-copy and re-run this after updating),
  or set up a patch overlay instead."
    if [[ -L "$QS_DIR" || -L "$TARGET" ]]; then
        die "$QS_DIR contains symlinks to the system files, which cannot be edited in place.
  Use a patch overlay (put the patch under shell-overlay/patches), or replace the symlinks with a real copy."
    fi
    [[ -f "$TARGET" ]] || die "$TARGET not found: $QS_DIR does not look like a full copy of the shell."
}

copy_install() {
    copy_checks
    grep -rq 'PersistentState.doNotDisturb' "$QS_DIR/services/" 2>/dev/null \
        || die "This Caelestia looks older than 2.7 (PersistentState.doNotDisturb not found). Update the shell first."
    local rc=0
    python3 "$TMP/edit.py" add "$TARGET" "$TMP/new.qml" || rc=$?
    if [[ $rc -eq 3 ]]; then
        info "Already installed and up to date in $TARGET."
        return 0
    elif [[ $rc -ne 0 ]]; then
        die "Could not edit $TARGET (see above). It was not changed."
    fi
    [[ -e "$TARGET$BAK" ]] || cp -p "$TARGET" "$TARGET$BAK"
    cp "$TMP/new.qml" "$TARGET"
    info "Edited $TARGET (backup of the original: $TARGET$BAK)"
}

copy_uninstall() {
    copy_checks
    local rc=0
    python3 "$TMP/edit.py" remove "$TARGET" "$TMP/new.qml" || rc=$?
    if [[ $rc -eq 0 ]]; then
        cp "$TMP/new.qml" "$TARGET"
        info "Removed the notification entry from $TARGET"
    elif [[ $rc -eq 3 ]]; then
        info "Nothing to remove in $TARGET."
    else
        die "Could not remove it automatically. Your pre-install backup is $TARGET$BAK."
    fi
}

# ---------------------------------------------------------------- run

if [[ $ACTION == install ]]; then
    if [[ $MODE == overlay ]]; then overlay_install; else copy_install; fi
    run_config add
    echo
    echo "Done. Restart the shell to load it:   caelestia shell restart -d"
    echo "Left click the bell: notification panel. Right click: Do Not Disturb."
    echo "Per-monitor files that define their own bar.statusIcons list were updated too;"
    echo "monitors without one use the main list."
else
    if [[ $MODE == overlay ]]; then overlay_uninstall; else copy_uninstall; fi
    run_config remove
    echo
    echo "Removed. Restart the shell:   caelestia shell restart -d"
fi
