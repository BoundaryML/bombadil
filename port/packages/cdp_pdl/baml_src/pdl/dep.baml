/// Types known to cause circular dependency issues across CDP domains.
const CIRCULAR_DEPS: map<string, bool> = {
    "browser.browsercontextid": true,
    "dom.backendnodeid": true,
    "dom.backendnode": true,
    "dom.nodeid": true,
    "dom.node": true,
    "dom.nodetype": true,
    "dom.pseudotype": true,
    "dom.rgba": true,
    "dom.shadowroottype": true,
    "network.loaderid": true,
    "network.monotonictime": true,
    "network.timesinceepoch": true,
    "page.frameid": true,
    "page.frame": true,
};

/// Returns whether a `<domain>.<type>` pair causes circular dependency issues.
function is_circular_dep(dty: string, ty_str: string) -> bool {
    let key = `${dty.to_lower_case()}.${ty_str.to_lower_case()}`;
    CIRCULAR_DEPS.has(key)
}
