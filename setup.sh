#!/usr/bin/env bash
# =============================================================================
# labwc desktop installer for Fedora (minimal install)
#
#   - Installs all dependencies
#   - Writes configs for labwc, waybar, fuzzel, mako, kanshi, swaylock, foot, GTK
#   - Turkish keyboard, flat mouse acceleration, DP-1 @ 1920x1080 144Hz
#   - Enables services (NetworkManager, bluetooth, pipewire, ly)
#
# Usage (as a normal user, NOT root):
#     chmod +x labwc-setup.sh && ./labwc-setup.sh
#
# Optional: set coordinates for wlsunset (night light)
#     LAT=41.0 LON=29.0 ./labwc-setup.sh
#
# Existing config files are backed up as <file>.bak-<timestamp>.
# =============================================================================
set -euo pipefail

LAT="${LAT:-41.0}"
LON="${LON:-29.0}"
STAMP="$(date +%Y%m%d-%H%M%S)"
CONF="$HOME/.config"

c_blue=$'\e[1;34m'; c_red=$'\e[1;31m'; c_off=$'\e[0m'
log()  { printf '%s==>%s %s\n' "$c_blue" "$c_off" "$*"; }
die()  { printf '%serror:%s %s\n' "$c_red" "$c_off" "$*" >&2; exit 1; }

[[ $EUID -ne 0 ]] || die "Run this as your normal user (it uses sudo where needed)."
command -v dnf >/dev/null || die "dnf not found - this script is for Fedora."
sudo -v

# put <path> [mode] [sudo]  - write stdin to a file, backing up any different existing file
put() {
  local dest=$1 mode=${2:-644} use_sudo=${3:-} tmp
  tmp=$(mktemp); cat >"$tmp"
  if [[ -n $use_sudo ]]; then
    sudo install -D -m "$mode" "$tmp" "$dest"
  else
    mkdir -p "$(dirname "$dest")"
    if [[ -f $dest ]] && ! cmp -s "$tmp" "$dest"; then cp "$dest" "$dest.bak-$STAMP"; fi
    install -m "$mode" "$tmp" "$dest"
  fi
  rm -f "$tmp"
}

# -----------------------------------------------------------------------------
# 1. Packages
# -----------------------------------------------------------------------------
log "Installing packages"

CORE_PKGS=(
  # compositor + portals + session
  labwc xorg-x11-server-Xwayland
  xdg-desktop-portal-wlr xdg-desktop-portal-gtk xdg-user-dirs
  polkit mate-polkit dbus-daemon
  # shell components
  ly waybar fuzzel mako swaybg swaylock swayidle wlopm
  wlr-randr kanshi wdisplays wlsunset brightnessctl
  # audio
  pipewire pipewire-pulseaudio wireplumber pipewire-alsa pavucontrol playerctl pamixer
  # network / bluetooth
  NetworkManager-wifi network-manager-applet NetworkManager-tui bluez blueman
  # screenshots / clipboard / recording
  grim slurp swappy wl-clipboard cliphist wf-recorder
  # apps
  foot thunar thunar-archive-plugin gvfs gvfs-mtp udisks2 udiskie
  firefox mpv imv zathura zathura-pdf-mupdf file-roller
  # extras required by the configs below (notify-send, icons, gsettings)
  libnotify adwaita-icon-theme dconf
)
# fonts: installed non-strictly so a renamed package doesn't abort everything
FONT_PKGS=(jetbrains-mono-fonts google-noto-sans-fonts fontawesome-fonts-all)

sudo dnf install -y "${CORE_PKGS[@]}"
sudo dnf install -y --setopt=strict=0 "${FONT_PKGS[@]}" \
  || echo "warning: some font packages could not be installed (icons may look wrong)"

xdg-user-dirs-update || true

# -----------------------------------------------------------------------------
# 2. Helper scripts (/usr/local/bin)
# -----------------------------------------------------------------------------
log "Installing helper scripts"

put /usr/local/bin/lab-powermenu 755 sudo <<'EOF'
#!/usr/bin/env bash
# Power menu using fuzzel in dmenu mode
menu() { fuzzel --dmenu --prompt "$1" --width 22 --lines "$2"; }
confirm() { [[ "$(printf 'No\nYes\n' | menu "$1? " 2)" == "Yes" ]]; }

