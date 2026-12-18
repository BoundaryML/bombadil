// Generated Chrome DevTools Protocol event union and decoder. Do not edit.

/// Fallback payload for unrecognized or custom CDP events.
class CdpEventOther {
    raw: baml.json.json,
}

/// Union of all generated CDP protocol events plus `CdpEventOther`.
type CdpEvent = root.js_protocol.debugger.EventPaused
    | root.js_protocol.debugger.EventResumed
    | root.js_protocol.debugger.EventScriptFailedToParse
    | root.js_protocol.debugger.EventScriptParsed
    | root.js_protocol.runtime.EventBindingCalled
    | root.js_protocol.runtime.EventConsoleApiCalled
    | root.js_protocol.runtime.EventExceptionRevoked
    | root.js_protocol.runtime.EventExceptionThrown
    | root.js_protocol.runtime.EventExecutionContextCreated
    | root.js_protocol.runtime.EventExecutionContextDestroyed
    | root.js_protocol.runtime.EventExecutionContextsCleared
    | root.js_protocol.runtime.EventInspectRequested
    | root.browser_protocol.browser.EventDownloadWillBegin
    | root.browser_protocol.browser.EventDownloadProgress
    | root.browser_protocol.css.EventFontsUpdated
    | root.browser_protocol.css.EventMediaQueryResultChanged
    | root.browser_protocol.css.EventStyleSheetAdded
    | root.browser_protocol.css.EventStyleSheetChanged
    | root.browser_protocol.css.EventStyleSheetRemoved
    | root.browser_protocol.css.EventComputedStyleUpdated
    | root.browser_protocol.dom.EventAttributeModified
    | root.browser_protocol.dom.EventAdoptedStyleSheetsModified
    | root.browser_protocol.dom.EventAttributeRemoved
    | root.browser_protocol.dom.EventCharacterDataModified
    | root.browser_protocol.dom.EventChildNodeCountUpdated
    | root.browser_protocol.dom.EventChildNodeInserted
    | root.browser_protocol.dom.EventChildNodeRemoved
    | root.browser_protocol.dom.EventDistributedNodesUpdated
    | root.browser_protocol.dom.EventDocumentUpdated
    | root.browser_protocol.dom.EventInlineStyleInvalidated
    | root.browser_protocol.dom.EventPseudoElementAdded
    | root.browser_protocol.dom.EventTopLayerElementsUpdated
    | root.browser_protocol.dom.EventScrollableFlagUpdated
    | root.browser_protocol.dom.EventAdRelatedStateUpdated
    | root.browser_protocol.dom.EventAffectedByStartingStylesFlagUpdated
    | root.browser_protocol.dom.EventPseudoElementRemoved
    | root.browser_protocol.dom.EventSetChildNodes
    | root.browser_protocol.dom.EventShadowRootPopped
    | root.browser_protocol.dom.EventShadowRootPushed
    | root.browser_protocol.emulation.EventVirtualTimeBudgetExpired
    | root.browser_protocol.emulation.EventScreenOrientationLockChanged
    | root.browser_protocol.fetch.EventRequestPaused
    | root.browser_protocol.fetch.EventAuthRequired
    | root.browser_protocol.input.EventDragIntercepted
    | root.browser_protocol.network.EventDataReceived
    | root.browser_protocol.network.EventEventSourceMessageReceived
    | root.browser_protocol.network.EventLoadingFailed
    | root.browser_protocol.network.EventLoadingFinished
    | root.browser_protocol.network.EventRequestServedFromCache
    | root.browser_protocol.network.EventRequestWillBeSent
    | root.browser_protocol.network.EventResourceChangedPriority
    | root.browser_protocol.network.EventSignedExchangeReceived
    | root.browser_protocol.network.EventResponseReceived
    | root.browser_protocol.network.EventWebSocketClosed
    | root.browser_protocol.network.EventWebSocketCreated
    | root.browser_protocol.network.EventWebSocketFrameError
    | root.browser_protocol.network.EventWebSocketFrameReceived
    | root.browser_protocol.network.EventWebSocketFrameSent
    | root.browser_protocol.network.EventWebSocketHandshakeResponseReceived
    | root.browser_protocol.network.EventWebSocketWillSendHandshakeRequest
    | root.browser_protocol.network.EventWebTransportCreated
    | root.browser_protocol.network.EventWebTransportConnectionEstablished
    | root.browser_protocol.network.EventWebTransportClosed
    | root.browser_protocol.network.EventDirectTcpSocketCreated
    | root.browser_protocol.network.EventDirectTcpSocketOpened
    | root.browser_protocol.network.EventDirectTcpSocketAborted
    | root.browser_protocol.network.EventDirectTcpSocketClosed
    | root.browser_protocol.network.EventDirectTcpSocketChunkSent
    | root.browser_protocol.network.EventDirectTcpSocketChunkReceived
    | root.browser_protocol.network.EventDirectUdpSocketJoinedMulticastGroup
    | root.browser_protocol.network.EventDirectUdpSocketLeftMulticastGroup
    | root.browser_protocol.network.EventDirectUdpSocketCreated
    | root.browser_protocol.network.EventDirectUdpSocketOpened
    | root.browser_protocol.network.EventDirectUdpSocketAborted
    | root.browser_protocol.network.EventDirectUdpSocketClosed
    | root.browser_protocol.network.EventDirectUdpSocketChunkSent
    | root.browser_protocol.network.EventDirectUdpSocketChunkReceived
    | root.browser_protocol.network.EventRequestWillBeSentExtraInfo
    | root.browser_protocol.network.EventResponseReceivedExtraInfo
    | root.browser_protocol.network.EventResponseReceivedEarlyHints
    | root.browser_protocol.network.EventTrustTokenOperationDone
    | root.browser_protocol.network.EventPolicyUpdated
    | root.browser_protocol.network.EventReportingApiReportAdded
    | root.browser_protocol.network.EventReportingApiReportUpdated
    | root.browser_protocol.network.EventReportingApiEndpointsChangedForOrigin
    | root.browser_protocol.network.EventDeviceBoundSessionsAdded
    | root.browser_protocol.network.EventDeviceBoundSessionEventOccurred
    | root.browser_protocol.page.EventDomContentEventFired
    | root.browser_protocol.page.EventFileChooserOpened
    | root.browser_protocol.page.EventFrameAttached
    | root.browser_protocol.page.EventFrameDetached
    | root.browser_protocol.page.EventFrameSubtreeWillBeDetached
    | root.browser_protocol.page.EventFrameNavigated
    | root.browser_protocol.page.EventDocumentOpened
    | root.browser_protocol.page.EventFrameResized
    | root.browser_protocol.page.EventFrameStartedNavigating
    | root.browser_protocol.page.EventFrameRequestedNavigation
    | root.browser_protocol.page.EventFrameStartedLoading
    | root.browser_protocol.page.EventFrameStoppedLoading
    | root.browser_protocol.page.EventInterstitialHidden
    | root.browser_protocol.page.EventInterstitialShown
    | root.browser_protocol.page.EventJavascriptDialogClosed
    | root.browser_protocol.page.EventJavascriptDialogOpening
    | root.browser_protocol.page.EventLifecycleEvent
    | root.browser_protocol.page.EventBackForwardCacheNotUsed
    | root.browser_protocol.page.EventLoadEventFired
    | root.browser_protocol.page.EventNavigatedWithinDocument
    | root.browser_protocol.page.EventScreencastFrame
    | root.browser_protocol.page.EventScreencastVisibilityChanged
    | root.browser_protocol.page.EventWindowOpen
    | root.browser_protocol.page.EventCompilationCacheProduced
    | root.browser_protocol.performance.EventMetrics
    | root.browser_protocol.security.EventVisibleSecurityStateChanged
    | root.browser_protocol.target.EventAttachedToTarget
    | root.browser_protocol.target.EventDetachedFromTarget
    | root.browser_protocol.target.EventReceivedMessageFromTarget
    | root.browser_protocol.target.EventTargetCreated
    | root.browser_protocol.target.EventTargetDestroyed
    | root.browser_protocol.target.EventTargetCrashed
    | root.browser_protocol.target.EventTargetInfoChanged
    | CdpEventOther;

