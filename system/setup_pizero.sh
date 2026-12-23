#!/bin/sh
# Set up a Raspberry Pi Zero 2 W so that every time it starts it:
#   - creates its own Wi-Fi network (hotspot)
#   - offers a network connection over the USB cable
#   - checks both settings, and restores them if somebody changed them
#
#   sudo sh setup_pizero.sh on [NAME] [PASSWORD]   turn everything on
#   sudo sh setup_pizero.sh default                 back to the default name and password, then restart
#   sudo sh setup_pizero.sh off                    undo, back to normal Wi-Fi
#   sudo sh setup_pizero.sh internet [WIFI]        join a normal Wi-Fi until the next start
#   sh setup_pizero.sh status                      show the state (no sudo needed)
#
# "boot" is run by the pizero-net service at every start; do not run it by hand.
# Uses rpi-usb-gadget and NetworkManager, both included in Raspberry Pi OS.

NAME_PREFIX=PiZeroNet          # the end of the Pi's MAC address is added, e.g. PiZeroNet-B352
DEFAULT_PASSWORD=controllab    # Wi-Fi requires 8 to 63 characters

HOTSPOT=PiZero-Hotspot
INTERNET=PiZero-Internet
HOTSPOT_IP=10.42.0.1
CHANNEL=6                      # many PCs and phones cannot see channels 12 and 13
USB_PROFILE='USB Gadget (shared)'
USB_IP=10.12.194.1
MODE_FILE=/etc/modules-load.d/usb-gadget.conf
CONFIG=/boot/firmware/config.txt
OVERLAY='dtoverlay=dwc2,dr_mode=peripheral'

INSTALLED=/usr/local/sbin/setup_pizero.sh
SERVICE=pizero-net.service
UNIT=/etc/systemd/system/$SERVICE
SAVED=/etc/pizero-net.conf               # line 1: Wi-Fi name or "auto", line 2: password
DHCP_FILE=/etc/NetworkManager/dnsmasq-shared.d/91-pizero.conf
REBOOT_FLAG=/var/lib/pizero-net-rebooted # stops repeated restarts

fail() {
    echo "ERROR: $*" >&2
    exit 1
}

wifi_mac() {
    cat /sys/class/ieee80211/phy0/macaddress /sys/class/net/wlan0/address 2>/dev/null | head -n 1
}

have_wifi() {
    [ -n "$(wifi_mac)" ]
}

# "auto" becomes a name that is different on every Pi. It is worked out at every
# start, so copies of one SD card also get different names.
set_name() {
    NAME=$NAME_SETTING
    [ "$NAME_SETTING" = auto ] || return 0
    have_wifi || return 1
    NAME=$NAME_PREFIX-$(wifi_mac | tr -d ':' | tail -c 5 | tr 'a-f' 'A-F')
}

usb_is_on() {
    [ -f "$MODE_FILE" ] && grep -qx "$OVERLAY" "$CONFIG"
}

# The Pi has no internet to share. Without this, a connected PC may send its
# internet traffic to the Pi and go offline.
dhcp_text() {
    echo '# Written by setup_pizero.sh: do not offer a gateway (3) or DNS server (6)'
    echo 'dhcp-option=3'
    echo 'dhcp-option=6'
}

dhcp_ok() {
    [ "$(cat "$DHCP_FILE" 2>/dev/null)" = "$(dhcp_text)" ]
}

save_dhcp() {
    mkdir -p "${DHCP_FILE%/*}" && dhcp_text > "$DHCP_FILE"
}

usb_profile_ok() {
    [ "$(nmcli -g connection.autoconnect,ipv4.method con show id "$USB_PROFILE" 2>/dev/null)" = "$(printf 'yes\nshared')" ]
}

hotspot_exists() {
    nmcli -g connection.id con show id "$HOTSPOT" >/dev/null 2>&1
}

hotspot_active() {
    nmcli -t -f NAME,STATE con show --active | grep -qx "$HOTSPOT:activated"
}

hotspot_matches() {
    current=$(nmcli -s -e no -g 802-11-wireless.ssid,802-11-wireless-security.psk,connection.autoconnect,connection.autoconnect-priority,802-11-wireless.mode,802-11-wireless.channel,ipv4.method,ipv4.addresses \
        con show id "$HOTSPOT" 2>/dev/null)
    [ "$current" = "$(printf '%s\n%s\nyes\n100\nap\n%s\nshared\n%s/24' "$NAME" "$PASSWORD" "$CHANNEL" "$HOTSPOT_IP")" ]
}

