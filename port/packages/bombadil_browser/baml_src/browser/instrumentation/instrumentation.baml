// CDP Fetch-based JavaScript and HTML coverage instrumentation with async source-map resolution.
// Uses `baml.sync.Channel<InstrumentationError>.bounded(1)` and
// `baml.sync.Channel<SourceMapJob>.unbounded()` (`for (let job in source_map_jobs)`).
// Port of `lib/bombadil-browser/src/browser/instrumentation.rs`.

/// Error raised while enabling or running CDP Fetch instrumentation.
class InstrumentationError {
    message: string,

    function new(message: string) -> InstrumentationError throws never {
        InstrumentationError { message: message }
    }

    function with_context(self, context: string) -> InstrumentationError throws never {
        InstrumentationError {
            message: `${context}: ${self.message}`,
        }
    }

    implements baml.ToString {
        function to_string(self) -> string {
            self.message
        }
    }
}

/// Headers invalidated by instrumentation or connection-specific hop-by-hop headers.
const _EXCLUDED_HEADERS: string[] = [
    "content-length",
    "content-encoding",
    "transfer-encoding",
    "content-md5",
    "digest",
    "content-range",
    "connection",
    "keep-alive",
    "proxy-authenticate",
    "proxy-authorization",
    "te",
    "trailer",
    "upgrade",
    "etag",
];

/// A dev server can serve a module under a new URL on every reload, each with
/// its own small map. The map of a single large bundle can be tens of megabytes.
const SOURCE_MAPS_BYTES_MAX: int = 67108864; // 64 << 20

enum Interception {
    Instrument,
    PassThrough,
    Block,
}

/// Determines whether a paused request should be instrumented, passed through, or blocked.
function interception_of(
    allow_urls: root.match_pattern.MatchPattern[],
    url: baml.url.Url,
    is_document_main: bool,
) -> Interception throws never {
    // No pattern can describe a blob: or data: URL. Such a URL was created
    // by a page that was itself let through.
    if (
        !root.match_pattern.MatchPattern.covers_scheme(url)
            || allow_urls.some((pattern) -> { pattern.matches(url) })
    ) {
        return Interception.Instrument;
    }
    if (is_document_main) {
        return Interception.Block;
    }
    if (url.scheme() == "file") {
        // By default only the one file is allowed for a file origin, but
        // scripts and frames it loads from disk still belong to it.
        return Interception.Instrument;
    }
    Interception.PassThrough
}

/// A hash of the original ETag, or of the body when there is none, so the
/// browser revalidates when content changes.
function content_etag(headers: map<string, string>, body: string) -> string throws never {
    let content = headers.get("etag") ?? body;
    stdx.hash
        .as_u64(stdx.hash.fnv1a64(content.to_utf8()))
        .to_string()
}

class _ScriptAwaitingMap {
    url: baml.url.Url,
    source_id: root.instrumentation.SourceId,
    text: string,
    etag: string,
}

class SourceMapJob {
    event: cdp_protocol.browser_protocol.fetch.EventRequestPaused,
    script: _ScriptAwaitingMap,
}

class _CachedMap<M> {
    etag: string,
    source_map: M,
    bytes: int,
}

/// The parsed map of each script. Emptied before a map that would take it over
/// `bytes_max`, so only a single map can be over.
class SourceMaps<M> {
    bytes_max: int,
    bytes: int,
    maps: map<string, _CachedMap<M>>,

    function new(bytes_max: int) -> SourceMaps<M> throws never {
        SourceMaps<M> {
            bytes_max: bytes_max,
            bytes: 0,
            maps: {},
        }
    }

    function get(self, source_id: root.instrumentation.SourceId, etag: string) -> M? throws never {
        let cached = self.maps.get(source_id.as_str()) ?? return null;
        if (cached.etag == etag) {
            cached.source_map
        } else {
            null
        }
    }

    function put(
        self,
        source_id: root.instrumentation.SourceId,
        etag: string,
        source_map: M,
        bytes: int,
    ) -> void throws never {
        let key = source_id.as_str();
        if let replaced: _CachedMap<M> = self.maps.get(key) {
            self.maps.delete(key);
            self.bytes -= replaced.bytes;
        }
        if (self.bytes + bytes > self.bytes_max) {
            self.maps.clear();
            self.bytes = 0;
        }
        self.maps.set(key, _CachedMap<M> {
            etag: etag,
            source_map: source_map,
            bytes: bytes,
        });
        self.bytes += bytes;
    }
}

