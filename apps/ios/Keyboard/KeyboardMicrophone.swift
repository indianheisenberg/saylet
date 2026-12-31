import AVFoundation
import WebKit

/// Records inside the keyboard. iOS gives a keyboard no audio session, but a web page in the keyboard may use the
/// microphone once the app has been allowed to: WebKit records in a process of its own. The page is built in, loads
/// nothing, and the microphone is on only between `start` and `stop`.
final class KeyboardMicrophone: NSObject, WKScriptMessageHandler, WKUIDelegate, WKNavigationDelegate {
    /// Mono, 16 kHz, as it comes.
    var onSound: (([Float]) -> Void)?
    /// The microphone stopped although nobody asked for it.
    var onLost: (() -> Void)?

    private let web: WKWebView
    private var loaded = false
    private var run = 0
    private var started: ((Bool) -> Void)?
    private var hearing = false
    private var converter: AVAudioConverter?
    private var beat: Timer?

    /// The page has to be in the window, or WebKit slows it down.
    init(in host: UIView) {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        super.init()
        config.userContentController.add(Weak(self), name: "saylet")
        web.uiDelegate = self
        web.navigationDelegate = self
        web.alpha = 0.01
        web.isUserInteractionEnabled = false
        web.isAccessibilityElement = false
        web.accessibilityElementsHidden = true
        host.addSubview(web)
        load()
    }

    deinit { beat?.invalidate() }

    /// A page may use the microphone only from an https address. This one doesn't exist and is never asked for.
    private func load() {
        loaded = false
        web.loadHTMLString(Self.page, baseURL: URL(string: "https://saylet.invalid/"))
    }

    /// `done(true)` when sound arrives, `done(false)` when the microphone can't be had.
    func start(within seconds: TimeInterval = 4, _ done: @escaping (Bool) -> Void) {
        run += 1
        let mine = run
        converter = nil
        hearing = false
        started = done
        if loaded { js("start(\(mine))") } // else once it is
        beat?.invalidate()
        beat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.js("beat()") }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.run == mine, !self.hearing else { return }
            self.fail()
        }
    }

    /// Turns the microphone off, after `tail` for the end of the last word.
    func stop(tail: TimeInterval = 0.2, _ done: @escaping () -> Void) {
        let mine = run
        DispatchQueue.main.asyncAfter(deadline: .now() + tail) { [weak self] in
            guard let self, self.run == mine else { return }
            self.end()
            done()
        }
    }

    func cancel() { end() }

    private func end() {
        run += 1 // sound that is still on its way belongs to nobody
        started = nil
        hearing = false
        beat?.invalidate()
        js("stop()")
    }

    private func fail() {
        let tell = started
        end()
        tell?(false)
    }

    private func js(_ s: String) { web.evaluateJavaScript(s) { _, _ in } }

    // MARK: From the page

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? [String: Any], let id = m["run"] as? Int, id == run else { return }
        if let why = m["error"] as? String {
            NSLog("Saylet: the keyboard microphone failed: \(why)")
            if hearing { end(); onLost?() } else { fail() }
        } else if let text = m["pcm"] as? String, let rate = m["rate"] as? Double, let data = Data(base64Encoded: text) {
            take(data, rate)
        }
    }

    private func take(_ data: Data, _ rate: Double) {
        let n = data.count / 2
        guard n > 0, let from = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false),
              let to = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false) else { return }
        if converter == nil || converter?.inputFormat.sampleRate != rate { converter = AVAudioConverter(from: from, to: to) }
        guard let converter, let a = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: AVAudioFrameCount(n)),
              let b = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(n) * 16_000 / rate) + 64) else { return }
        a.frameLength = AVAudioFrameCount(n)
        data.withUnsafeBytes { raw in
            for i in 0..<n { a.floatChannelData![0][i] = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))) / 32768 }
        }
        var given = false
        converter.convert(to: b, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : a
        }
        let pcm = Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
        if !hearing {
            hearing = true
            started?(true)
            started = nil
        }
        onSound?(pcm)
    }

    // MARK: WebKit

    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        loaded = true
        if started != nil { js("start(\(run))") }
    }

    func webViewWebContentProcessDidTerminate(_ w: WKWebView) {
        let (was, waiting) = (hearing, started != nil)
        if was || waiting { fail() }
        if was { onLost?() }
        load()
    }

    func webView(_ w: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(type == .microphone ? .grant : .deny)
    }

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(a.request.url?.host == "saylet.invalid" || a.request.url?.scheme == "about" ? .allow : .cancel)
    }

    /// The content controller keeps its handlers alive; this one must not be.
    private final class Weak: NSObject, WKScriptMessageHandler {
        weak var to: KeyboardMicrophone?
        init(_ to: KeyboardMicrophone) { self.to = to }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { to?.userContentController(c, didReceive: m) }
    }

    private static let page = """
    <!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'"><script>
    let run = 0, stream, ctx, node, last = 0;
    const tell = m => webkit.messageHandlers.saylet.postMessage(m);
    function release(s, c) {
      if (s) s.getTracks().forEach(t => { t.onended = null; t.stop(); });
      if (c) c.close().catch(() => {});
    }
    function stop() {
      run = 0;
      if (node) node.onaudioprocess = null;
      release(stream, ctx);
      stream = ctx = node = undefined;
    }
    function beat() { last = Date.now(); }
    // a keyboard that is gone sends no more beats: the microphone must not stay on
    setInterval(() => { if (run && Date.now() - last > 3500) stop(); }, 1000);
    async function start(id) {
      stop();
      run = id;
      beat();
      let s, c;
      try {
        // plain sound: cancelling "noise" would cancel whispering
        s = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: true } });
        if (run !== id) return release(s);
        c = new AudioContext();
        await c.resume();
        if (run !== id) return release(s, c);
        stream = s; ctx = c;
        s.getTracks()[0].onended = () => { if (run === id) { tell({ run: id, error: 'ended' }); stop(); } };
        node = c.createScriptProcessor(2048, 1, 1);
        node.onaudioprocess = e => {
          if (run !== id) return;
          const f = e.inputBuffer.getChannelData(0), b = new Uint8Array(f.length * 2), v = new DataView(b.buffer);
          for (let i = 0; i < f.length; i++) v.setInt16(i * 2, Math.max(-1, Math.min(1, f[i])) * 32767, true);
          let t = '';
          for (let i = 0; i < b.length; i++) t += String.fromCharCode(b[i]);
          tell({ run: id, pcm: btoa(t), rate: c.sampleRate });
        };
        c.createMediaStreamSource(s).connect(node);
        node.connect(c.destination); // or it isn't called; it stays silent
      } catch (e) {
        release(s, c);
        if (run === id) { run = 0; tell({ run: id, error: String(e) }); }
      }
    }
    </script>
    """
}