choice=$(printf 'Lock\nLogout\nSuspend\nReboot\nShutdown\n' | menu 'Power  ' 5) || exit 0

case "$choice" in
  Lock)     swaylock -f ;;
  Logout)   confirm Logout   && labwc --exit ;;
  Suspend)  systemctl suspend ;;
  Reboot)   confirm Reboot   && systemctl reboot ;;
  Shutdown) confirm Shutdown && systemctl poweroff ;;
esac
EOF

put /usr/local/bin/lab-screenshot 755 sudo <<'EOF'
#!/usr/bin/env bash
# lab-screenshot area|full  -> opens the shot in swappy (save / copy / annotate)
mkdir -p "$HOME/Pictures/Screenshots"
export SWAPPY_DIR="$HOME/Pictures/Screenshots"
case "${1:-area}" in
  area) geom=$(slurp) || exit 0; grim -g "$geom" - | swappy -f - ;;
  full) grim - | swappy -f - ;;
esac
EOF

put /usr/local/bin/lab-record 755 sudo <<'EOF'
#!/usr/bin/env bash
# Toggle screen recording of a selected region
if pgrep -x wf-recorder >/dev/null; then
  pkill -SIGINT -x wf-recorder
  notify-send "Recording stopped" "Saved in ~/Videos"
else
  geom=$(slurp) || exit 0
  mkdir -p "$HOME/Videos"
  notify-send "Recording started"
  wf-recorder -g "$geom" -f "$HOME/Videos/rec-$(date +%F_%H-%M-%S).mp4"
fi
EOF

put /usr/local/bin/lab-clipboard 755 sudo <<'EOF'
#!/usr/bin/env bash
# Clipboard history picker (cliphist + fuzzel)
cliphist list | fuzzel --dmenu --prompt 'Clipboard  ' --width 60 --lines 12 | cliphist decode | wl-copy
EOF

# -----------------------------------------------------------------------------
# 3. labwc
# -----------------------------------------------------------------------------
log "Writing labwc config"

# Keyboard layout is read by labwc from XKB_* variables here.
put "$CONF/labwc/environment" <<'EOF'
XKB_DEFAULT_LAYOUT=tr
XDG_CURRENT_DESKTOP=labwc:wlroots
XDG_SESSION_TYPE=wayland
XDG_SESSION_DESKTOP=labwc
MOZ_ENABLE_WAYLAND=1
XCURSOR_SIZE=24
EOF

sed -e "s/__LAT__/$LAT/" -e "s/__LON__/$LON/" <<'EOF' | put "$CONF/labwc/autostart" 755
# labwc autostart (executed by sh)

# Make the session environment visible to portals / dbus-activated services
dbus-update-activation-environment --systemd \
  WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE XDG_SESSION_DESKTOP DISPLAY

# Dark mode for GTK / libadwaita apps
gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' &
gsettings set org.gnome.desktop.interface gtk-theme 'Adwaita-dark' &
gsettings set org.gnome.desktop.interface icon-theme 'Adwaita' &

# Core session pieces
/usr/libexec/polkit-mate-authentication-agent-1 &
kanshi &
if [ -f "$HOME/Pictures/wallpaper.png" ]; then
  swaybg -i "$HOME/Pictures/wallpaper.png" -m fill &
else
  swaybg -c '#1e1e2e' &
fi
waybar &
mako &

# Night light (edit coordinates, or re-run installer with LAT=.. LON=..)
wlsunset -l __LAT__ -L __LON__ -t 4000 -T 6500 &

# Clipboard history
wl-paste --type text  --watch cliphist store &
wl-paste --type image --watch cliphist store &

# Tray applets + automounting
nm-applet --indicator &
blueman-applet &
udiskie --automount --notify --no-tray &

# Idle: lock after 5 min, screen off after 10 min, lock before sleep
swayidle -w \
  timeout 300 'swaylock -f' \
  timeout 600 "wlopm --off '*'" \
  resume "wlopm --on '*'" \
  before-sleep 'swaylock -f' &
EOF