/// Decode a raw CDP event `params` payload into a typed `CdpEvent` by its `method` identifier.
function decode_cdp_event(method: cdp_types.MethodId, params: baml.json.json) -> CdpEvent
    throws baml.json.DecodeError
{
    match (method) {
        "Debugger.paused" => baml.json.to<root.js_protocol.debugger.EventPaused>(params),
        "Debugger.resumed" => baml.json.to<root.js_protocol.debugger.EventResumed>(params),
        "Debugger.scriptFailedToParse" =>
            baml.json.to<root.js_protocol.debugger.EventScriptFailedToParse>(params),
        "Debugger.scriptParsed" =>
            baml.json.to<root.js_protocol.debugger.EventScriptParsed>(params),
        "Runtime.bindingCalled" =>
            baml.json.to<root.js_protocol.runtime.EventBindingCalled>(params),
        "Runtime.consoleAPICalled" =>
            baml.json.to<root.js_protocol.runtime.EventConsoleApiCalled>(params),
        "Runtime.exceptionRevoked" =>
            baml.json.to<root.js_protocol.runtime.EventExceptionRevoked>(params),
        "Runtime.exceptionThrown" =>
            baml.json.to<root.js_protocol.runtime.EventExceptionThrown>(params),
        "Runtime.executionContextCreated" =>
            baml.json.to<root.js_protocol.runtime.EventExecutionContextCreated>(params),
        "Runtime.executionContextDestroyed" =>
            baml.json.to<root.js_protocol.runtime.EventExecutionContextDestroyed>(params),
        "Runtime.executionContextsCleared" =>
            baml.json.to<root.js_protocol.runtime.EventExecutionContextsCleared>(params),
        "Runtime.inspectRequested" =>
            baml.json.to<root.js_protocol.runtime.EventInspectRequested>(params),
        "Browser.downloadWillBegin" =>
            baml.json.to<root.browser_protocol.browser.EventDownloadWillBegin>(params),
        "Browser.downloadProgress" =>
            baml.json.to<root.browser_protocol.browser.EventDownloadProgress>(params),
        "CSS.fontsUpdated" => baml.json.to<root.browser_protocol.css.EventFontsUpdated>(params),
        "CSS.mediaQueryResultChanged" =>
            baml.json.to<root.browser_protocol.css.EventMediaQueryResultChanged>(params),
        "CSS.styleSheetAdded" =>
            baml.json.to<root.browser_protocol.css.EventStyleSheetAdded>(params),
        "CSS.styleSheetChanged" =>
            baml.json.to<root.browser_protocol.css.EventStyleSheetChanged>(params),
        "CSS.styleSheetRemoved" =>
            baml.json.to<root.browser_protocol.css.EventStyleSheetRemoved>(params),
        "CSS.computedStyleUpdated" =>
            baml.json.to<root.browser_protocol.css.EventComputedStyleUpdated>(params),
        "DOM.attributeModified" =>
            baml.json.to<root.browser_protocol.dom.EventAttributeModified>(params),
        "DOM.adoptedStyleSheetsModified" =>
            baml.json.to<root.browser_protocol.dom.EventAdoptedStyleSheetsModified>(params),
        "DOM.attributeRemoved" =>
            baml.json.to<root.browser_protocol.dom.EventAttributeRemoved>(params),
        "DOM.characterDataModified" =>
            baml.json.to<root.browser_protocol.dom.EventCharacterDataModified>(params),
        "DOM.childNodeCountUpdated" =>
            baml.json.to<root.browser_protocol.dom.EventChildNodeCountUpdated>(params),
        "DOM.childNodeInserted" =>
            baml.json.to<root.browser_protocol.dom.EventChildNodeInserted>(params),
        "DOM.childNodeRemoved" =>
            baml.json.to<root.browser_protocol.dom.EventChildNodeRemoved>(params),
        "DOM.distributedNodesUpdated" =>
            baml.json.to<root.browser_protocol.dom.EventDistributedNodesUpdated>(params),
        "DOM.documentUpdated" =>
            baml.json.to<root.browser_protocol.dom.EventDocumentUpdated>(params),
        "DOM.inlineStyleInvalidated" =>
            baml.json.to<root.browser_protocol.dom.EventInlineStyleInvalidated>(params),
        "DOM.pseudoElementAdded" =>
            baml.json.to<root.browser_protocol.dom.EventPseudoElementAdded>(params),
        "DOM.topLayerElementsUpdated" =>
            baml.json.to<root.browser_protocol.dom.EventTopLayerElementsUpdated>(params),
        "DOM.scrollableFlagUpdated" =>
            baml.json.to<root.browser_protocol.dom.EventScrollableFlagUpdated>(params),
        "DOM.adRelatedStateUpdated" =>
            baml.json.to<root.browser_protocol.dom.EventAdRelatedStateUpdated>(params),
        "DOM.affectedByStartingStylesFlagUpdated" => baml.json
            .to<root.browser_protocol.dom.EventAffectedByStartingStylesFlagUpdated>(params),
        "DOM.pseudoElementRemoved" =>
            baml.json.to<root.browser_protocol.dom.EventPseudoElementRemoved>(params),
        "DOM.setChildNodes" => baml.json.to<root.browser_protocol.dom.EventSetChildNodes>(params),
        "DOM.shadowRootPopped" =>
            baml.json.to<root.browser_protocol.dom.EventShadowRootPopped>(params),
        "DOM.shadowRootPushed" =>
            baml.json.to<root.browser_protocol.dom.EventShadowRootPushed>(params),
        "Emulation.virtualTimeBudgetExpired" =>
            baml.json.to<root.browser_protocol.emulation.EventVirtualTimeBudgetExpired>(params),
        "Emulation.screenOrientationLockChanged" =>
            baml.json.to<root.browser_protocol.emulation.EventScreenOrientationLockChanged>(params),
        "Fetch.requestPaused" =>
            baml.json.to<root.browser_protocol.fetch.EventRequestPaused>(params),
        "Fetch.authRequired" => baml.json.to<root.browser_protocol.fetch.EventAuthRequired>(params),
        "Input.dragIntercepted" =>
            baml.json.to<root.browser_protocol.input.EventDragIntercepted>(params),
        "Network.dataReceived" =>
            baml.json.to<root.browser_protocol.network.EventDataReceived>(params),
        "Network.eventSourceMessageReceived" =>
            baml.json.to<root.browser_protocol.network.EventEventSourceMessageReceived>(params),
        "Network.loadingFailed" =>
            baml.json.to<root.browser_protocol.network.EventLoadingFailed>(params),
        "Network.loadingFinished" =>
            baml.json.to<root.browser_protocol.network.EventLoadingFinished>(params),
        "Network.requestServedFromCache" =>
            baml.json.to<root.browser_protocol.network.EventRequestServedFromCache>(params),
        "Network.requestWillBeSent" =>
            baml.json.to<root.browser_protocol.network.EventRequestWillBeSent>(params),
        "Network.resourceChangedPriority" =>
            baml.json.to<root.browser_protocol.network.EventResourceChangedPriority>(params),
        "Network.signedExchangeReceived" =>
            baml.json.to<root.browser_protocol.network.EventSignedExchangeReceived>(params),
        "Network.responseReceived" =>
            baml.json.to<root.browser_protocol.network.EventResponseReceived>(params),
        "Network.webSocketClosed" =>
            baml.json.to<root.browser_protocol.network.EventWebSocketClosed>(params),
        "Network.webSocketCreated" =>
            baml.json.to<root.browser_protocol.network.EventWebSocketCreated>(params),
        "Network.webSocketFrameError" =>
            baml.json.to<root.browser_protocol.network.EventWebSocketFrameError>(params),
        "Network.webSocketFrameReceived" =>
            baml.json.to<root.browser_protocol.network.EventWebSocketFrameReceived>(params),
        "Network.webSocketFrameSent" =>
            baml.json.to<root.browser_protocol.network.EventWebSocketFrameSent>(params),
        "Network.webSocketHandshakeResponseReceived" => baml.json
            .to<root.browser_protocol.network.EventWebSocketHandshakeResponseReceived>(params),
        "Network.webSocketWillSendHandshakeRequest" => baml.json
            .to<root.browser_protocol.network.EventWebSocketWillSendHandshakeRequest>(params),
        "Network.webTransportCreated" =>
            baml.json.to<root.browser_protocol.network.EventWebTransportCreated>(params),
        "Network.webTransportConnectionEstablished" => baml.json
            .to<root.browser_protocol.network.EventWebTransportConnectionEstablished>(params),
        "Network.webTransportClosed" =>
            baml.json.to<root.browser_protocol.network.EventWebTransportClosed>(params),
        "Network.directTCPSocketCreated" =>
            baml.json.to<root.browser_protocol.network.EventDirectTcpSocketCreated>(params),
        "Network.directTCPSocketOpened" =>
            baml.json.to<root.browser_protocol.network.EventDirectTcpSocketOpened>(params),
        "Network.directTCPSocketAborted" =>
            baml.json.to<root.browser_protocol.network.EventDirectTcpSocketAborted>(params),
        "Network.directTCPSocketClosed" =>
            baml.json.to<root.browser_protocol.network.EventDirectTcpSocketClosed>(params),
        "Network.directTCPSocketChunkSent" =>
            baml.json.to<root.browser_protocol.network.EventDirectTcpSocketChunkSent>(params),
        "Network.directTCPSocketChunkReceived" =>
            baml.json.to<root.browser_protocol.network.EventDirectTcpSocketChunkReceived>(params),
        "Network.directUDPSocketJoinedMulticastGroup" => baml.json
            .to<root.browser_protocol.network.EventDirectUdpSocketJoinedMulticastGroup>(params),
        "Network.directUDPSocketLeftMulticastGroup" => baml.json
            .to<root.browser_protocol.network.EventDirectUdpSocketLeftMulticastGroup>(params),
        "Network.directUDPSocketCreated" =>
            baml.json.to<root.browser_protocol.network.EventDirectUdpSocketCreated>(params),
        "Network.directUDPSocketOpened" =>
            baml.json.to<root.browser_protocol.network.EventDirectUdpSocketOpened>(params),
        "Network.directUDPSocketAborted" =>
            baml.json.to<root.browser_protocol.network.EventDirectUdpSocketAborted>(params),
        "Network.directUDPSocketClosed" =>
            baml.json.to<root.browser_protocol.network.EventDirectUdpSocketClosed>(params),
        "Network.directUDPSocketChunkSent" =>
            baml.json.to<root.browser_protocol.network.EventDirectUdpSocketChunkSent>(params),
        "Network.directUDPSocketChunkReceived" =>
            baml.json.to<root.browser_protocol.network.EventDirectUdpSocketChunkReceived>(params),
        "Network.requestWillBeSentExtraInfo" =>
            baml.json.to<root.browser_protocol.network.EventRequestWillBeSentExtraInfo>(params),
        "Network.responseReceivedExtraInfo" =>
            baml.json.to<root.browser_protocol.network.EventResponseReceivedExtraInfo>(params),
        "Network.responseReceivedEarlyHints" =>
            baml.json.to<root.browser_protocol.network.EventResponseReceivedEarlyHints>(params),
        "Network.trustTokenOperationDone" =>
            baml.json.to<root.browser_protocol.network.EventTrustTokenOperationDone>(params),
        "Network.policyUpdated" =>
            baml.json.to<root.browser_protocol.network.EventPolicyUpdated>(params),
        "Network.reportingApiReportAdded" =>
            baml.json.to<root.browser_protocol.network.EventReportingApiReportAdded>(params),
        "Network.reportingApiReportUpdated" =>
            baml.json.to<root.browser_protocol.network.EventReportingApiReportUpdated>(params),
        "Network.reportingApiEndpointsChangedForOrigin" => baml.json
            .to<root.browser_protocol.network.EventReportingApiEndpointsChangedForOrigin>(params),
        "Network.deviceBoundSessionsAdded" =>
            baml.json.to<root.browser_protocol.network.EventDeviceBoundSessionsAdded>(params),
        "Network.deviceBoundSessionEventOccurred" => baml.json
            .to<root.browser_protocol.network.EventDeviceBoundSessionEventOccurred>(params),
        "Page.domContentEventFired" =>
            baml.json.to<root.browser_protocol.page.EventDomContentEventFired>(params),
        "Page.fileChooserOpened" =>
            baml.json.to<root.browser_protocol.page.EventFileChooserOpened>(params),
        "Page.frameAttached" => baml.json.to<root.browser_protocol.page.EventFrameAttached>(params),
        "Page.frameDetached" => baml.json.to<root.browser_protocol.page.EventFrameDetached>(params),
        "Page.frameSubtreeWillBeDetached" =>
            baml.json.to<root.browser_protocol.page.EventFrameSubtreeWillBeDetached>(params),
        "Page.frameNavigated" =>
            baml.json.to<root.browser_protocol.page.EventFrameNavigated>(params),
        "Page.documentOpened" =>
            baml.json.to<root.browser_protocol.page.EventDocumentOpened>(params),
        "Page.frameResized" => baml.json.to<root.browser_protocol.page.EventFrameResized>(params),
        "Page.frameStartedNavigating" =>
            baml.json.to<root.browser_protocol.page.EventFrameStartedNavigating>(params),
        "Page.frameRequestedNavigation" =>
            baml.json.to<root.browser_protocol.page.EventFrameRequestedNavigation>(params),
        "Page.frameStartedLoading" =>
            baml.json.to<root.browser_protocol.page.EventFrameStartedLoading>(params),
        "Page.frameStoppedLoading" =>
            baml.json.to<root.browser_protocol.page.EventFrameStoppedLoading>(params),
        "Page.interstitialHidden" =>
            baml.json.to<root.browser_protocol.page.EventInterstitialHidden>(params),
        "Page.interstitialShown" =>
            baml.json.to<root.browser_protocol.page.EventInterstitialShown>(params),
        "Page.javascriptDialogClosed" =>
            baml.json.to<root.browser_protocol.page.EventJavascriptDialogClosed>(params),
        "Page.javascriptDialogOpening" =>
            baml.json.to<root.browser_protocol.page.EventJavascriptDialogOpening>(params),
        "Page.lifecycleEvent" =>
            baml.json.to<root.browser_protocol.page.EventLifecycleEvent>(params),
        "Page.backForwardCacheNotUsed" =>
            baml.json.to<root.browser_protocol.page.EventBackForwardCacheNotUsed>(params),
        "Page.loadEventFired" =>
            baml.json.to<root.browser_protocol.page.EventLoadEventFired>(params),
        "Page.navigatedWithinDocument" =>
            baml.json.to<root.browser_protocol.page.EventNavigatedWithinDocument>(params),
        "Page.screencastFrame" =>
            baml.json.to<root.browser_protocol.page.EventScreencastFrame>(params),
        "Page.screencastVisibilityChanged" =>
            baml.json.to<root.browser_protocol.page.EventScreencastVisibilityChanged>(params),
        "Page.windowOpen" => baml.json.to<root.browser_protocol.page.EventWindowOpen>(params),
        "Page.compilationCacheProduced" =>
            baml.json.to<root.browser_protocol.page.EventCompilationCacheProduced>(params),
        "Performance.metrics" =>
            baml.json.to<root.browser_protocol.performance.EventMetrics>(params),
        "Security.visibleSecurityStateChanged" =>
            baml.json.to<root.browser_protocol.security.EventVisibleSecurityStateChanged>(params),
        "Target.attachedToTarget" =>
            baml.json.to<root.browser_protocol.target.EventAttachedToTarget>(params),
        "Target.detachedFromTarget" =>
            baml.json.to<root.browser_protocol.target.EventDetachedFromTarget>(params),
        "Target.receivedMessageFromTarget" =>
            baml.json.to<root.browser_protocol.target.EventReceivedMessageFromTarget>(params),
        "Target.targetCreated" =>
            baml.json.to<root.browser_protocol.target.EventTargetCreated>(params),
        "Target.targetDestroyed" =>
            baml.json.to<root.browser_protocol.target.EventTargetDestroyed>(params),
        "Target.targetCrashed" =>
            baml.json.to<root.browser_protocol.target.EventTargetCrashed>(params),
        "Target.targetInfoChanged" =>
            baml.json.to<root.browser_protocol.target.EventTargetInfoChanged>(params),
        _ => CdpEventOther { raw: params },
    }
}

