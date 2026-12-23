#!/bin/bash
# =====================================================================
#  pizeroRestore - set up or reset the Pi Zero workspace
#  Source: https://github.com/TALs-Education/WS_PiZero
#
#  Run on the Raspberry Pi as your normal user (not with sudo):
#     pizeroRestore               (command installed by this script)
#  The first time (needs internet):
#     bash <(curl -fsSL https://raw.githubusercontent.com/TALs-Education/WS_PiZero/main/restore.sh)
#
#  RESETS ~/WS_PiZero TO DEFAULT: your own files there are removed after a
#  copy is saved in ~/WS_PiZero_backups (the newest 3 are kept), and the PiZero virtual environment
#  is rebuilt. You must confirm by typing RESTORE.
#  Also sets the hotspot and USB network to default and then restarts the Pi
#  (on a new Pi it shuts down instead, so you can connect the USB cable).
#
#  Without internet it uses the copy of the repository already on the Pi.
#
#  Options:
#     -y, --yes         skip the confirmation (for scripted use)
#     --update          pizeroUpdate: get the newest version from GitHub, keep your files
#     --keep-network    leave the hotspot and USB settings alone, no restart
# =====================================================================
set -euo pipefail

REPO_URL="${PIZERO_REPO:-https://github.com/TALs-Education/WS_PiZero.git}"   # PIZERO_REPO: test override (path/bundle)
BRANCH=main
SRC="$HOME/.pizero_restore/WS_PiZero"     # local copy of the repository
WS="$HOME/WS_PiZero"                      # the workspace students use
VENV="$WS/PiZero"                         # virtual environment (also sees system packages)
OLD="$SRC.old"                            # previous version, only during an update
BACKUPS="$HOME/WS_PiZero_backups"
KEEP_BACKUPS=3
NET_INSTALLED=/usr/local/sbin/setup_pizero.sh

# System packages: Python modules used by the examples, then network tools.
# Keep this list short: the Pi Zero 2 W has only 512 MB of memory.
APT_PKGS="git python3-venv python3-pip python3-picamera2 python3-opencv python3-numpy \
python3-flask python3-gpiozero python3-serial \
tcpdump nmap iperf3"

# The whole script is one function, so bash reads all of it before the
# repository update below can replace this file.
main() {
    local yes=0 network=1 mode=restore a
    for a in "$@"; do
        case "$a" in
            -y|--yes) yes=1 ;;
            --keep-network) network=0 ;;
            --update) mode=update ;;
            --finish-update) mode=finish_update ;;     # used by --update
            *) echo "Usage: pizeroRestore [-y] [--keep-network], or pizeroUpdate"; exit 1 ;;
        esac
    done
    [ "$(id -u)" -ne 0 ] || { echo "Run this without sudo."; exit 1; }
    if [ $mode != restore ]; then
        $mode
        return
    fi

    if [ -d "$WS" ]; then
        echo "This resets $WS to default:"
        echo "  - your own files there are REMOVED (a copy is saved in $BACKUPS,"
        echo "    which keeps the newest $KEEP_BACKUPS copies)"
        echo "  - default files you changed are overwritten"
        echo "  - the PiZero virtual environment is rebuilt"
        [ $network -eq 0 ] || echo "  - the hotspot and USB network are set to default, and the Pi restarts"
        if [ $yes -eq 0 ]; then
            [ -t 0 ] || { echo "No terminal to confirm on. Use -y to skip the question."; exit 1; }
            read -r -p "Type RESTORE (capitals) to continue: " a
            [ "$a" = RESTORE ] || { echo "Stopped. Nothing was changed."; exit 1; }
        fi
    fi

    # Ask for the password now, so the rest can run unattended.
    [ $network -eq 0 ] || sudo -v || exit 1

    step "1/6 System packages"
    install_packages

    step "2/6 Repository"
    get_repository

    step "3/6 Workspace"
    reset_workspace

    step "4/6 Virtual environment"
    rm -rf "$VENV"
    make_environment
    install_commands

    step "5/6 Check"
    check_modules

    step "6/6 Hotspot and USB network"
    if [ $network -eq 0 ]; then
        echo "  not changed (--keep-network)"
        echo
        echo "Done. Open a new terminal to use the PiZero environment and the pizero commands."
        return
    fi
    sudo sh "$SRC/system/setup_pizero.sh" default
}

