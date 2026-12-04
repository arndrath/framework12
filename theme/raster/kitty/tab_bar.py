# Raster · kitty tab bar
# Tabs are plain words, aligned with the terminal text. The active tab is
# underlined (Raster: "a solid line means: this one"), inactive tabs are grey.
# Colours come from raster.conf (active_tab_* / inactive_tab_*).
from kitty.fast_data_types import Screen
from kitty.tab_bar import DrawData, ExtraData, TabBarData, draw_title

GAP = "   "


def draw_tab(
    draw_data: DrawData, screen: Screen, tab: TabBarData,
    before: int, max_title_length: int, index: int, is_last: bool,
    extra_data: ExtraData,
) -> int:
    if tab.is_active:
        screen.cursor.decoration = 1  # straight underline
    draw_title(draw_data, screen, tab, index, max_title_length)
    screen.cursor.decoration = 0
    if not is_last:
        screen.draw(GAP)
    return screen.cursor.x