put "$CONF/labwc/rc.xml" <<'EOF'
<?xml version="1.0"?>
<labwc_config>

  <core>
    <decoration>server</decoration>
    <gap>6</gap>
  </core>

  <theme>
    <name></name>
    <cornerRadius>8</cornerRadius>
    <font place="" name="Noto Sans" size="10" />
  </theme>

  <focus>
    <followMouse>no</followMouse>
    <raiseOnFocus>yes</raiseOnFocus>
  </focus>

  <desktops number="4" />

  <windowSwitcher show="yes" preview="no" outlines="yes" />

  <snapping>
    <overlay enabled="yes" />
  </snapping>

  <!-- Mouse: acceleration disabled (flat profile). Touchpads keep adaptive. -->
  <libinput>
    <device category="non-touch">
      <naturalScroll>no</naturalScroll>
      <pointerSpeed>0.0</pointerSpeed>
      <accelProfile>flat</accelProfile>
    </device>
    <device category="touchpad">
      <tap>yes</tap>
      <naturalScroll>yes</naturalScroll>
      <disableWhileTyping>yes</disableWhileTyping>
      <accelProfile>adaptive</accelProfile>
    </device>
  </libinput>

  <keyboard>
    <default />
    <repeatRate>30</repeatRate>
    <repeatDelay>300</repeatDelay>

    <!-- Launchers -->
    <keybind key="W-Return"><action name="Execute" command="foot" /></keybind>
    <keybind key="W-space"><action name="Execute" command="fuzzel" /></keybind>
    <keybind key="W-d"><action name="Execute" command="fuzzel" /></keybind>
    <keybind key="W-e"><action name="Execute" command="thunar" /></keybind>
    <keybind key="W-b"><action name="Execute" command="firefox" /></keybind>
    <keybind key="W-v"><action name="Execute" command="lab-clipboard" /></keybind>

    <!-- Session -->
    <keybind key="W-l"><action name="Execute" command="swaylock -f" /></keybind>
    <keybind key="W-S-e"><action name="Execute" command="lab-powermenu" /></keybind>
    <keybind key="W-S-c"><action name="Reconfigure" /></keybind>

    <!-- Windows -->
    <keybind key="W-q"><action name="Close" /></keybind>
    <keybind key="A-F4"><action name="Close" /></keybind>
    <keybind key="W-f"><action name="ToggleFullscreen" /></keybind>
    <keybind key="W-Up"><action name="ToggleMaximize" /></keybind>
    <keybind key="W-Down"><action name="Iconify" /></keybind>
    <keybind key="W-Left"><action name="SnapToEdge" direction="left" /></keybind>
    <keybind key="W-Right"><action name="SnapToEdge" direction="right" /></keybind>
    <keybind key="A-Tab"><action name="NextWindow" /></keybind>
    <keybind key="A-S-Tab"><action name="PreviousWindow" /></keybind>

    <!-- Workspaces -->
    <keybind key="W-1"><action name="GoToDesktop" to="1" /></keybind>
    <keybind key="W-2"><action name="GoToDesktop" to="2" /></keybind>
    <keybind key="W-3"><action name="GoToDesktop" to="3" /></keybind>
    <keybind key="W-4"><action name="GoToDesktop" to="4" /></keybind>
    <keybind key="W-S-1"><action name="SendToDesktop" to="1" /></keybind>
    <keybind key="W-S-2"><action name="SendToDesktop" to="2" /></keybind>
    <keybind key="W-S-3"><action name="SendToDesktop" to="3" /></keybind>
    <keybind key="W-S-4"><action name="SendToDesktop" to="4" /></keybind>

    <!-- Screenshots / recording -->
    <keybind key="Print"><action name="Execute" command="lab-screenshot area" /></keybind>
    <keybind key="S-Print"><action name="Execute" command="lab-screenshot full" /></keybind>
    <keybind key="W-Print"><action name="Execute" command="lab-record" /></keybind>

    <!-- Audio -->
    <keybind key="XF86AudioRaiseVolume"><action name="Execute" command="pamixer -i 5" /></keybind>
    <keybind key="XF86AudioLowerVolume"><action name="Execute" command="pamixer -d 5" /></keybind>
    <keybind key="XF86AudioMute"><action name="Execute" command="pamixer -t" /></keybind>
    <keybind key="XF86AudioMicMute"><action name="Execute" command="pamixer --default-source -t" /></keybind>
    <keybind key="XF86AudioPlay"><action name="Execute" command="playerctl play-pause" /></keybind>
    <keybind key="XF86AudioNext"><action name="Execute" command="playerctl next" /></keybind>
    <keybind key="XF86AudioPrev"><action name="Execute" command="playerctl previous" /></keybind>

    <!-- Brightness (laptop panels) -->
    <keybind key="XF86MonBrightnessUp"><action name="Execute" command="brightnessctl set 5%+" /></keybind>
    <keybind key="XF86MonBrightnessDown"><action name="Execute" command="brightnessctl set 5%-" /></keybind>
  </keyboard>

  <mouse>
    <default />
  </mouse>