# pizeroUpdate: get the newest version from GitHub and keep the student's files.
update() {
    step "1/3 Internet and newest version"
    local newest
    if ! newest=$(GIT_TERMINAL_PROMPT=0 timeout 30 git ls-remote --exit-code "$REPO_URL" "refs/heads/$BRANCH" 2>/dev/null); then
        echo "  GitHub cannot be reached. Nothing was changed."
        echo "  Connect to the Pi over USB, run pizeroConnect to join a Wi-Fi network with"
        echo "  internet, and then run pizeroUpdate again."
        exit 1
    fi
    if [ "${newest%%[[:space:]]*}" = "$(git -C "$SRC" rev-parse HEAD 2>/dev/null)" ]; then
        echo "  this Pi already has the newest version"
    fi
    # The previous version shows which files the student changed.
    rm -rf "$OLD"
    [ ! -d "$SRC" ] || cp -r "$SRC" "$OLD"
    get_repository
    # Continue with the new version of this script, which may do more than this one.
    exec bash "$SRC/restore.sh" --finish-update
}

finish_update() {
    step "2/3 Packages and environment"
    install_packages
    "$VENV/bin/python" -c "" 2>/dev/null || rm -rf "$VENV"
    make_environment
    install_commands
    check_modules

    step "3/3 Workspace"
    update_workspace
    rm -rf "$OLD"
    echo
    echo "Done. Open a new terminal to use new commands."
}

# Updates the default files. A default file that the student changed is kept under a new name.
update_workspace() {
    local file new cur old mine changes=0
    mkdir -p "$WS/Student" "$WS/Captures"
    while IFS= read -r file; do
        new="$SRC/WS_PiZero/$file" cur="$WS/$file" old="$OLD/WS_PiZero/$file"
        if [ -e "$cur" ]; then
            cmp -s "$new" "$cur" && continue        # already the newest
            cmp -s "$new" "$old" && continue        # only the student changed it
            if ! cmp -s "$cur" "$old"; then         # both changed it
                mine="${cur%.*}_mine_$(date +%Y%m%d_%H%M%S).${cur##*.}"
                mv "$cur" "$mine"
                echo "  your version was kept as $mine"
            fi
        fi
        mkdir -p "$(dirname "$cur")"
        cp "$new" "$cur"
        echo "  updated $file"
        changes=1
    done < <(cd "$SRC/WS_PiZero" && find . -type f -printf '%P\n' | sort)
    # Remove default files that no longer exist, unless the student changed them.
    if [ -d "$OLD/WS_PiZero" ]; then
        while IFS= read -r file; do
            if [ ! -e "$SRC/WS_PiZero/$file" ] && cmp -s "$OLD/WS_PiZero/$file" "$WS/$file"; then
                rm -f "$WS/$file"
                echo "  removed $file"
                changes=1
            fi
        done < <(cd "$OLD/WS_PiZero" && find . -type f -printf '%P\n' | sort)
    fi
    [ $changes -eq 1 ] || echo "  no example files to update"
}

make_environment() {
    if [ ! -d "$VENV" ]; then
        python3 -m venv --system-site-packages "$VENV"
        echo "  created $VENV"
    fi
    if grep -qE '^[^#[:space:]]' "$SRC/python_env/requirements.txt"; then
        # Never let pip replace the system numpy: OpenCV and picamera2 are built against it.
        local pin="$VENV/constraints.txt"
        python3 -c 'import numpy; print("numpy==" + numpy.__version__)' > "$pin"
        "$VENV/bin/python" -m pip install --retries 5 --timeout 60 -r "$SRC/python_env/requirements.txt" -c "$pin" ||
            { echo "ERROR: extra Python packages could not be installed. Check the internet connection and run pizeroRestore again."; exit 1; }
    fi
}

