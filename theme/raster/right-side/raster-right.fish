# Rechte Seite (Raster): Reiter "Terminal" | "Notizen"
# Wird von `kitten panel … fish ~/.config/kitty/raster-right.fish` gestartet.
# Braucht `allow_remote_control yes` in kitty.conf.
# feine Linie (#262626) links und oben: 2×2-Bild (oben + links grau, Rest schwarz), Ränder werden gestreckt
kitten @ set-background-image --layout clamped ~/.config/kitty/raster-line.png
kitten @ set-tab-title Terminal
kitten @ launch --type=tab --tab-title Notizen --cwd ~/Nextcloud/Notizen --keep-focus fish -C notes
exec fish
