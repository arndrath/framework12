#!/bin/bash
# Raster: load a single KWin script file once, for tests and probes.
# usage: kwin-run.sh file.js name
# Use a new name for each run: KWin may refuse to run a reloaded script under the same name.
# console.warn() output: journalctl --user -f
f=$(realpath "$1"); n=$2
gdbus call --session -d org.kde.KWin -o /Scripting -m org.kde.kwin.Scripting.unloadScript "$n" >/dev/null
for i in $(seq 50); do gdbus call --session -d org.kde.KWin -o /Scripting -m org.kde.kwin.Scripting.isScriptLoaded "$n" | grep -q false && break; sleep 0.1; done
id=$(gdbus call --session -d org.kde.KWin -o /Scripting -m org.kde.kwin.Scripting.loadScript "$f" "$n" | grep -o -- '-\?[0-9]\+')
[ "$id" -ge 0 ] || { echo "load failed: $id"; exit 1; }
gdbus call --session -d org.kde.KWin -o /Scripting/Script$id -m org.kde.kwin.Script.run >/dev/null
echo "id=$id"
