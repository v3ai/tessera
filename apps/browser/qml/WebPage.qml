// WebPage - the engine view of one WebPane (only built when Qt6 WebEngineQuick is found).
//
// Made by WebProfiles.createPage(), not by the pane: its QML context must outlive the tab's. A
// closed tab loses its context at once and is deleted a moment later, and QtWebEngine (6.10, and still
// its development branch) hands a runJavaScript() result to qmlEngine(view) without checking it: a result that
// arrives in between took the browser down when a tab was closed right after its page had loaded.
import QtQuick
import QtWebEngine

WebEngineView {
    id: view

    required property Item pane              // the WebPane this page is in

    objectName: "webEngineView"
    z: -1                                // under the pull-to-refresh indicator
    anchors.fill: parent
    anchors.topMargin: pane.topInset
    anchors.bottomMargin: pane.bottomInset
    zoomFactor: pane.zoomFactor

    // Not as `settings.x: ...` group properties: those are applied while the view is built
    // and initialise the default profile before ours is in place.
    Component.onCompleted: {
        settings.javascriptCanOpenWindows = false
        settings.fullScreenSupportEnabled = false
        settings.pluginsEnabled = false
    }

    onFindTextFinished: (result) => {
        pane.findMatches = result.numberOfMatches
        pane.findCurrent = result.activeMatch
    }
    onLoadingChanged: (info) => {
        if (info.status === WebEngineView.LoadStartedStatus) {
            pane.article = null
            BrowserEnv.trace("load-started")
        } else if (info.status === WebEngineView.LoadSucceededStatus) {
            if (BrowserEnv.tracing) {
                BrowserEnv.trace("load-finished")
                _tracePaint()
                // TESSERA_BROWSER_TRACE=2: also the page's text, e.g. of chrome://gpu, to
                // read the engine's own GPU report on a phone without a keyboard.
                if (BrowserEnv.traceLevel >= 2)
                    dumpTimer.restart()
            }
            pane.loadFinished(view.url.toString(), view.title)
            // Reader detection: read the markup in an isolated world (page scripts cannot see
            // or change this call) and extract natively.
            const u = view.url.toString()
            view.runJavaScript("document.documentElement.outerHTML", WebEngineScript.ApplicationWorld, function (html) {
                if (view.url.toString() === u && typeof html === "string")
                    pane.article = ReaderExtractor.extract(html, u)
            })
        }
    }
    onNewWindowRequested: (request) => pane.newTabRequested(request.requestedUrl.toString())
    onCertificateError: (error) => {
        // Keep the request open while the interstitial asks (defer), then accept or reject it.
        error.defer()
        pane.certificateError({
            host: UrlUtil.displayHost(error.url.toString()) || error.url.toString(),
            url: error.url.toString(),
            description: error.description,
            overridable: error.overridable,
            accept: function () { error.acceptCertificate() },
            reject: function () { error.rejectCertificate() }
        })
    }
    onNavigationRequested: (request) => {
        const u = request.url.toString()
        if (!BrowserEnv.isExternalScheme(u))
            return
        if (typeof request.reject === "function")
            request.reject()
        else
            request.action = WebEngineNavigationRequest.IgnoreRequest
        pane.externalUrlRequested(u)
    }
    onFullScreenRequested: (request) => request.reject()

    Timer {
        id: dumpTimer
        interval: 2500                           // chrome:// pages fill themselves in after the load
        onTriggered: view.runJavaScript(
            "(function(){var t='';var w=function(n){if(n.shadowRoot)w(n.shadowRoot);for(var c=n.firstChild;c;c=c.nextSibling)"
            + "{if(c.nodeType===3)t+=c.nodeValue;else if(c.nodeType===1&&c.tagName!=='STYLE'&&c.tagName!=='SCRIPT'){w(c);"
            + "if(/^(DIV|LI|TR|H[1-6]|P|BR)$/.test(c.tagName))t+='\\n'}}};w(document.body);"
            + "return t.replace(/[ \\t]+/g,' ').replace(/\\n\\s*/g,'\\n').slice(0,6000)})()",
            WebEngineScript.ApplicationWorld, function (text) { BrowserEnv.trace("text\n" + text) })
    }
    // Trace mode: the page's own paint times (first paint, first contentful paint), on our clock.
    function _tracePaint() {
        view.runJavaScript("(function(){var p=performance.getEntriesByType('paint'),o={origin:performance.timeOrigin};"
                        + "for(var i=0;i<p.length;i++)o[p[i].name]=p[i].startTime;return JSON.stringify(o)})()",
                        WebEngineScript.ApplicationWorld, function (json) {
            const o = JSON.parse(json || "{}")
            if (o["first-contentful-paint"] === undefined) {
                Qt.callLater(view._tracePaint)
                return
            }
            BrowserEnv.traceAt("first-paint", o.origin + o["first-paint"])
            BrowserEnv.traceAt("first-contentful-paint", o.origin + o["first-contentful-paint"])
            BrowserEnv.traceScenario(view)
        })
    }
}