class _SourceMapResolver {
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    frame_id: cdp_protocol.browser_protocol.page.FrameId,
    allow_urls: root.match_pattern.MatchPattern[],
    blocks: root.instrumentation.BlockRegistry,
    source_maps: SourceMaps<root.instrumentation.SourceMap>,

    function finish(self, job: SourceMapJob) -> void throws never {
        let script = job.script;
        if (self.source_maps.get(script.source_id, script.etag) == null) {
            let loaded: (root.instrumentation.SourceMap, int)? = self.source_map(script) catch (e) {
                InstrumentationError => {
                    log.debug(`no source map for ${script.url}: ${e}`);
                    null
                },
            };
            if let pair: (root.instrumentation.SourceMap, int) = loaded {
                self.source_maps.put(script.source_id, script.etag, pair.0, pair.1);
            }
        }
        let source_map = self.source_maps.get(script.source_id, script.etag);
        _finish_script(
            self.connection,
            self.session_id,
            self.blocks,
            job,
            source_map,
        );
    }

    /// The script's map and the size of its JSON.
    function source_map(self, script: _ScriptAwaitingMap) -> (root.instrumentation.SourceMap, int)
        throws InstrumentationError
    {
        let map_url = root.instrumentation.source_mapping_url(script.text)
            ?? throw InstrumentationError.new("the script names no map");
        let location = root.instrumentation.locate(script.url, map_url) catch (e) {
            oxc_instrument.SourceMapError | baml.url.Error =>
                throw InstrumentationError.new(e.to_string()),
        };
        let json = match (location) {
            let inline: root.instrumentation.InlineLocation => inline.json,
            let remote: root.instrumentation.RemoteLocation => {
                if (
                    interception_of(self.allow_urls, remote.url, false) != Interception.Instrument
                ) {
                    throw InstrumentationError.new(`the map is at a disallowed URL: ${remote.url}`);
                }
                self.load(remote.url)
            },
        };
        let parsed = oxc_instrument.SourceMap.parse(json) catch (e) {
            oxc_instrument.SourceMapError => throw InstrumentationError.new(e.to_string()),
        };
        (parsed, json.byte_length())
    }

    /// Loads `url` the way the page would, with its cookies and through the
    /// browser's proxy.
    function load(self, url: baml.url.Url) -> string throws InstrumentationError {
        let res = self.connection.send(
            cdp_protocol.browser_protocol.network.LoadNetworkResourceParams {
                frame_id: self.frame_id,
                url: url.as_str(),
                options: cdp_protocol.browser_protocol.network.LoadNetworkResourceOptions {
                    disable_cache: false,
                    include_credentials: true,
                },
            },
            session_id = self.session_id,
        ) catch (e) {
            cdp.CdpError => throw InstrumentationError.new(`failed loading the map: ${e}`),
        };
        let resource = res.resource;
        let stream = if (resource.success) {
            resource.stream
        } else {
            null
        };
        let status_str = match (resource.http_status_code) {
            let code: float => `${code}`,
            null => "none",
        };
        let handle = stream
            ?? throw InstrumentationError.new(
                `failed loading the map: ${resource.net_error_name ?? "no error"} (HTTP status ${status_str})`,
            );
        let bytes = self.read(url, handle) catch (e) {
            InstrumentationError => throw e.with_context("failed reading the map"),
        };
        string.from_utf8(bytes) catch (e) {
            baml.errors.InvalidArgument =>
                throw InstrumentationError.new(`the map is not UTF-8: ${e.message}`),
        }
    }

    function read(
        self,
        url: baml.url.Url,
        stream: cdp_protocol.browser_protocol.io.StreamHandle,
    ) -> uint8array throws InstrumentationError {
        defer {
            self.connection.post(
                cdp_protocol.browser_protocol.io.CloseParams { handle: stream },
                session_id = self.session_id,
            ) catch (e) {
                cdp.CdpError => {
                    log.debug(`failed closing the stream of ${url}: ${e}`);
                },
            };
        }
        let chunks: uint8array[] = [];
        while (true) {
            let chunk = self.connection.send(
                cdp_protocol.browser_protocol.io.ReadParams { handle: stream },
                session_id = self.session_id,
            ) catch (e) {
                cdp.CdpError => throw InstrumentationError.new(e.to_string()),
            };
            let decoded = if (chunk.base64_encoded == true) {
                uint8array.from_base64(chunk.data) catch (e) {
                    baml.errors.InvalidArgument => throw InstrumentationError.new(e.message),
                }
            } else {
                chunk.data.to_utf8()
            };
            chunks.push(decoded);
            if (chunk.eof) {
                break;
            }
        }
        _concat_bytes(chunks)
    }
}

