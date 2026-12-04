# Raster · kitty tab bar
# Tabs are plain words, aligned with the terminal text. One fine line runs
# under the whole tab bar, from the left edge of the panel (topline #262626),
# in line with the lower edge of the rulers; under the active tab it turns
# white (Raster: "a solid line means: this one"). Inactive tabs are grey.
# Text colours come from raster.conf (active_tab_* / inactive_tab_*).
from kitty.fast_data_types import Screen
from kitty.tab_bar import DrawData, ExtraData, TabBarData, draw_title

GAP = "   "
LINE = 0x262626      # topline
ACTIVE = 0xF2F2F2    # topink


def _rgb(c: int) -> int:
    # kitty's encoding for true colours in cursor attributes
    return (c << 8) | 2


def draw_tab(
    draw_data: DrawData, screen: Screen, tab: TabBarData,
    before: int, max_title_length: int, index: int, is_last: bool,
    extra_data: ExtraData,
) -> int:
    screen.cursor.decoration = 1  # straight underline everywhere ...
    if index == 1:
        # the tab bar has no margin: one grey underlined blank cell takes its place, so
        # the line reaches the left edge and the text lines up with the terminal text
        screen.cursor.decoration_fg = _rgb(LINE)
        screen.draw(" ")
    screen.cursor.decoration_fg = _rgb(ACTIVE if tab.is_active else LINE)
    draw_title(draw_data, screen, tab, index, max_title_length)
    end = screen.cursor.x
    screen.cursor.decoration_fg = _rgb(LINE)  # ... grey between and after tabs
    if is_last:
        screen.draw(" " * max(0, screen.columns - screen.cursor.x))
    else:
        screen.draw(GAP)
    screen.cursor.decoration = 0
    return end if is_last else screen.cursor.x
