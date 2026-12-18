// Generated from Chrome DevTools Protocol domain `Performance`. Do not edit.

/// Run-time execution metric.
class Metric {
    /// Metric name.
    name: string,
    /// Metric value.
    value: float,
}

/// Disable collecting and reporting metrics.
class DisableParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Performance.disable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Performance.disable"
        }
    }

    implements cdp_types.Command {
        type Response = DisableReturns;
    }
}

/// Disable collecting and reporting metrics.
class DisableReturns {}

/// Time domain to use for collecting and reporting duration metrics.
type EnableTimeDomain = "timeTicks" | "threadTicks";

/// Enable collecting and reporting metrics.
class EnableParams {
    /// Time domain to use for collecting and reporting duration metrics.
    time_domain: EnableTimeDomain? @json.rename("timeDomain"),

    @@json.omit_nulls

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Performance.enable"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Performance.enable"
        }
    }

    implements cdp_types.Command {
        type Response = EnableReturns;
    }
}

/// Enable collecting and reporting metrics.
class EnableReturns {}

/// Retrieve current values of run-time metrics.
class GetMetricsParams {
    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Performance.getMetrics"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Performance.getMetrics"
        }
    }

    implements cdp_types.Command {
        type Response = GetMetricsReturns;
    }
}

/// Retrieve current values of run-time metrics.
class GetMetricsReturns {
    /// Current values for run-time metrics.
    metrics: Metric[],
}

/// Current values of the metrics.
class EventMetrics {
    /// Current values of the metrics.
    metrics: Metric[],
    /// Timestamp title.
    title: string,

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            "Performance.metrics"
        }
    }

    implements cdp_types.MethodType {
        function method_id() -> cdp_types.MethodId {
            "Performance.metrics"
        }
    }
}