function _concat_bytes(chunks: uint8array[]) -> uint8array throws never {
    if (chunks.length() == 0) {
        return b"";
    }
    if (chunks.length() == 1) {
        return chunks[0];
    }
    let total = chunks.reduce((acc, c) -> { acc + c.length() }, 0);
    let out = uint8array.zeroes(total) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let pos = 0;
    for (let c in chunks) {
        let i = 0;
        while (i < c.length()) {
            out[pos + i] = c[i];
            i += 1;
        }
        pos += c.length();
    }
    out
}

function _continue_request(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    event: cdp_protocol.browser_protocol.fetch.EventRequestPaused,
) -> void throws InstrumentationError {
    connection.send(
        cdp_protocol.browser_protocol.fetch.ContinueRequestParams {
            request_id: event.request_id,
        },
        session_id = session_id,
    ) catch (e) {
        cdp.CdpError => throw InstrumentationError.new(`failed continuing request: ${e}`),
    };
}

function _continue_after_failure(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    event: cdp_protocol.browser_protocol.fetch.EventRequestPaused,
    error: InstrumentationError,
) -> void throws never {
    if (error.message.includes("Invalid InterceptionId")) {
        log.debug(
            `interception invalidated (likely due to navigation): ${event.request.url}`,
        );
        return;
    }
    log.warn(
        `failed handling request to ${event.request.url}, continuing it as is: ${error}`,
    );
    _continue_request(connection, session_id, event) catch (e) {
        InstrumentationError => {
            log.warn(`failed continuing request after handling it failed: ${e}`);
        },
    };
}

function _fulfill_request(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    event: cdp_protocol.browser_protocol.fetch.EventRequestPaused,
    body_instrumented: string,
    etag: string,
) -> void throws InstrumentationError {
    let response_headers: cdp_protocol.browser_protocol.fetch.HeaderEntry[] = [
        cdp_protocol.browser_protocol.fetch.HeaderEntry {
            name: "etag",
            value: etag,
        },
    ];
    if let headers: cdp_protocol.browser_protocol.fetch.HeaderEntry[] = event.response_headers {
        for (let header in headers) {
            if (!_EXCLUDED_HEADERS.includes(header.name.to_lower_case())) {
                response_headers.push(cdp_protocol.browser_protocol.fetch.HeaderEntry {
                    name: header.name,
                    value: header.value,
                });
            }
        }
    }
    let body_b64 = body_instrumented.to_utf8().to_base64();
    connection.send(
        cdp_protocol.browser_protocol.fetch.FulfillRequestParams {
            request_id: event.request_id,
            body: cdp_types.Binary.new(body_b64),
            response_code: 200,
            response_headers: response_headers,
        },
        session_id = session_id,
    ) catch (e) {
        cdp.CdpError => throw InstrumentationError.new(`failed fulfilling request: ${e}`),
    };
    log.debug(`intercepted and instrumented request: ${event.request.url}`);
}

function _instrument_script(
    source_id: root.instrumentation.SourceId,
    text: string,
    source_map: root.instrumentation.SourceMap?,
) -> root.instrumentation.Instrumented throws InstrumentationError {
    // As we can't know if the script is an ES module or a regular script,
    // we use Unambiguous to let the parser decide.
    root.instrumentation.instrument_source_code(
        source_id.as_str(),
        text,
        oxc_instrument.SourceType.Unambiguous,
        source_map,
    ) catch (e) {
        oxc_instrument.ParseError | oxc_instrument.SemanticError =>
            throw InstrumentationError.new(e.to_string()),
    }
}