# Saves the hotspot without starting it, so the current connection stays up.
# The high priority makes it win over saved Wi-Fi networks at every start.
save_hotspot() {
    if ! hotspot_exists; then
        nmcli con add type wifi ifname wlan0 con-name "$HOTSPOT" ssid "$NAME" \
            connection.autoconnect no >/dev/null || return 1
    fi
    nmcli con modify id "$HOTSPOT" \
        connection.autoconnect yes \
        connection.autoconnect-priority 100 \
        connection.interface-name wlan0 \
        802-11-wireless.ssid "$NAME" \
        802-11-wireless.mode ap \
        802-11-wireless.band bg \
        802-11-wireless.channel "$CHANNEL" \
        wifi-sec.key-mgmt wpa-psk \
        wifi-sec.proto rsn \
        wifi-sec.pairwise ccmp \
        wifi-sec.group ccmp \
        wifi-sec.pmf disable \
        wifi-sec.psk "$PASSWORD" \
        ipv4.method shared \
        ipv4.addresses "$HOTSPOT_IP/24" \
        ipv6.method disabled
}

read_saved() {
    NAME_SETTING= PASSWORD=
    [ -r "$SAVED" ] || return 1
    { IFS= read -r NAME_SETTING; IFS= read -r PASSWORD; } < "$SAVED"
    [ -n "$NAME_SETTING" ] && [ "${#PASSWORD}" -ge 8 ]
}

boot_check_installed() {
    cmp -s "$0" "$INSTALLED" &&
        [ "$(cat "$SAVED" 2>/dev/null)" = "$(printf '%s\n%s' "$NAME_SETTING" "$PASSWORD")" ] &&
        systemctl --quiet is-enabled "$SERVICE" 2>/dev/null
}

install_boot_check() {
    if ! cmp -s "$0" "$INSTALLED"; then
        cp "$0" "$INSTALLED" && chmod 755 "$INSTALLED" || return 1
    fi
    (umask 077; printf '%s\n%s\n' "$NAME_SETTING" "$PASSWORD" > "$SAVED") || return 1
    chmod 600 "$SAVED"
    cat > "$UNIT" <<EOF || return 1
[Unit]
Description=Restore the Pi Zero hotspot and USB network at every start
After=NetworkManager.service rpi-usb-gadget-ics.service
Wants=NetworkManager.service

[Service]
Type=oneshot
ExecStart=/bin/sh $INSTALLED boot
TimeoutStartSec=180

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload && systemctl enable "$SERVICE"
}

remove_boot_check() {
    [ ! -f "$UNIT" ] || systemctl disable "$SERVICE"
    rm -f "$UNIT" "$SAVED" "$REBOOT_FLAG" "$INSTALLED"
    systemctl daemon-reload
}

# Wait up to $1 seconds until the rest of the command line succeeds.
wait_for() {
    left=$1
    shift
    until "$@"; do
        left=$((left - 1))
        [ "$left" -gt 0 ] || return 1
        sleep 1
    done
}

nm_running() {
    [ "$(nmcli -t -f RUNNING general 2>/dev/null)" = running ]
}

