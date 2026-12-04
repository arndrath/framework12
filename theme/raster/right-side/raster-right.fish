# Rechte Seite (Raster): Reiter "Terminal" | "Notizen"
# Wird von `kitten panel … fish ~/.config/kitty/raster-right.fish` gestartet.
# Braucht `allow_remote_control yes` in kitty.conf.
kitten @ set-tab-title Terminal
kitten @ launch --type=tab --tab-title Notizen --cwd ~/Nextcloud/Notizen --keep-focus fish -C notes
exec fish