/// Serialize a `CdpEvent` back to its raw JSON payload.
function cdp_event_to_json(ev: CdpEvent) -> baml.json.json throws baml.json.SerializationError {
    match (ev) {
        let other: CdpEventOther => other.raw,
        _ => baml.json.from(ev),
    }
}

function _cdp_event_identifier(ev: CdpEvent, fallback: cdp_types.MethodId) -> cdp_types.MethodId {
    match (ev) {
        let inner: root.js_protocol.debugger.EventPaused => inner.identifier(),
        let inner: root.js_protocol.debugger.EventResumed => inner.identifier(),
        let inner: root.js_protocol.debugger.EventScriptFailedToParse => inner.identifier(),
        let inner: root.js_protocol.debugger.EventScriptParsed => inner.identifier(),
        let inner: root.js_protocol.runtime.EventBindingCalled => inner.identifier(),
        let inner: root.js_protocol.runtime.EventConsoleApiCalled => inner.identifier(),
        let inner: root.js_protocol.runtime.EventExceptionRevoked => inner.identifier(),
        let inner: root.js_protocol.runtime.EventExceptionThrown => inner.identifier(),
        let inner: root.js_protocol.runtime.EventExecutionContextCreated => inner.identifier(),
        let inner: root.js_protocol.runtime.EventExecutionContextDestroyed => inner.identifier(),
        let inner: root.js_protocol.runtime.EventExecutionContextsCleared => inner.identifier(),
        let inner: root.js_protocol.runtime.EventInspectRequested => inner.identifier(),
        let inner: root.browser_protocol.browser.EventDownloadWillBegin => inner.identifier(),
        let inner: root.browser_protocol.browser.EventDownloadProgress => inner.identifier(),
        let inner: root.browser_protocol.css.EventFontsUpdated => inner.identifier(),
        let inner: root.browser_protocol.css.EventMediaQueryResultChanged => inner.identifier(),
        let inner: root.browser_protocol.css.EventStyleSheetAdded => inner.identifier(),
        let inner: root.browser_protocol.css.EventStyleSheetChanged => inner.identifier(),
        let inner: root.browser_protocol.css.EventStyleSheetRemoved => inner.identifier(),
        let inner: root.browser_protocol.css.EventComputedStyleUpdated => inner.identifier(),
        let inner: root.browser_protocol.dom.EventAttributeModified => inner.identifier(),
        let inner: root.browser_protocol.dom.EventAdoptedStyleSheetsModified => inner.identifier(),
        let inner: root.browser_protocol.dom.EventAttributeRemoved => inner.identifier(),
        let inner: root.browser_protocol.dom.EventCharacterDataModified => inner.identifier(),
        let inner: root.browser_protocol.dom.EventChildNodeCountUpdated => inner.identifier(),
        let inner: root.browser_protocol.dom.EventChildNodeInserted => inner.identifier(),
        let inner: root.browser_protocol.dom.EventChildNodeRemoved => inner.identifier(),
        let inner: root.browser_protocol.dom.EventDistributedNodesUpdated => inner.identifier(),
        let inner: root.browser_protocol.dom.EventDocumentUpdated => inner.identifier(),
        let inner: root.browser_protocol.dom.EventInlineStyleInvalidated => inner.identifier(),
        let inner: root.browser_protocol.dom.EventPseudoElementAdded => inner.identifier(),
        let inner: root.browser_protocol.dom.EventTopLayerElementsUpdated => inner.identifier(),
        let inner: root.browser_protocol.dom.EventScrollableFlagUpdated => inner.identifier(),
        let inner: root.browser_protocol.dom.EventAdRelatedStateUpdated => inner.identifier(),
        let inner: root.browser_protocol.dom.EventAffectedByStartingStylesFlagUpdated =>
            inner.identifier(),
        let inner: root.browser_protocol.dom.EventPseudoElementRemoved => inner.identifier(),
        let inner: root.browser_protocol.dom.EventSetChildNodes => inner.identifier(),
        let inner: root.browser_protocol.dom.EventShadowRootPopped => inner.identifier(),
        let inner: root.browser_protocol.dom.EventShadowRootPushed => inner.identifier(),
        let inner: root.browser_protocol.emulation.EventVirtualTimeBudgetExpired =>
            inner.identifier(),
        let inner: root.browser_protocol.emulation.EventScreenOrientationLockChanged =>
            inner.identifier(),
        let inner: root.browser_protocol.fetch.EventRequestPaused => inner.identifier(),
        let inner: root.browser_protocol.fetch.EventAuthRequired => inner.identifier(),
        let inner: root.browser_protocol.input.EventDragIntercepted => inner.identifier(),
        let inner: root.browser_protocol.network.EventDataReceived => inner.identifier(),
        let inner: root.browser_protocol.network.EventEventSourceMessageReceived =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventLoadingFailed => inner.identifier(),
        let inner: root.browser_protocol.network.EventLoadingFinished => inner.identifier(),
        let inner: root.browser_protocol.network.EventRequestServedFromCache => inner.identifier(),
        let inner: root.browser_protocol.network.EventRequestWillBeSent => inner.identifier(),
        let inner: root.browser_protocol.network.EventResourceChangedPriority => inner.identifier(),
        let inner: root.browser_protocol.network.EventSignedExchangeReceived => inner.identifier(),
        let inner: root.browser_protocol.network.EventResponseReceived => inner.identifier(),
        let inner: root.browser_protocol.network.EventWebSocketClosed => inner.identifier(),
        let inner: root.browser_protocol.network.EventWebSocketCreated => inner.identifier(),
        let inner: root.browser_protocol.network.EventWebSocketFrameError => inner.identifier(),
        let inner: root.browser_protocol.network.EventWebSocketFrameReceived => inner.identifier(),
        let inner: root.browser_protocol.network.EventWebSocketFrameSent => inner.identifier(),
        let inner: root.browser_protocol.network.EventWebSocketHandshakeResponseReceived =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventWebSocketWillSendHandshakeRequest =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventWebTransportCreated => inner.identifier(),
        let inner: root.browser_protocol.network.EventWebTransportConnectionEstablished =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventWebTransportClosed => inner.identifier(),
        let inner: root.browser_protocol.network.EventDirectTcpSocketCreated => inner.identifier(),
        let inner: root.browser_protocol.network.EventDirectTcpSocketOpened => inner.identifier(),
        let inner: root.browser_protocol.network.EventDirectTcpSocketAborted => inner.identifier(),
        let inner: root.browser_protocol.network.EventDirectTcpSocketClosed => inner.identifier(),
        let inner: root.browser_protocol.network.EventDirectTcpSocketChunkSent =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventDirectTcpSocketChunkReceived =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventDirectUdpSocketJoinedMulticastGroup =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventDirectUdpSocketLeftMulticastGroup =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventDirectUdpSocketCreated => inner.identifier(),
        let inner: root.browser_protocol.network.EventDirectUdpSocketOpened => inner.identifier(),
        let inner: root.browser_protocol.network.EventDirectUdpSocketAborted => inner.identifier(),
        let inner: root.browser_protocol.network.EventDirectUdpSocketClosed => inner.identifier(),
        let inner: root.browser_protocol.network.EventDirectUdpSocketChunkSent =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventDirectUdpSocketChunkReceived =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventRequestWillBeSentExtraInfo =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventResponseReceivedExtraInfo =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventResponseReceivedEarlyHints =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventTrustTokenOperationDone => inner.identifier(),
        let inner: root.browser_protocol.network.EventPolicyUpdated => inner.identifier(),
        let inner: root.browser_protocol.network.EventReportingApiReportAdded => inner.identifier(),
        let inner: root.browser_protocol.network.EventReportingApiReportUpdated =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventReportingApiEndpointsChangedForOrigin =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventDeviceBoundSessionsAdded =>
            inner.identifier(),
        let inner: root.browser_protocol.network.EventDeviceBoundSessionEventOccurred =>
            inner.identifier(),
        let inner: root.browser_protocol.page.EventDomContentEventFired => inner.identifier(),
        let inner: root.browser_protocol.page.EventFileChooserOpened => inner.identifier(),
        let inner: root.browser_protocol.page.EventFrameAttached => inner.identifier(),
        let inner: root.browser_protocol.page.EventFrameDetached => inner.identifier(),
        let inner: root.browser_protocol.page.EventFrameSubtreeWillBeDetached => inner.identifier(),
        let inner: root.browser_protocol.page.EventFrameNavigated => inner.identifier(),
        let inner: root.browser_protocol.page.EventDocumentOpened => inner.identifier(),
        let inner: root.browser_protocol.page.EventFrameResized => inner.identifier(),
        let inner: root.browser_protocol.page.EventFrameStartedNavigating => inner.identifier(),
        let inner: root.browser_protocol.page.EventFrameRequestedNavigation => inner.identifier(),
        let inner: root.browser_protocol.page.EventFrameStartedLoading => inner.identifier(),
        let inner: root.browser_protocol.page.EventFrameStoppedLoading => inner.identifier(),
        let inner: root.browser_protocol.page.EventInterstitialHidden => inner.identifier(),
        let inner: root.browser_protocol.page.EventInterstitialShown => inner.identifier(),
        let inner: root.browser_protocol.page.EventJavascriptDialogClosed => inner.identifier(),
        let inner: root.browser_protocol.page.EventJavascriptDialogOpening => inner.identifier(),
        let inner: root.browser_protocol.page.EventLifecycleEvent => inner.identifier(),
        let inner: root.browser_protocol.page.EventBackForwardCacheNotUsed => inner.identifier(),
        let inner: root.browser_protocol.page.EventLoadEventFired => inner.identifier(),
        let inner: root.browser_protocol.page.EventNavigatedWithinDocument => inner.identifier(),
        let inner: root.browser_protocol.page.EventScreencastFrame => inner.identifier(),
        let inner: root.browser_protocol.page.EventScreencastVisibilityChanged =>
            inner.identifier(),
        let inner: root.browser_protocol.page.EventWindowOpen => inner.identifier(),
        let inner: root.browser_protocol.page.EventCompilationCacheProduced => inner.identifier(),
        let inner: root.browser_protocol.performance.EventMetrics => inner.identifier(),
        let inner: root.browser_protocol.security.EventVisibleSecurityStateChanged =>
            inner.identifier(),
        let inner: root.browser_protocol.target.EventAttachedToTarget => inner.identifier(),
        let inner: root.browser_protocol.target.EventDetachedFromTarget => inner.identifier(),
        let inner: root.browser_protocol.target.EventReceivedMessageFromTarget =>
            inner.identifier(),
        let inner: root.browser_protocol.target.EventTargetCreated => inner.identifier(),
        let inner: root.browser_protocol.target.EventTargetDestroyed => inner.identifier(),
        let inner: root.browser_protocol.target.EventTargetCrashed => inner.identifier(),
        let inner: root.browser_protocol.target.EventTargetInfoChanged => inner.identifier(),
        CdpEventOther => fallback,
    }
}