boot_check() {
    read_saved || fail "$SAVED is missing or damaged. Run: sudo sh setup_pizero.sh on"
    wait_for 30 nm_running || fail "NetworkManager is not running"
    wait_for 30 have_wifi; set_name || fail "no Wi-Fi hardware found"
    result=0

    if ! dhcp_ok; then
        echo "Address settings: were changed, restoring them"
        save_dhcp && dhcp_ok || { echo "Address settings: could not restore them"; result=1; }
        nmcli -w 20 con up id "$USB_PROFILE" >/dev/null 2>&1
        restart_hotspot=yes
    fi

    # USB settings. Changes to the boot files only take effect after a restart.
    if ! usb_is_on; then
        echo "USB: settings were changed, restoring them"
        rpi-usb-gadget on
        if ! usb_is_on; then
            echo "USB: could not restore the settings"
            result=1
        elif [ -f "$REBOOT_FLAG" ]; then
            echo "USB: restored again right after a restart, so not restarting a second time"
            result=1
        else
            need_reboot=yes
        fi
    else
        rm -f "$REBOOT_FLAG"
        if ! usb_profile_ok; then
            echo "USB: network profile was changed, restoring it"
            rpi-usb-gadget on >/dev/null
            usb_profile_ok || { echo "USB: could not restore the profile"; result=1; }
        fi
        ! usb_profile_ok || echo "USB: OK"
    fi

    # Hotspot settings
    if ! hotspot_matches; then
        echo "Hotspot: settings were changed, restoring them"
        save_hotspot && hotspot_matches || { echo "Hotspot: could not restore the settings"; result=1; }
        restart_hotspot=yes
    fi

    if [ "$need_reboot" = yes ]; then
        echo "Restarting once so the USB settings take effect"
        : > "$REBOOT_FLAG"
        sync
        reboot
        exit 0
    fi

    # Hotspot running? NetworkManager normally starts it by itself.
    nmcli radio wifi on
    if [ "$restart_hotspot" = yes ] || ! wait_for 20 hotspot_active; then
        echo "Hotspot: starting it"
        for try in 1 2 3; do
            nmcli -w 20 con up id "$HOTSPOT" && break
            sleep 3
        done
    fi
    if hotspot_active; then
        echo "Hotspot: OK, name $NAME"
    else
        echo "Hotspot: could not be started; a saved Wi-Fi network may be used instead"
        result=1
    fi
    sync
    return "$result"
}

wifi_visible() {
    nmcli device wifi rescan ifname wlan0 2>/dev/null
    sleep 3
    nmcli -t -e no -f SSID device wifi list ifname wlan0 --rescan no | grep -Fxq -- "$1"
}

# Lists networks as SIGNAL:SECURITY:NAME, strongest first. Leaves out this Pi's own hotspot,
# hidden networks and networks that also need a username (802.1X, such as eduroam).
list_networks() {
    OWN=$(nmcli -e no -g 802-11-wireless.ssid con show id "$HOTSPOT" 2>/dev/null)
    nmcli_list=$(nmcli -t -e no -f SIGNAL,SECURITY,SSID device wifi list ifname wlan0 --rescan no)
    printf '%s\n' "$nmcli_list" | OWN=$OWN awk '{
        signal = $0; sub(/:.*/, "", signal); rest = substr($0, length(signal) + 2)
        security = rest; sub(/:.*/, "", security); name = substr(rest, length(security) + 2)
        if (name == "" || name == ENVIRON["OWN"] || security ~ /802\.1X/ || seen[name]++) next
        print signal ":" security ":" name
    }' | head -n 20
}

# The Pi cannot search for networks while its hotspot is on.
search_networks() {
    echo "Searching for Wi-Fi networks. The hotspot is off meanwhile..."
    nmcli con down id "$HOTSPOT" >/dev/null 2>&1
    sleep 2
    nmcli device wifi rescan ifname wlan0 2>/dev/null
    sleep 5
}

# Is somebody logged in to the Pi over the hotspot? Searching would disconnect them.
hotspot_in_use() {
    [ -n "$(ss -Htn state established "src $HOTSPOT_IP and sport = :22")" ]
}

