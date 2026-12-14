# Raster: change ~/.config/inputactions/config.yaml in one step. Sourced by rooms.fish and
# ../left/install.fish, not run by itself.
#
# InputActions reads the file as soon as it changes. So every change is made on a copy next to
# it ($ia_new), the copy is checked and then put in its place with one mv:
#   ia_begin; or exit 1     copy to work on ($ia_new); fails if there is no config.yaml
#   ... change $ia_new ...
#   ia_commit; or exit 1    check it, swap it in, reload, ask InputActions. If InputActions finds
#                           an error, the file from before comes back.
# Nothing changed: the file is not touched.

set -g ia ~/.config/inputactions/config.yaml
set -g ia_new $ia.raster-new

function ia_begin
    test -e $ia; and cp -p $ia $ia_new
end

# a filter over the copy: its output replaces it
function ia_filter
    $argv < $ia_new > $ia_new.part
    and cat $ia_new.part > $ia_new
    set -l rc $status
    rm -f $ia_new.part
    return $rc
end

# what InputActions says about the config it has read; empty: nothing. (Its exit code is 0 with
# errors too.) Not running: empty.
function ia_issues
    inputactions config issues 2>/dev/null | string match -v -r '^\s*$' | string collect
end

# is the file YAML, with no section left empty ("Expected a map, but got null")?
function ia_check --argument-names file
    if python3 -c 'import yaml' 2>/dev/null
        python3 -I -c '
import sys, yaml
try:
    d = yaml.safe_load(open(sys.argv[1]))
except yaml.YAMLError as e:
    sys.exit("not YAML: %s" % e)
if d is None: sys.exit(0)
if not isinstance(d, dict): sys.exit("not a map")
for k, v in d.items():
    if v is None: sys.exit("%s: is empty" % k)
    if isinstance(v, dict) and "gestures" in v and not v["gestures"]: sys.exit("%s: gestures: is empty" % k)
' $file
    else
        # without PyYAML: only that "gestures:" has something in it
        awk '/^ *#/ || /^ *$/ { next }
             open && !/^    / { print "line " NR ": gestures: is empty"; bad = 1; exit }
             { open = /^  gestures: *$/ }
             END { if (open && !bad) { print "gestures: is empty"; bad = 1 } exit bad }' $file >&2
    end
end

function ia_commit
    if cmp -s $ia $ia_new
        rm -f $ia_new
        return 0
    end
    # what was wrong before is not this change's fault
    set -l before (ia_issues)
    if not ia_check $ia_new
        echo "config.yaml of InputActions not changed, the new one would be wrong (above); it is in $ia_new" >&2
        return 1
    end
    cp -p $ia $ia.raster-old
    and mv $ia_new $ia
    or begin
        echo "could not write $ia" >&2
        return 1
    end
    inputactions config reload >/dev/null 2>&1
    set -l after (ia_issues)
    if test -n "$after"; and test -z "$before"
        echo "InputActions does not accept the new config.yaml; the one from before is back:" >&2
        echo $after >&2
        mv $ia.raster-old $ia
        inputactions config reload >/dev/null 2>&1
        return 1
    end
    rm -f $ia.raster-old
end