</labwc_config>
EOF

# Window colors (Catppuccin Mocha)
put "$CONF/labwc/themerc-override" <<'EOF'
border.width: 2
padding.height: 6

window.active.border.color: #89b4fa
window.inactive.border.color: #313244

window.active.title.bg.color: #1e1e2e
window.inactive.title.bg.color: #181825
window.active.label.text.color: #cdd6f4
window.inactive.label.text.color: #6c7086

window.active.button.unpressed.image.color: #cdd6f4
window.inactive.button.unpressed.image.color: #6c7086

menu.items.bg.color: #1e1e2e
menu.items.text.color: #cdd6f4
menu.items.active.bg.color: #313244
menu.items.active.text.color: #89b4fa
menu.separator.color: #45475a

osd.bg.color: #1e1e2e
osd.border.color: #89b4fa
osd.label.text.color: #cdd6f4
EOF

# -----------------------------------------------------------------------------
# 4. Display (kanshi): DP-1 1920x1080 @ 144Hz
# -----------------------------------------------------------------------------
log "Writing display, portal and GTK config"

put "$CONF/kanshi/config" <<'EOF'
profile desk {
  output DP-1 enable mode 1920x1080@144Hz position 0,0 scale 1
}

# anything else (laptop only, other monitors...)
profile fallback {
  output * enable
}
EOF

put "$CONF/xdg-desktop-portal/labwc-portals.conf" <<'EOF'
[preferred]
default=wlr;gtk
org.freedesktop.impl.portal.FileChooser=gtk
org.freedesktop.impl.portal.Settings=gtk
EOF

put "$CONF/gtk-3.0/settings.ini" <<'EOF'
[Settings]
gtk-application-prefer-dark-theme=1
gtk-theme-name=Adwaita-dark
gtk-icon-theme-name=Adwaita
gtk-font-name=Noto Sans 10
gtk-cursor-theme-size=24
EOF

put "$CONF/gtk-4.0/settings.ini" <<'EOF'
[Settings]
gtk-application-prefer-dark-theme=1
gtk-icon-theme-name=Adwaita
gtk-font-name=Noto Sans 10
EOF

# -----------------------------------------------------------------------------
# 5. Waybar - bottom panel, KDE Plasma style
#    [launcher] [task list ........................] [tray vol bl bat clock power]
# -----------------------------------------------------------------------------
log "Writing waybar config"

put "$CONF/waybar/config.jsonc" <<'EOF'
{
  "layer": "top",
  "position": "bottom",
  "height": 38,
  "exclusive": true,
  "spacing": 0,

  "modules-left": ["custom/launcher", "wlr/taskbar"],
  "modules-center": [],
  "modules-right": ["tray", "pulseaudio", "backlight", "battery", "clock", "custom/power"],

  "custom/launcher": {
    "format": "\uf009",
    "tooltip": false,
    "on-click": "fuzzel"
  },

  "wlr/taskbar": {
    "format": "{icon}",
    "icon-size": 20,
    "tooltip-format": "{title}",
    "on-click": "activate",
    "on-click-middle": "close"
  },

  "tray": {
    "icon-size": 18,
    "spacing": 10
  },

  "pulseaudio": {
    "format": "{icon} {volume}%",
    "format-muted": "\uf6a9 muted",
    "format-icons": { "default": ["\uf027", "\uf028"] },
    "scroll-step": 5,
    "on-click": "pavucontrol",
    "on-click-right": "pamixer -t",
    "tooltip-format": "{desc}"
  },

  "backlight": {
    "format": "\uf185 {percent}%",
    "scroll-step": 5,
    "on-scroll-up": "brightnessctl set 5%+",
    "on-scroll-down": "brightnessctl set 5%-",
    "tooltip": false
  },

  "battery": {
    "states": { "warning": 25, "critical": 12 },
    "format": "{icon} {capacity}%",
    "format-charging": "\uf0e7 {capacity}%",
    "format-plugged": "\uf1e6 {capacity}%",
    "format-icons": ["\uf244", "\uf243", "\uf242", "\uf241", "\uf240"],
    "tooltip-format": "{timeTo}"
  },

  "clock": {
    "format": "{:%H:%M}",
    "format-alt": "{:%d %B %Y, %A}",
    "tooltip-format": "<tt>{calendar}</tt>",
    "calendar": {
      "mode": "month",
      "weeks-pos": "right",
      "format": {
        "today": "<span color='#89b4fa'><b>{}</b></span>",
        "weeks": "<span color='#6c7086'>{}</span>"
      }
    }
  },

  "custom/power": {
    "format": "\uf011",
    "tooltip": false,
    "on-click": "lab-powermenu"
  }
}
EOF