function _finish_script(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    blocks: root.instrumentation.BlockRegistry,
    job: SourceMapJob,
    source_map: root.instrumentation.SourceMap?,
) -> void throws never {
    {
        let instrumented = _instrument_script(job.script.source_id, job.script.text, source_map);
        blocks.register(instrumented.blocks);
        _fulfill_request(
            connection,
            session_id,
            job.event,
            instrumented.text,
            job.script.etag,
        );
    } catch (e) {
        InstrumentationError => _continue_after_failure(connection, session_id, job.event, e),
    };
}

function _decode_request_headers(headers_json: baml.json.json) -> map<string, string>
    throws InstrumentationError
{
    match (headers_json) {
        let obj: map<string, baml.json.json> => {
            let out: map<string, string> = {};
            for (let k in obj.keys()) {
                let v = baml.json.to<string>(obj[k]) catch (e) {
                    baml.json.DecodeError => throw InstrumentationError.new(e.message),
                };
                out.set(k, v);
            }
            out
        },
        _ => throw InstrumentationError.new("expected object for request headers"),
    }
}

function _decode_response_body(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    request_id: cdp_protocol.browser_protocol.fetch.RequestId,
) -> string throws InstrumentationError {
    let body_response = connection.send(
        cdp_protocol.browser_protocol.fetch.GetResponseBodyParams {
            request_id: request_id,
        },
        session_id = session_id,
    ) catch (e) {
        cdp.CdpError => throw InstrumentationError.new(`failed getting response body: ${e}`),
    };
    if (!body_response.base64_encoded) {
        return body_response.body;
    }
    let bytes = uint8array.from_base64(body_response.body) catch (e) {
        baml.errors.InvalidArgument => throw InstrumentationError.new(e.message),
    };
    string.from_utf8(bytes) catch (e) {
        baml.errors.InvalidArgument => throw InstrumentationError.new(e.message),
    }
}

function _is_html_document(
    event: cdp_protocol.browser_protocol.fetch.EventRequestPaused,
    body: string,
) -> bool throws never {
    if (event.resource_type != "Document") {
        return false;
    }
    if let headers: cdp_protocol.browser_protocol.fetch.HeaderEntry[] = event.response_headers {
        if let ct: cdp_protocol.browser_protocol.fetch.HeaderEntry = headers.find((h) -> {
            h.name.to_lower_case() == "content-type"
        }) {
            return ct.value.starts_with("text/html");
        }
    }
    !body.trim_start().starts_with("<?xml")
}

function _block_request(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    event: cdp_protocol.browser_protocol.fetch.EventRequestPaused,
    url: baml.url.Url,
) -> void throws never {
    log.info(`blocked navigation to disallowed URL: ${url}`);
    // The browser shows its error page and the test strategy navigates back.
    // If the request can't be failed, we leave it paused rather than let it through.
    connection.send(
        cdp_protocol.browser_protocol.fetch.FailRequestParams {
            request_id: event.request_id,
            error_reason: "BlockedByClient",
        },
        session_id = session_id,
    ) catch (e) {
        cdp.CdpError => {
            log.warn(`failed blocking navigation to ${url}: ${e}`);
        },
    };
}