# Lets the user pick a network from a list. Sets CHOSEN and CHOSEN_SECURITY.
choose_network() {
    if ! hotspot_in_use; then
        search_networks
    fi
    while :; do
        networks=$(list_networks)
        echo
        if [ -n "$networks" ]; then
            printf '%s\n' "$networks" | awk '{
                signal = $0; sub(/:.*/, "", signal); rest = substr($0, length(signal) + 2)
                security = rest; sub(/:.*/, "", security)
                printf "  %2d  %3d%%  %s%s\n", NR, signal, substr(rest, length(security) + 2),
                    security ~ /WPA|WEP/ ? "" : "  (no password)"
            }'
        else
            echo "  No Wi-Fi networks found yet."
        fi
        echo
        echo "Type the number of your network, r to search again, or q to quit."
        if hotspot_in_use; then
            echo "You are connected over the hotspot, so searching disconnects you. Connect over USB,"
            echo "or type r, join the hotspot again after a minute and repeat the command."
        fi
        printf 'Choice: '
        IFS= read -r choice || choice=q
        case "$choice" in
            q|Q) return 1 ;;
            r|R) search_networks ;;
            ''|*[!0-9]*) echo "Please type a number from the list." ;;
            *)
                line=$(printf '%s\n' "$networks" | awk -v n="$choice" 'NR == n + 0')
                if [ -n "$line" ]; then
                    rest=${line#*:}
                    CHOSEN_SECURITY=${rest%%:*}
                    CHOSEN=${rest#*:}
                    return 0
                fi
                echo "Please type a number from the list."
                ;;
        esac
    done
}

# Connects to Wi-Fi $1 with password $2 (empty: open network) and security $3.
# The settings are written out in full: "nmcli device wifi connect" sometimes fails
# with "key-mgmt: property is missing".
connect_wifi() {
    nmcli con delete id "$INTERNET" >/dev/null 2>&1
    set -- "$1" "$2" "$3" type wifi ifname wlan0 con-name "$INTERNET" ssid "$1" \
        connection.autoconnect-priority 0
    if [ -n "$2" ]; then
        key=wpa-psk
        case "$3" in *WPA2*|*WPA1*) ;; *WPA3*) key=sae ;; esac
        set -- "$@" wifi-sec.key-mgmt "$key" wifi-sec.psk "$2"
    fi
    shift 3
    nmcli con add "$@" >/dev/null && nmcli -w 45 con up id "$INTERNET" >/dev/null && return 0
    nmcli con delete id "$INTERNET" >/dev/null 2>&1
    return 1
}

# Joins a normal Wi-Fi network until the next start. The password is asked before the
# hotspot stops, so this also works when you are connected over the hotspot.
join_internet() {
    wifi_password=
    if [ "$2" != open ]; then
        printf 'Password for "%s" (nothing shows while you type): ' "$1"
        stty -echo 2>/dev/null
        IFS= read -r wifi_password
        stty echo 2>/dev/null
        echo
    fi
    echo "Turning the hotspot off and joining $1. The USB connection stays up."
    nmcli con down id "$HOTSPOT" >/dev/null 2>&1
    if ! wait_for 6 wifi_visible "$1"; then
        echo "ERROR: the Wi-Fi network $1 was not found"
    elif connect_wifi "$1" "$wifi_password" "$2"; then
        if wait_for 10 timeout 5 curl -sI -o /dev/null https://github.com; then
            echo "Internet: OK. The hotspot comes back at the next start."
            echo "The Pi's address on $1: $(nmcli -g IP4.ADDRESS device show wlan0 | cut -d/ -f1 | head -n 1)"
            return 0
        fi
        echo "ERROR: joined $1, but the internet does not answer"
    else
        echo "ERROR: could not join $1. Check the password."
    fi
    echo "Turning the hotspot on again."
    nmcli -w 20 con up id "$HOTSPOT" >/dev/null 2>&1
    return 1
}

show_status() {
    if hotspot_exists; then
        name=$(nmcli -e no -g 802-11-wireless.ssid con show id "$HOTSPOT")
        if hotspot_active; then
            echo "Hotspot:     ON, name $name, address $HOTSPOT_IP"
        else
            echo "Hotspot:     set up (name $name) but not running now"
        fi
    else
        echo "Hotspot:     OFF"
    fi

    if usb_is_on; then echo "USB:         ON, address $USB_IP"; else echo "USB:         OFF"; fi

    case "$(cat /sys/class/udc/*/state 2>/dev/null)" in
        configured) echo "USB cable:   connected to a computer" ;;
        *)          echo "USB cable:   no computer detected" ;;
    esac

    if systemctl --quiet is-enabled "$SERVICE" 2>/dev/null; then
        echo "Start check: ON, last result: $(systemctl show -P Result "$SERVICE")"
    else
        echo "Start check: OFF"
    fi
}

check_can_change() {
    [ "$(id -u)" -eq 0 ] || fail "run this with sudo: sudo sh $0 $1"
    grep -q 'Raspberry Pi Zero 2 W' /proc/device-tree/model 2>/dev/null ||
        fail "this script is only for the Raspberry Pi Zero 2 W"
    command -v nmcli >/dev/null || fail "NetworkManager (nmcli) is not installed"
    command -v rpi-usb-gadget >/dev/null ||
        fail "rpi-usb-gadget is not installed. Use a current Raspberry Pi OS image, or connect the Pi to the internet and run: sudo apt update && sudo apt install rpi-usb-gadget"
    # Keep going if the SSH connection drops while networks are changing.
    trap '' HUP PIPE
}

