# Rechte Seite (Raster): Reiter "Terminal" | "Notizen"
# Wird von `kitten panel … fish ~/.config/kitty/raster-right.fish` gestartet.
# Braucht `allow_remote_control yes` in kitty.conf.
# feine Linie (#262626) am linken Rand: 2×1-Bild, linkes Pixel grau, Ränder werden gestreckt
kitten @ set-background-image --layout clamped ~/.config/kitty/raster-line.png
kitten @ set-tab-title Terminal
kitten @ launch --type=tab --tab-title Notizen --cwd ~/Nextcloud/Notizen --keep-focus fish -C notes
exec fish