function _intercept_paused_request(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    frame_id_main: cdp_protocol.browser_protocol.page.FrameId,
    config: root.instrumentation.InstrumentationConfig,
    allow_urls: root.match_pattern.MatchPattern[],
    blocks: root.instrumentation.BlockRegistry,
    origin: baml.url.Url,
    event: cdp_protocol.browser_protocol.fetch.EventRequestPaused,
) -> _ScriptAwaitingMap? throws InstrumentationError {
    let url = baml.url.parse(event.request.url) catch (e) {
        baml.url.Error => throw InstrumentationError.new(`request URL does not parse: ${e}`),
    };
    let is_document = event.resource_type == "Document";
    let interception = interception_of(
        allow_urls,
        url,
        is_document && event.frame_id == frame_id_main,
    );

    // Only documents are paused before they are requested.
    if (event.response_status_code == null && event.response_error_reason == null) {
        if (interception != Interception.Block) {
            _continue_request(connection, session_id, event);
            return null;
        }
        _block_request(connection, session_id, event, url);
        return null;
    }

    if (interception != Interception.Instrument) {
        log.debug(`passing through request to a disallowed URL: ${url}`);
        _continue_request(connection, session_id, event);
        return null;
    }

    // Any non-200 upstream response is forwarded as-is.
    if let status: int = event.response_status_code {
        if (status != 200) {
            _continue_request(connection, session_id, event);
            return null;
        }
    }

    let headers = _decode_request_headers(event.request.headers);
    let body = _decode_response_body(connection, session_id, event.request_id);
    let source_id = blocks.source_id(url, origin);
    let etag = content_etag(headers, body);

    let body_instrumented = if (event.resource_type == "Script") {
        if (!config.instrument_files) {
            log.debug(`skipping script file (disabled): ${event.request.url}`);
            body
        } else if (root.instrumentation.source_mapping_url(body) != null) {
            // Block IDs depend on the map, so wait for the map before instrumenting.
            return _ScriptAwaitingMap {
                url: url,
                source_id: source_id,
                text: body,
                etag: etag,
            };
        } else {
            let instrumented = _instrument_script(source_id, body, null);
            blocks.register(instrumented.blocks);
            instrumented.text
        }
    } else if (_is_html_document(event, body)) {
        if (config.instrument_inline) {
            let instrumented = root.instrumentation
                .instrument_inline_scripts(source_id.as_str(), body) catch (e) {
                    oxc_instrument.ParseError | oxc_instrument.SemanticError =>
                        throw InstrumentationError.new(e.to_string()),
                };
            blocks.register(instrumented.blocks);
            instrumented.text
        } else {
            log.debug("skipping inline scripts (disabled)");
            body
        }
    } else if (is_document) {
        // Non-HTML documents (XML, PDF, etc.) are passed through without instrumentation.
        body
    } else {
        throw InstrumentationError.new(
            `should only intercept script and document resources, but got ${event.resource_type}`,
        );
    };

    _fulfill_request(connection, session_id, event, body_instrumented, etag);
    null
}

/// Enables CDP Fetch interception to instrument JavaScript files and inline scripts,
/// returning a channel that receives a fatal error if the Fetch worker stops abnormally.
function instrument_js_coverage(
    connection: cdp.Connection,
    session_id: cdp_protocol.browser_protocol.target.SessionId,
    frame_id_main: cdp_protocol.browser_protocol.page.FrameId,
    config: root.instrumentation.InstrumentationConfig,
    allow_urls: root.match_pattern.MatchPattern[],
    blocks: root.instrumentation.BlockRegistry,
    origin: baml.url.Url,
) -> baml.sync.Channel<InstrumentationError> throws InstrumentationError {
    // Subscribe before enabling Fetch so no early requestPaused events are missed.
    let events =
        connection.events.subscribe<cdp_protocol.browser_protocol.fetch.EventRequestPaused>();

    let patterns = [
        cdp_protocol.browser_protocol.fetch.RequestPattern {
            request_stage: "Response",
            resource_type: "Script",
        },
        cdp_protocol.browser_protocol.fetch.RequestPattern {
            request_stage: "Request",
            resource_type: "Document",
        },
        cdp_protocol.browser_protocol.fetch.RequestPattern {
            request_stage: "Response",
            resource_type: "Document",
        },
    ];
    connection.send(
        cdp_protocol.browser_protocol.fetch.EnableParams { patterns: patterns },
        session_id = session_id,
    ) catch (e) {
        cdp.CdpError => {
            events.close();
            throw InstrumentationError.new(`failed enabling request interception: ${e}`);
        },
    };

    // A service worker answers requests before Fetch interception sees them, so
    // its scripts would run uninstrumented.
    if (config.instrument_files || config.instrument_inline) {
        connection.send(
            cdp_protocol.browser_protocol.network.SetBypassServiceWorkerParams { bypass: true },
            session_id = session_id,
        ) catch (e) {
            cdp.CdpError => {
                events.close();
                throw InstrumentationError.new(`failed bypassing service workers: ${e}`);
            },
        };
    }

    // Scripts wait for their source maps on a separate task, one at a time,
    // so requests without a map aren't held up.
    let source_map_jobs = baml.sync.Channel.unbounded<SourceMapJob>();
    let resolver = _SourceMapResolver {
        connection: connection,
        session_id: session_id,
        frame_id: frame_id_main,
        allow_urls: [...allow_urls],
        blocks: blocks,
        source_maps: SourceMaps.new<root.instrumentation.SourceMap>(SOURCE_MAPS_BYTES_MAX),
    };
    let _sm_worker = spawn with baml.spawn.Root.new() {
        for (let job in source_map_jobs) {
            resolver.finish(job);
        }
    };

    let error_ch = baml.sync.Channel.bounded<InstrumentationError>(1) catch (e) {
        baml.errors.InvalidArgument => baml.sys.panic(e.message),
    };
    let _supervisor = spawn with baml.spawn.Root.new() {
        defer {
            source_map_jobs.close();
            error_ch.close();
        }
        let failure: string? = {
            while (true) {
                let event = events.next() ?? break;
                let awaiting: _ScriptAwaitingMap? = _intercept_paused_request(
                    connection,
                    session_id,
                    frame_id_main,
                    config,
                    allow_urls,
                    blocks,
                    origin,
                    event,
                ) catch (e) {
                    InstrumentationError => {
                        _continue_after_failure(connection, session_id, event, e);
                        null
                    },
                };
                if let script: _ScriptAwaitingMap = awaiting {
                    let job = SourceMapJob {
                        event: event,
                        script: script,
                    };
                    source_map_jobs.send(job) catch (_) {
                        baml.sync.ChannelClosed => {
                            _finish_script(connection, session_id, blocks, job, null);
                            null
                        },
                    };
                }
            }
            null
        } catch (e) {
            cdp.CdpError => e.to_string(),
            baml.panics.Panic => "worker panicked",
        };
        if let err_msg: string = failure {
            log.error(`Fetch instrumentation worker failed: ${err_msg}`);
            let cleanup_suffix = {
                connection.send(
                    cdp_protocol.browser_protocol.fetch.DisableParams {},
                    session_id = session_id,
                );
                ""
            } catch (e) {
                cdp.CdpError => {
                    log.error(`disabling Fetch after worker failure failed: ${e}`);
                    `; disabling Fetch also failed: ${e}`
                },
            };
            error_ch.try_send(InstrumentationError.new(
                `Fetch instrumentation worker failed: ${err_msg}${cleanup_suffix}`,
            )) catch (_) {
                baml.sync.ChannelFull | baml.sync.ChannelClosed => {},
            };
        }
    };

    error_ch
}

