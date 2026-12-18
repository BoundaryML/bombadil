// Port of lib/bombadil-inspect/src/list_autoscroll.rs.
// Computes autoscroll target positions so the selected action stays visible in its list.

class RectBounds {
    top: float,
    bottom: float,
    height: float,

    function new(top: float, bottom: float) -> RectBounds {
        RectBounds {
            top: top,
            bottom: bottom,
            height: bottom - top,
        }
    }
}

/// Returns true when `item` lies completely within `container`'s vertical bounds.
function is_fully_visible(container: RectBounds, item: RectBounds) -> bool throws never {
    item.top >= container.top && item.bottom <= container.bottom
}

/// Computes the new container `scrollTop` that centers `item` inside `container`,
/// or `null` if `item` is already fully visible.
function compute_autoscroll_top(
    container: RectBounds,
    item: RectBounds,
    current_scroll_top: float,
) -> float? throws never {
    if (is_fully_visible(container, item)) {
        return null;
    }
    let item_center = item.top + item.height / 2.0;
    let container_center = container.top + container.height / 2.0;
    let scroll_offset = item_center - container_center;
    current_scroll_top + scroll_offset
}

/// Pure state tracker mirroring `use_list_autoscroll(selected_index)`.
class ListAutoscroll {
    last_selected_index: int?,
    pending_index: int?,

    function new() -> ListAutoscroll {
        ListAutoscroll {
            last_selected_index: null,
            pending_index: null,
        }
    }

    function on_select(self, selected_index: int) -> ListAutoscroll {
        if (self.last_selected_index == selected_index) {
            return self;
        }
        ListAutoscroll {
            last_selected_index: selected_index,
            pending_index: selected_index,
        }
    }

    function clear_pending(self) -> ListAutoscroll {
        ListAutoscroll {
            ...self,
            pending_index: null,
        }
    }
}