put "$CONF/waybar/style.css" <<'EOF'
/* Catppuccin Mocha: base #1e1e2e  surface #313244  text #cdd6f4  accent #89b4fa */
* {
  font-family: "JetBrains Mono", "Font Awesome 6 Free", "Font Awesome 6 Free Solid", "Noto Sans", sans-serif;
  font-size: 13px;
  border: none;
  border-radius: 0;
  min-height: 0;
}

window#waybar {
  background: rgba(30, 30, 46, 0.96);
  border-top: 1px solid #313244;
  color: #cdd6f4;
}

tooltip {
  background: #1e1e2e;
  border: 1px solid #89b4fa;
  border-radius: 8px;
}
tooltip label { color: #cdd6f4; }

/* Launcher (Plasma "kickoff" style) */
#custom-launcher {
  color: #1e1e2e;
  background: #89b4fa;
  padding: 0 16px;
  font-size: 15px;
}
#custom-launcher:hover { background: #b4befe; }

/* Task manager */
#taskbar { margin: 0 6px; }
#taskbar button {
  padding: 0 12px;
  margin: 5px 2px;
  border-radius: 8px;
  border-bottom: 2px solid transparent;
  background: transparent;
  color: #cdd6f4;
}
#taskbar button:hover { background: #313244; }
#taskbar button.active {
  background: #313244;
  border-bottom: 2px solid #89b4fa;
}

/* Right side */
#tray, #pulseaudio, #backlight, #battery, #clock, #custom-power {
  padding: 0 12px;
  color: #cdd6f4;
}
#pulseaudio:hover, #backlight:hover, #clock:hover, #battery:hover { background: #313244; }

#pulseaudio.muted { color: #6c7086; }
#battery.warning:not(.charging)  { color: #f9e2af; }
#battery.critical:not(.charging) { color: #f38ba8; }
#battery.charging, #battery.plugged { color: #a6e3a1; }

#clock { font-weight: bold; }

#custom-power { color: #f38ba8; padding: 0 16px; }
#custom-power:hover { background: #f38ba8; color: #1e1e2e; }

#tray > .passive { -gtk-icon-effect: dim; }
#tray > .needs-attention { -gtk-icon-effect: highlight; }
EOF

# -----------------------------------------------------------------------------
# 6. fuzzel, mako, swaylock, foot - matching theme
# -----------------------------------------------------------------------------
log "Writing fuzzel / mako / swaylock / foot config"

put "$CONF/fuzzel/fuzzel.ini" <<'EOF'
[main]
font=JetBrains Mono:size=12
terminal=foot
prompt="❯ "
icon-theme=Adwaita
width=40
lines=10
horizontal-pad=22
vertical-pad=16
inner-pad=10
line-height=24
layer=overlay

[colors]
background=1e1e2ef2
text=cdd6f4ff
prompt=89b4faff
input=cdd6f4ff
match=89b4faff
selection=313244ff
selection-text=cdd6f4ff
selection-match=89b4faff
counter=6c7086ff
border=89b4faff

[border]
width=2
radius=12
EOF