// ============================================================================
// Tests (matching lib/bombadil-browser/src/browser/instrumentation.rs)
// ============================================================================

const _HOSTS_UNDER_TEST: string[] = ["app.test", "api.app.test"];
const _HOSTS_ELSEWHERE: string[] = ["cdn.example", "app.test.example", "myapp.test", "test"];

function _paths_gen() -> hegel_test.Generator<string> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> string {
        tc.draw_silent(hegel_test.strings(0, 6, charset = "ab/.?="))
    })
}

function _http_urls_gen(hosts: string[]) -> hegel_test.Generator<baml.url.Url> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> baml.url.Url {
        let scheme = tc.draw_silent(hegel_test.sampled_from(["http", "https"]));
        let host = tc.draw_silent(hegel_test.sampled_from(hosts));
        let port = match (tc.draw_silent(hegel_test.optional(hegel_test.integers(1024, 65535)))) {
            let p: int => `:${p}`,
            null => "",
        };
        let path = tc.draw_silent(_paths_gen());
        baml.url.parse(`${scheme}://${host}${port}/${path}`) catch (_) {
            baml.url.Error => throw hegel_test.Rejected {},
        }
    })
}

function _file_urls_gen(directory: string) -> hegel_test.Generator<baml.url.Url> throws never {
    hegel_test.from_fn((tc: hegel_test.TestCase) -> baml.url.Url {
        let path = tc.draw_silent(_paths_gen());
        baml.url.parse(`file:///${directory}/${path}`) catch (_) {
            baml.url.Error => throw hegel_test.Rejected {},
        }
    })
}

