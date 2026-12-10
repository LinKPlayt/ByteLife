import SwiftUI
import UIKit
import WebKit
import Capacitor

public struct CapacitorView: UIViewControllerRepresentable {
    public func makeUIViewController(context: Context) -> CAPBridgeViewController {
        ByteLifeViewController()
    }

    public func updateUIViewController(_ vc: CAPBridgeViewController, context: Context) {}
}

// MARK: - Durable saves

/// The game keeps its save, settings and achievements in localStorage. iOS may clear a web view's
/// storage when the device runs low on space, so every localStorage write is also copied to a file
/// in the app's Application Support folder (which is kept with the app and included in device backups).
/// At launch those files are written back into localStorage before the game's own scripts run, so the
/// game itself does not need to know about any of this.
final class SaveStore {
    static let shared = SaveStore()

    private let queue = DispatchQueue(label: "bytelife.savestore", qos: .utility)
    private let folder: URL

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = base.appendingPathComponent("ByteLifeStorage", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// File names are the hex of the key's UTF-8 bytes, so any key maps to a safe, reversible name.
    private func fileURL(for key: String) -> URL {
        let hex = key.utf8.map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(hex + ".txt")
    }

    private func key(fromFileName name: String) -> String? {
        guard name.hasSuffix(".txt") else { return nil }
        let hex = Array(name.dropLast(4))
        guard hex.count % 2 == 0 else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(hex.count / 2)
        var i = 0
        while i < hex.count {
            guard let b = UInt8(String(hex[i...i + 1]), radix: 16) else { return nil }
            bytes.append(b)
            i += 2
        }
        return String(bytes: bytes, encoding: .utf8)
    }

    /// Everything stored, read synchronously at launch.
    func loadAll() -> [String: String] {
        var out = [String: String]()
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in files {
            guard let key = key(fromFileName: name),
                  let value = try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) else { continue }
            out[key] = value
        }
        return out
    }

    func set(_ value: String, for key: String) {
        let url = fileURL(for: key)
        let data = Data(value.utf8)
        perform { try? data.write(to: url, options: .atomic) }
    }

    func remove(_ key: String) {
        let url = fileURL(for: key)
        perform { try? FileManager.default.removeItem(at: url) }
    }

    func removeAll() {
        let folder = self.folder
        perform {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            for name in files { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
        }
    }

    /// Runs a write off the main thread, and asks iOS for time to finish it if the app is sent to the background.
    private func perform(_ work: @escaping () -> Void) {
        var task: UIBackgroundTaskIdentifier = .invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "bytelife.save") {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        queue.async {
            work()
            DispatchQueue.main.async {
                if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
            }
        }
    }
}

/// WKUserContentController holds its message handlers strongly; this keeps it from holding the view controller.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}

// MARK: - View controller

final class ByteLifeViewController: CAPBridgeViewController, WKScriptMessageHandler {
    private static let handlerName = "bytelifeNative"
    private static let lightBackground = UIColor(red: 0xF4 / 255, green: 0xF2 / 255, blue: 0xFB / 255, alpha: 1)
    private static let darkBackground = UIColor(red: 0x0F / 255, green: 0x0D / 255, blue: 0x1C / 255, alpha: 1)

    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        guard let webView = webView else { return }

        // No white flash behind the page while it loads, or when scrolling past its edges.
        webView.isOpaque = false
        webView.backgroundColor = Self.lightBackground
        webView.scrollView.backgroundColor = Self.lightBackground
        view.backgroundColor = Self.lightBackground
        setStatusBarStyle(.darkContent)

        let controller = webView.configuration.userContentController
        controller.add(WeakMessageHandler(self), name: Self.handlerName)
        controller.addUserScript(WKUserScript(source: Self.bootScript(saved: SaveStore.shared.loadAll()),
                                              injectionTime: .atDocumentStart,
                                              forMainFrameOnly: true))
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.handlerName, let body = message.body as? [String: Any], let op = body["op"] as? String else { return }
        switch op {
        case "set":
            if let key = body["key"] as? String, let value = body["value"] as? String { SaveStore.shared.set(value, for: key) }
        case "remove":
            if let key = body["key"] as? String { SaveStore.shared.remove(key) }
        case "clear":
            SaveStore.shared.removeAll()
        case "theme":
            let dark = (body["value"] as? String) == "dark"
            let color = dark ? Self.darkBackground : Self.lightBackground
            webView?.backgroundColor = color
            webView?.scrollView.backgroundColor = color
            view.backgroundColor = color
            setStatusBarStyle(dark ? .lightContent : .darkContent)
        default:
            break
        }
    }

    /// Runs before any of the game's scripts: restores the saved copy into localStorage, then copies every
    /// later write back to the app, and tells the app when the game switches between light and dark.
    private static func bootScript(saved: [String: String]) -> String {
        let json = (try? JSONSerialization.data(withJSONObject: saved)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return """
        (function(){
          var saved = \(json);
          var post = function(msg){ try{ window.webkit.messageHandlers.\(handlerName).postMessage(msg); }catch(e){} };
          var ls; try{ ls = window.localStorage; }catch(e){ return; }
          if(!ls) return;
          var known = {};
          // The app's copy wins: it is what survives iOS clearing the web view's storage.
          for(var k in saved){ if(Object.prototype.hasOwnProperty.call(saved, k)){ known[k] = 1; try{ if(ls.getItem(k) !== saved[k]) ls.setItem(k, saved[k]); }catch(e){} } }
          // Anything only the web view has (written before this copy existed) is handed to the app once.
          try{ for(var i = 0; i < ls.length; i++){ var key = ls.key(i); if(key !== null && !known[key]) post({op:'set', key:key, value:ls.getItem(key)}); } }catch(e){}
          var proto = Object.getPrototypeOf(ls);
          var setItem = proto.setItem, removeItem = proto.removeItem, clear = proto.clear;
          proto.setItem = function(key, value){ setItem.call(this, key, value); if(this === ls) post({op:'set', key:String(key), value:String(value)}); };
          proto.removeItem = function(key){ removeItem.call(this, key); if(this === ls) post({op:'remove', key:String(key)}); };
          proto.clear = function(){ clear.call(this); if(this === ls) post({op:'clear'}); };
          // Keep the status bar and the area behind the page in step with the game's theme.
          var lastTheme = null;
          var sendTheme = function(){ var t = document.documentElement.getAttribute('data-theme') || 'light'; if(t !== lastTheme){ lastTheme = t; post({op:'theme', value:t}); } };
          new MutationObserver(sendTheme).observe(document, {subtree:true, attributes:true, attributeFilter:['data-theme']});
          document.addEventListener('DOMContentLoaded', sendTheme);
        })();
        """
    }
}