/// A typed Chrome DevTools Protocol event message received from the browser.
class CdpEventMessage {
    /// Name of the CDP event method (e.g. `"Page.loadEventFired"`).
    method: cdp_types.MethodId,
    /// Optional CDP session identifier.
    session_id: string?,
    /// Typed event payload.
    params: CdpEvent,

    /// Convert this typed event message into an untyped `cdp_types.CdpJsonEventMessage`.
    function to_json_event_message(self) -> cdp_types.CdpJsonEventMessage
        throws baml.json.SerializationError
    {
        cdp_types.CdpJsonEventMessage {
            method: self.identifier(),
            session_id: self.session_id,
            params: cdp_event_to_json(self.params),
        }
    }

    implements cdp_types.Method {
        function identifier(self) -> cdp_types.MethodId {
            _cdp_event_identifier(self.params, self.method)
        }
    }

    implements cdp_types.EventMessage {
        function session_id(self) -> string? {
            self.session_id
        }
    }

    implements baml.ToJson {
        function to_json(self) -> baml.json.json throws baml.json.SerializationError {
            let obj: map<string, baml.json.json> = {
                "method": self.method,
                "params": cdp_event_to_json(self.params),
            };
            if let sid: string = self.session_id {
                obj.set("sessionId", sid);
            }
            obj
        }
    }

    implements baml.FromJson {
        function from_json(j: baml.json.json) -> Self throws baml.json.DecodeError {
            let obj = match (j) {
                let m: map<string, baml.json.json> => m,
                _ => throw baml.json.DecodeError {
                    message: "expected JSON object for CdpEventMessage",
                    path: "",
                },
            };
            if (!obj.has("method")) {
                throw baml.json.DecodeError {
                    message: "missing required field 'method' for CdpEventMessage",
                    path: ".method",
                };
            }
            let method = baml.json.to<string>(obj.get("method"));
            if (!obj.has("params")) {
                throw baml.json.DecodeError {
                    message: "missing required field 'params' for CdpEventMessage",
                    path: ".params",
                };
            }
            let raw_params = obj.get("params");
            let raw_sid = obj.get("sessionId");
            let session_id: string? = if (raw_sid == null) {
                null
            } else {
                baml.json.to<string>(raw_sid)
            };
            CdpEventMessage {
                method: method,
                session_id: session_id,
                params: decode_cdp_event(method, raw_params),
            }
        }
    }
}