function _allow_urls_gen() -> hegel_test.Generator<root.match_pattern.MatchPattern[]> throws never {
    hegel_test.from_fn(
        (tc: hegel_test.TestCase) -> root.match_pattern.MatchPattern[] {
            let raw_gen = hegel_test.sampled_from([
                "*://app.test/*",
                "https://*.app.test/*",
                "http://api.app.test:*/a*",
                "file:///app/*",
            ]);
            let patterns: root.match_pattern.MatchPattern[] = tc
                .draw_silent(hegel_test.lists(raw_gen, 0, 3))
                .map((raw) -> {
                    root.match_pattern.MatchPattern.parse(raw) catch (e) {
                        root.match_pattern.MatchPatternError => baml.sys.panic(e.message),
                    }
                });
            for (
                let origin in tc.draw_silent(
                    hegel_test.lists(_http_urls_gen(_HOSTS_UNDER_TEST), 0, 2),
                )
            ) {
                let pat = root.match_pattern.MatchPattern.from_origin(origin) catch (e) {
                    root.match_pattern.MatchPatternError => baml.sys.panic(e.message),
                };
                patterns.push(pat);
            }
            patterns
        },
    )
}

testset "browser_instrumentation" {
    test "test_source_maps_keep_the_last_map_and_fit_the_others" {
        hegel_test.hegel(
            (tc) -> {
                let bytes_max = tc.draw(hegel_test.integers(0, 100000000));
                let source_maps = SourceMaps.new<int>(bytes_max);
                let puts = tc.draw(hegel_test.integers(0, 20));
                let m = 0;
                while (m < puts) {
                    let script = tc.draw(hegel_test.sampled_from(["/a.js", "/b.js", "/c.js"]));
                    let etag = tc.draw(hegel_test.sampled_from(["1", "2"]));
                    let bytes = tc.draw(hegel_test.integers(0, 100000000));
                    let source_id = root.instrumentation.SourceId.new(script);
                    source_maps.put(source_id, etag, m, bytes);

                    assert.equal(source_maps.get(source_id, etag), m);
                    let other = if (etag == "1") { "2" } else { "1" };
                    assert.equal(source_maps.get(source_id, other), null);
                    let total = 0;
                    for (let cached in source_maps.maps.values()) {
                        total += cached.bytes;
                    }
                    assert.equal(source_maps.bytes, total);
                    assert.is_true(total <= bytes_max || source_maps.maps.length() == 1);
                    m += 1;
                }
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "test_url_under_test_is_instrumented_wherever_it_loads" {
        hegel_test.hegel(
            (tc) -> {
                let url = if (tc.draw(hegel_test.booleans())) {
                    tc.draw(_http_urls_gen(_HOSTS_UNDER_TEST))
                } else {
                    tc.draw(_file_urls_gen("app"))
                };
                let patterns = tc.draw(_allow_urls_gen());
                let origin_pat = root.match_pattern.MatchPattern.from_origin(url) catch (e) {
                    root.match_pattern.MatchPatternError => baml.sys.panic(e.message),
                };
                let index = tc.draw(hegel_test.integers(0, patterns.length()));
                let combined = [
                    ...patterns.slice(0, index),
                    origin_pat,
                    ...patterns.slice(index, patterns.length()),
                ];
                let is_document_main = tc.draw(hegel_test.booleans());
                assert.equal(
                    interception_of(combined, url, is_document_main),
                    Interception.Instrument,
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "test_http_url_elsewhere_is_blocked_in_the_main_frame_only" {
        hegel_test.hegel(
            (tc) -> {
                let url = tc.draw(_http_urls_gen(_HOSTS_ELSEWHERE));
                let patterns = tc.draw(_allow_urls_gen());
                assert.equal(interception_of(patterns, url, true), Interception.Block);
                assert.equal(
                    interception_of(patterns, url, false),
                    Interception.PassThrough,
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "test_file_elsewhere_is_blocked_in_the_main_frame_only" {
        hegel_test.hegel(
            (tc) -> {
                let url = tc.draw(_file_urls_gen("elsewhere"));
                let patterns = tc.draw(_allow_urls_gen());
                assert.equal(interception_of(patterns, url, true), Interception.Block);
                assert.equal(
                    interception_of(patterns, url, false),
                    Interception.Instrument,
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "test_url_no_pattern_describes_is_never_blocked" {
        hegel_test.hegel(
            (tc) -> {
                let raw = tc.draw(hegel_test.sampled_from([
                    "blob:https://cdn.example/0b5e",
                    "data:text/javascript,1",
                    "about:srcdoc",
                    "chrome-error://chromewebdata/",
                ]));
                let url = baml.url.parse(raw) catch (e) {
                    baml.url.Error => baml.sys.panic(e.to_string()),
                };
                let patterns = tc.draw(_allow_urls_gen());
                let is_document_main = tc.draw(hegel_test.booleans());
                assert.equal(
                    interception_of(patterns, url, is_document_main),
                    Interception.Instrument,
                );
            },
            cases = 40,
        );
        assert.is_true(true)
    }

    test "instrument_js_coverage_instruments_script_and_blocks_disallowed_main_doc" {
        let fulfilled = baml.sync.Channel.unbounded<(string, string)>();
        let server = root._TestWsServer.start((ws) -> {
            let empty_res: map<string, baml.json.json> = {};
            while (true) {
                let raw: string? = ws.next_text() catch (_) {
                    baml.errors.Io => null,
                };
                let text = raw ?? break;
                let msg = baml.json.parse(text) catch (_) {
                    baml.json.ParseError => break,
                };
                let obj = match (msg) {
                    let m: map<string, baml.json.json> => m,
                    _ => break,
                };
                let method = match (obj.get("method")) {
                    let s: string => s,
                    _ => "",
                };
                let id = obj.get("id");
                if (id != null) {
                    let reply: baml.json.json = match (method) {
                        "Fetch.getResponseBody" => ({
                            "id": id,
                            "result": {
                                "body": "function pick(a, b) { if (a > b) { return a; } else { return b; } }",
                                "base64Encoded": false,
                            },
                        }),
                        _ => ({ "id": id, "result": empty_res }),
                    };
                    ws.send_json(reply) catch (_) {
                        baml.errors.Io => break,
                    };
                }
                if (method == "Network.setBypassServiceWorker") {
                    ws.send_json({
                        "method": "Fetch.requestPaused",
                        "params": {
                            "requestId": "req-1",
                            "request": {
                                "url": "https://app.test/main.js",
                                "method": "GET",
                                "headers": {},
                                "initialPriority": "High",
                                "referrerPolicy": "no-referrer",
                            },
                            "frameId": "main-frame",
                            "resourceType": "Script",
                            "responseStatusCode": 200,
                            "responseHeaders": [
                                { "name": "Content-Type", "value": "application/javascript" },
                                { "name": "Content-Length", "value": "36" },
                            ],
                        },
                    }) catch (_) {
                        baml.errors.Io => break,
                    };
                    ws.send_json({
                        "method": "Fetch.requestPaused",
                        "params": {
                            "requestId": "req-2",
                            "request": {
                                "url": "https://evil.example/phish",
                                "method": "GET",
                                "headers": {},
                                "initialPriority": "VeryHigh",
                                "referrerPolicy": "no-referrer",
                            },
                            "frameId": "main-frame",
                            "resourceType": "Document",
                        },
                    }) catch (_) {
                        baml.errors.Io => break,
                    };
                }
                if (method == "Fetch.fulfillRequest") {
                    let params = match (obj.get("params")) {
                        let pm: map<string, baml.json.json> => pm,
                        _ => empty_res,
                    };
                    let body_b64 = match (params.get("body")) {
                        let s: string => s,
                        _ => "",
                    };
                    fulfilled.send((method, body_b64)) catch (_) {
                        baml.sync.ChannelClosed => {},
                    };
                }
                if (method == "Fetch.failRequest") {
                    fulfilled.send((method, "blocked")) catch (_) {
                        baml.sync.ChannelClosed => {},
                    };
                    break;
                }
            }
        });
        defer {
            server.stop();
        }

        let conn = cdp.Connection.connect(server.url);
        defer {
            conn.close();
        }
        let origin = baml.url.parse("https://app.test/");
        let blocks = root.instrumentation.BlockRegistry.default();
        let allow = [root.match_pattern.MatchPattern.from_origin(origin)];
        let _err_ch = instrument_js_coverage(
            conn,
            "page-session",
            "main-frame",
            root.instrumentation.InstrumentationConfig.all(),
            allow,
            blocks,
            origin,
        );

        let first = fulfilled.recv_timeout(baml.time.Duration.from_seconds(3n));
        let second = fulfilled.recv_timeout(baml.time.Duration.from_seconds(3n));
        assert.equal(first.0, "Fetch.fulfillRequest");
        let decoded = string.from_utf8(uint8array.from_base64(first.1));
        assert.contains(decoded, root.instrumentation.NAMESPACE);
        assert.equal(second, ("Fetch.failRequest", "blocked"));
        assert.is_true(blocks.blocks().length() > 0)
    }
}