check_modules() {
    local m missing=0
    for m in numpy cv2 picamera2 flask gpiozero serial; do
        if "$VENV/bin/python" -c "import $m" >/dev/null 2>&1; then
            printf '  %-11s OK\n' "$m"
        else
            printf '  %-11s MISSING\n' "$m"
            missing=1
        fi
    done
    [ $missing -eq 0 ] || { echo "Finished, but some modules are missing (see above)."; exit 2; }
}

step() { echo; echo "==== $*"; }

install_packages() {
    local p missing=""
    for p in $APT_PKGS; do
        dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed" || missing="$missing $p"
    done
    if [ -z "$missing" ]; then
        echo "  all installed"
        return
    fi
    echo "  installing:$missing"
    sudo apt-get -o Acquire::Retries=5 -o DPkg::Lock::Timeout=300 update &&
        sudo DEBIAN_FRONTEND=noninteractive apt-get -y --no-install-recommends -o Acquire::Retries=5 -o DPkg::Lock::Timeout=300 install $missing ||
        { echo "ERROR: could not install system packages. This step needs internet. The workspace was not changed."; exit 1; }
}

get_repository() {
    local new="$SRC.new" error
    rm -rf "$new"
    mkdir -p "$(dirname "$SRC")"
    if error=$(GIT_TERMINAL_PROMPT=0 timeout 120 git clone --quiet --depth 1 -b "$BRANCH" "$REPO_URL" "$new" 2>&1); then
        rm -rf "$SRC"
        mv "$new" "$SRC"
        echo "  downloaded the latest version"
    elif [ -d "$SRC/.git" ]; then
        rm -rf "$new"
        git -C "$SRC" reset --quiet --hard
        echo "  GitHub cannot be reached, so the copy already on this Pi is used. This is OK."
    else
        echo "$error"
        echo "ERROR: could not download $REPO_URL. The first setup needs internet. The workspace was not changed."
        exit 1
    fi
    git -C "$SRC" log -1 --format='  version: %h  %cd  %s' --date=short
}

# Keeps the new backup $1 and the newest others. The date is in the file name.
remove_old_backups() {
    local old
    find "$BACKUPS" -maxdepth 1 -type f -name 'WS_PiZero_????????_??????.tgz' ! -path "$1" | sort -r |
        tail -n +"$KEEP_BACKUPS" | while IFS= read -r old; do
            rm -f -- "$old"
            echo "  removed an old copy: $old"
        done
}

reset_workspace() {
    if [ -d "$WS" ]; then
        mkdir -p "$BACKUPS"
        local archive
        archive="$BACKUPS/WS_PiZero_$(date +%Y%m%d_%H%M%S).tgz"
        tar czf "$archive" -C "$HOME" --exclude=WS_PiZero/PiZero WS_PiZero
        echo "  saved a copy: $archive"
        remove_old_backups "$archive"
        find "$WS" -mindepth 1 -maxdepth 1 ! -name PiZero -exec rm -rf {} +
    fi
    mkdir -p "$WS"
    cp -r "$SRC/WS_PiZero/." "$WS/"
    mkdir -p "$WS/Student" "$WS/Captures"
    echo "  $WS is set to default"
}

# Replaces the WS_PiZero block in file $1 with file $2 and leaves the rest of $1 alone.
set_block() {
    touch "$1"
    sed -i '/^# >>> WS_PiZero >>>/,/^# <<< WS_PiZero <<</d' "$1"
    cat "$2" >> "$1"
}

# ~/.bashrc starts the virtual environment; ~/.bash_aliases holds the commands.
install_commands() {
    set_block "$HOME/.bashrc" "$SRC/system/bashrc_pizero"
    set_block "$HOME/.bash_aliases" "$SRC/system/bash_aliases"
    # Keep the check that runs at every start up to date, if it is installed.
    if [ -f "$NET_INSTALLED" ] && ! cmp -s "$SRC/system/setup_pizero.sh" "$NET_INSTALLED"; then
        sudo install -m 755 "$SRC/system/setup_pizero.sh" "$NET_INSTALLED"
        echo "  updated the start check"
    fi
}

main "$@"; exit