put "$CONF/mako/config" <<'EOF'
font=JetBrains Mono 11
background-color=#1e1e2ef2
text-color=#cdd6f4
border-color=#89b4fa
progress-color=over #313244
border-size=2
border-radius=12
padding=12,16
margin=12
width=360
height=140
icons=1
max-icon-size=48
anchor=top-right
layer=overlay
default-timeout=6000
ignore-timeout=0
max-visible=5

[urgency=low]
border-color=#45475a
default-timeout=3000

[urgency=high]
border-color=#f38ba8
default-timeout=0
EOF

put "$CONF/swaylock/config" <<'EOF'
color=1e1e2e
font=JetBrains Mono
indicator-radius=90
indicator-thickness=8
show-failed-attempts
ignore-empty-password

inside-color=1e1e2e
inside-clear-color=1e1e2e
inside-ver-color=1e1e2e
inside-wrong-color=1e1e2e
line-color=313244
line-clear-color=313244
line-ver-color=313244
line-wrong-color=313244
ring-color=89b4fa
ring-clear-color=f9e2af
ring-ver-color=89b4fa
ring-wrong-color=f38ba8
key-hl-color=a6e3a1
bs-hl-color=f38ba8
text-color=cdd6f4
text-clear-color=f9e2af
text-ver-color=89b4fa
text-wrong-color=f38ba8
EOF

put "$CONF/foot/foot.ini" <<'EOF'
[main]
font=JetBrains Mono:size=11
pad=10x8

[colors]
alpha=0.95
background=1e1e2e
foreground=cdd6f4
regular0=45475a
regular1=f38ba8
regular2=a6e3a1
regular3=f9e2af
regular4=89b4fa
regular5=f5c2e7
regular6=94e2d5
regular7=bac2de
bright0=585b70
bright1=f38ba8
bright2=a6e3a1
bright3=f9e2af
bright4=89b4fa
bright5=f5c2e7
bright6=94e2d5
bright7=a6adc8
EOF

# -----------------------------------------------------------------------------
# 7. Services
# -----------------------------------------------------------------------------
log "Enabling services"

sudo systemctl enable --now NetworkManager.service
sudo systemctl enable --now bluetooth.service

# PipeWire runs as user services - enable for every user
sudo systemctl --global enable pipewire.socket pipewire-pulse.socket wireplumber.service

# udisks2 is D-Bus activated; make sure the unit is known/enabled
sudo systemctl enable udisks2.service 2>/dev/null || true

# groups for hardware access (brightness, input)
sudo usermod -aG video,input "$(id -un)" || true

# Boot into graphical target and use ly as login manager
sudo systemctl set-default graphical.target
for dm in gdm sddm lightdm lxdm; do
  if systemctl is-enabled "$dm.service" >/dev/null 2>&1; then
    sudo systemctl disable "$dm.service"
  fi
done

sudo systemctl disable getty@tty2.service 2>/dev/null || true
if systemctl list-unit-files 'ly@.service' --no-legend 2>/dev/null | grep -q 'ly@'; then
  sudo systemctl enable ly@tty2.service       # newer ly packaging
else
  sudo systemctl enable ly.service
fi

# -----------------------------------------------------------------------------
# Done
# -----------------------------------------------------------------------------
cat <<EOF

${c_blue}Done.${c_off} Reboot, then pick "labwc" in ly (it's remembered afterwards).

Key bindings (Super = Win key):
  Super+Return    terminal (foot)          Super+Space / D   app launcher (fuzzel)
  Super+E         thunar                   Super+B           firefox
  Super+V         clipboard history        Super+L           lock
  Super+Shift+E   power menu (fuzzel)      Super+Shift+C     reload labwc config
  Super+Q         close window             Super+F           fullscreen
  Super+Arrows    snap / maximize / min    Alt+Tab           switch windows
  Super+1..4      workspace                Super+Shift+1..4  move window to workspace
  Print / Shift+Print   screenshot area / full (swappy)    Super+Print   toggle recording

Notes:
  - Wallpaper: put an image at ~/Pictures/wallpaper.png (otherwise a solid color is used).
  - Night light coordinates: ${LAT}, ${LON}  (edit ~/.config/labwc/autostart)
  - Reload waybar after edits:  pkill -SIGUSR2 waybar
  - Previous config files were backed up as *.bak-${STAMP}
EOF
