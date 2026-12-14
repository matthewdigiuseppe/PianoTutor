import SwiftUI
import WebKit

/// Sheet music engraved by Verovio (bundled JavaScript + WebAssembly) inside a web view.
/// Swift hands over the MusicXML text and the playhead; Web/sheet.html does the rest.
struct SheetMusicView: UIViewRepresentable {
    let musicXML: String
    /// Playhead in quarter-note beats.
    let beat: Double
    /// CSS colour for the notes being played.
    var highlightHex: String = "#1F7AFF"

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(context.coordinator, name: "sheet")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = true
        webView.backgroundColor = .white
        webView.scrollView.backgroundColor = .white
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        context.coordinator.webView = webView

        if let folder = Bundle.main.resourceURL?.appendingPathComponent("Web", isDirectory: true) {
            webView.loadFileURL(folder.appendingPathComponent("sheet.html"), allowingReadAccessTo: folder)
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.update(musicXML: musicXML, beat: beat, highlightHex: highlightHex)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "sheet")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        weak var webView: WKWebView?
        private var isReady = false
        private var wantedXML: String?
        private var sentXML: String?
        private var sentBeat = -Double.infinity
        private var wantedHighlight = ""
        private var sentHighlight = ""

        func update(musicXML: String, beat: Double, highlightHex: String) {
            wantedXML = musicXML
            wantedHighlight = highlightHex
            sendHighlightIfNeeded()
            sendScoreIfNeeded()
            guard isReady, sentXML != nil, abs(beat - sentBeat) >= 0.04 else { return }
            sentBeat = beat
            webView?.evaluateJavaScript("setBeat(\(beat));", completionHandler: nil)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "sheet", (message.body as? String) == "ready" else { return }
            isReady = true
            sendHighlightIfNeeded()
            sendScoreIfNeeded()
        }

        private func sendHighlightIfNeeded() {
            guard isReady, wantedHighlight != sentHighlight, let webView else { return }
            sentHighlight = wantedHighlight
            webView.callAsyncJavaScript("setHighlightColor(color);", arguments: ["color": wantedHighlight],
                                        in: nil, in: .page, completionHandler: nil)
        }

        private func sendScoreIfNeeded() {
            guard isReady, let xml = wantedXML, xml != sentXML, let webView else { return }
            sentXML = xml
            sentBeat = -Double.infinity
            webView.callAsyncJavaScript("return loadScore(xml);", arguments: ["xml": xml], in: nil, in: .page) { result in
                if case .failure(let error) = result {
                    print("PianoTutor: sheet music failed to load: \(error)")
                }
            }
        }
    }
}