case "$1" in
    on|default)
        NAME_SETTING=${2:-auto}
        PASSWORD=${3:-$DEFAULT_PASSWORD}
        set_name || fail "no Wi-Fi hardware found"
        [ "${#NAME}" -le 32 ] || fail "the Wi-Fi name can have at most 32 characters"
        [ "${#PASSWORD}" -ge 8 ] && [ "${#PASSWORD}" -le 63 ] ||
            fail "the Wi-Fi password must have 8 to 63 characters"
        check_can_change "$1"

        changed=no
        [ "$1" != default ] || changed=yes     # always restart, which also ends a joined Wi-Fi
        if ! hotspot_matches; then
            save_hotspot && hotspot_matches || fail "the hotspot could not be saved"
            changed=yes
        fi
        if ! dhcp_ok; then
            save_dhcp && dhcp_ok || fail "the address settings could not be saved"
            changed=yes
        fi
        usb_was_on=yes
        if ! usb_is_on; then
            usb_was_on=no
            changed=yes
            rpi-usb-gadget on || fail "rpi-usb-gadget failed"
            usb_is_on || fail "the USB setting was not saved"
        fi
        if ! boot_check_installed; then
            install_boot_check && boot_check_installed || fail "the start check could not be installed"
            changed=yes
        fi

        if [ "$changed" = no ]; then
            echo "Already set up. Nothing was changed."
            show_status
            exit 0
        fi

        echo
        echo "Done. After the next start:"
        echo "  Wi-Fi name:      $NAME"
        echo "  Wi-Fi password:  $PASSWORD"
        echo "  Over Wi-Fi:      ssh ${SUDO_USER:-pi}@$HOTSPOT_IP"
        echo "  Over USB:        ssh ${SUDO_USER:-pi}@$USB_IP"
        # "default" also forgets the network and password that "internet" saved
        [ "$1" != default ] || nmcli con delete id "$INTERNET" >/dev/null 2>&1
        sync
        if [ "$usb_was_on" = yes ]; then
            echo "Restarting now. Your SSH connection will close."
            reboot
        else
            echo "Shutting down now. When the green LED stays off, unplug the Pi, then"
            echo "connect a USB data cable from the PC to the Pi port marked USB."
            poweroff
        fi
        ;;
    off)
        check_can_change off
        if ! hotspot_exists && ! [ -f "$MODE_FILE" ] && ! grep -qx "$OVERLAY" "$CONFIG" && ! [ -f "$UNIT" ]; then
            echo "Already off. Nothing was changed."
            exit 0
        fi
        echo "Turning the hotspot and USB network off. Your SSH connection may close."
        echo "The Pi then shuts down. When the green LED stays off, unplug it and plug it in again."
        remove_boot_check
        rm -f "$DHCP_FILE"
        rpi-usb-gadget off || fail "rpi-usb-gadget failed"
        if [ -f "$MODE_FILE" ] || grep -qx "$OVERLAY" "$CONFIG"; then
            fail "the USB setting was not removed"
        fi
        if hotspot_exists; then
            nmcli con delete id "$HOTSPOT" >/dev/null || fail "the hotspot could not be removed"
        fi
        sync
        poweroff
        ;;
    internet)
        check_can_change internet
        if [ -n "$2" ]; then
            join_internet "$2"
        elif choose_network; then
            case "$CHOSEN_SECURITY" in
                *WPA*|*WEP*) join_internet "$CHOSEN" "$CHOSEN_SECURITY" ;;
                *) join_internet "$CHOSEN" open ;;
            esac
        else
            echo "Nothing was joined."
            hotspot_active || nmcli -w 20 con up id "$HOTSPOT" >/dev/null 2>&1
        fi
        ;;
    boot)
        check_can_change boot
        boot_check
        ;;
    status)
        show_status
        ;;
    *)
        echo "Usage: sudo sh $0 on [NAME] [PASSWORD] | sudo sh $0 default | sudo sh $0 off | sudo sh $0 internet [WIFI] | sh $0 status"
        exit 1
        ;;
esac
