# Rechte Seite (Raster): Reiter "Terminal" | "Notizen"
# Wird von `kitten panel … fish ~/.config/kitty/raster-right.fish` gestartet.
# Braucht `allow_remote_control yes` in kitty.conf.
# feine Linie (#262626) links und oben: Bild in Panelgröße, "tiled" (clamped streckt die Ränder nicht)
kitten @ set-background-image --layout tiled ~/.config/kitty/raster-edge.png
kitten @ set-tab-title Terminal
kitten @ launch --type=tab --tab-title Notizen --cwd ~/Nextcloud/Notizen --keep-focus fish -C notes
exec fish
