// Port of lib/bombadil-inspect/src/container_size.rs.
// Pure-BAML state model for ResizeObserver-measured container dimensions.

class Size {
    width: float,
    height: float,

    function new(width: float, height: float) -> Size {
        Size {
            width: width,
            height: height,
        }
    }

    function is_positive(self) -> bool {
        self.width > 0.0 && self.height > 0.0
    }
}

/// Tracks the measured `(width, height)` of a single observed DOM element.
class ContainerSize {
    size: Size?,

    function empty() -> ContainerSize {
        ContainerSize { size: null }
    }

    function of(width: float, height: float) -> ContainerSize {
        ContainerSize {
            size: Size.new(width, height),
        }
    }

    function on_resize(self, width: float, height: float) -> void {
        self.size = Size.new(width, height);
    }

    function reset(self) -> void {
        self.size = null;
    }
}

/// Measured container and image dimensions across all inspector panes.
class ViewportMetrics {
    timeline: Size?,
    screenshot_before: Size?,
    screenshot_after: Size?,
    screenshot_before_natural: Size?,
    screenshot_after_natural: Size?,
    details_before: Size?,
    details_after: Size?,
    action_items: map<int, Size>,

    function default() -> ViewportMetrics {
        ViewportMetrics {
            timeline: null,
            screenshot_before: null,
            screenshot_after: null,
            screenshot_before_natural: null,
            screenshot_after_natural: null,
            details_before: null,
            details_after: null,
            action_items: {},
        }
    }

    function with_container(self, container_id: string, size: Size) -> ViewportMetrics {
        match (container_id) {
            "timeline" => ViewportMetrics {
                ...self,
                timeline: size,
            },
            "screenshot-before" => ViewportMetrics {
                ...self,
                screenshot_before: size,
            },
            "screenshot-after" => ViewportMetrics {
                ...self,
                screenshot_after: size,
            },
            "details-before" => ViewportMetrics {
                ...self,
                details_before: size,
            },
            "details-after" => ViewportMetrics {
                ...self,
                details_after: size,
            },
            _ => self,
        }
    }

    function with_natural_size(self, role: "before" | "after", size: Size) -> ViewportMetrics {
        match (role) {
            "before" => ViewportMetrics {
                ...self,
                screenshot_before_natural: size,
            },
            "after" => ViewportMetrics {
                ...self,
                screenshot_after_natural: size,
            },
        }
    }

    function with_action_item(self, index: int, size: Size) -> ViewportMetrics {
        let updated: map<int, Size> = { ...self.action_items };
        updated.set(index, size);
        ViewportMetrics {
            ...self,
            action_items: updated,
        }
    }

    function action_item(self, index: int) -> Size? {
        self.action_items.get(index)
    }
}
