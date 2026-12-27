// A private, offscreen WebKit view. No Plash preferences, real wallpapers or network.
import AppKit
import WebKit
import CryptoKit

struct Failure: Error, CustomStringConvertible {
	let description: String
	init(_ message: String) { description = message }
}

@main @MainActor
struct Offline {
	static let fm = FileManager.default
	static let colors: [String: NSColor] = [
		"a": NSColor(srgbRed: 0.90, green: 0.08, blue: 0.12, alpha: 1),
		"b": NSColor(srgbRed: 0.07, green: 0.15, blue: 0.91, alpha: 1),
		"c": NSColor(srgbRed: 0.11, green: 0.85, blue: 0.17, alpha: 1)
	]

	static func fixtures(_ directory: URL) throws {
		for (name, color) in colors {
			let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 480, pixelsHigh: 270,
				bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
				colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
			NSGraphicsContext.saveGraphicsState()
			NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
			color.setFill()
			NSRect(x: 0, y: 0, width: 480, height: 270).fill()
			NSGraphicsContext.restoreGraphicsState()
			let data = bitmap.representation(using: .jpeg, properties: [:])!
			try data.write(to: directory.appendingPathComponent(name + ".jpg"))
		}
	}

	static func browser(_ size: CGSize) -> WKWebView {
		let config = WKWebViewConfiguration()
		config.websiteDataStore = .nonPersistent()
		return WKWebView(frame: CGRect(origin: .zero, size: size), configuration: config)
	}

	static func check(_ view: WKWebView, _ condition: String) async throws {
		for _ in 0..<160 {
			if let result = try? await view.evaluateJavaScript("Boolean(" + condition + ")") as? Bool, result {
				return
			}
			try await Task.sleep(nanoseconds: 50_000_000)
		}
		let state = try? await view.evaluateJavaScript(
			"[document.readyState, document.images.length, document.images[0]?.naturalWidth, innerWidth, innerHeight].join(',')")
		throw Failure("WebKit timeout for \(condition) state \(state ?? "unavailable")")
	}

	static func fileView(_ directory: URL, _ size: CGSize) async throws -> WKWebView {
		let view = browser(size)
		view.loadFileURL(directory.appendingPathComponent("index.html"), allowingReadAccessTo: directory)
		try await check(view, "document.readyState === 'complete' && typeof refresh === 'function' && !busy")
		return view
	}

	static func displayed(_ view: WKWebView, _ key: String, _ color: String) async throws {
		try await check(view, """
		document.images.length === 1 && document.images[0].src.endsWith('/\(key).jpg')
			&& document.images[0].naturalWidth === 480 && document.images[0].naturalHeight === 270
			&& document.images[0].width === innerWidth && document.images[0].height === innerHeight
			&& getComputedStyle(document.images[0]).objectFit === 'cover'
		""")
		// Check actual pixels near the edges too. CSS bounds alone can hide letterboxing.
		try await Task.sleep(nanoseconds: 100_000_000)
		let image = try await view.takeSnapshot(configuration: nil)
		guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data) else {
			throw Failure("No snapshot")
		}
		for x in [3, bitmap.pixelsWide/2, bitmap.pixelsWide-4] {
			for y in [3, bitmap.pixelsHigh/2, bitmap.pixelsHigh-4] {
				guard let rgb = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { throw Failure("No pixel") }
				let channels = [rgb.redComponent, rgb.blueComponent, rgb.greenComponent]
				guard channels[["a", "b", "c"].firstIndex(of: color)!] > 0.65 else {
					throw Failure("Wrong frame in snapshot \(channels)")
				}
			}
		}
	}

	static func wake(_ view: WKWebView) async throws {
		_ = try await view.evaluateJavaScript("""
		window.dispatchEvent(new PageTransitionEvent('pageshow', {persisted: true}));
		window.dispatchEvent(new PageTransitionEvent('pageshow', {persisted: true}));
		""")
		try await check(view, "!busy && !queued")
	}

	// Give the hosted viewer its HTML even when offline. Only the API response
	// and photo bytes are simulated. The page's own refresh code runs unchanged.
	static func restartControl(_ temp: URL, _ page: URL) async throws {
		let html = try String(contentsOf: page, encoding: .utf8)
		let bytes = try Data(contentsOf: temp.appendingPathComponent("b.jpg")).base64EncodedString()
		let config = WKWebViewConfiguration()
		config.websiteDataStore = .nonPersistent()
		let script = """
		window.testOnline = true;
		window.testCalls = 0;
		window.fetch = async function() {
			window.testCalls++;
			if (!window.testOnline) throw Error('Offline');
			return {ok: true, json: async () => ({images: [{url: '/th?id=OHR.Example.jpg'}]})};
		};
		const imageSource = Object.getOwnPropertyDescriptor(HTMLImageElement.prototype, 'src');
		Object.defineProperty(HTMLImageElement.prototype, 'src', {
			get: imageSource.get,
			set(value) {
				if (!window.testOnline) throw Error('Offline');
				imageSource.set.call(this, 'data:image/jpeg;base64,\(bytes)');
			},
		});
		"""
		config.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart,
																forMainFrameOnly: true))
		let size = CGSize(width: 768, height: 420)
		let view = WKWebView(frame: CGRect(origin: .zero, size: size), configuration: config)
		view.loadHTMLString(html, baseURL: nil)
		try await check(view, "window.testCalls === 1 && document.images.length === 1 && document.images[0].naturalWidth === 480")
		let second = WKUserScript(source: "window.testOnline = false;", injectionTime: .atDocumentStart,
								 forMainFrameOnly: true)
		config.userContentController.addUserScript(second)
		let offline = WKWebView(frame: CGRect(origin: .zero, size: size), configuration: config)
		offline.loadHTMLString(html, baseURL: nil)
		try await check(offline, """
		document.readyState === 'complete' && window.testCalls === 1 && !window.testOnline
		&& document.images.length === 0 && getComputedStyle(document.body).backgroundColor === 'rgb(0, 0, 0)'
		""")
		print("CONTROL hosted viewer with HTML: online one frame, fresh offline view zero frames, black background")
	}

	static func exercise(_ temp: URL, _ html: URL) async throws {
		let root = temp.appendingPathComponent("Local 壁纸")
		try fm.createDirectory(at: root, withIntermediateDirectories: false)
		try fm.copyItem(at: html, to: root.appendingPathComponent("index.html"))
		func put(_ name: String) throws -> String {
			let data = try Data(contentsOf: temp.appendingPathComponent(name + ".jpg"))
			let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
			try data.write(to: root.appendingPathComponent(hash + ".jpg"), options: .atomic)
			return hash
		}
		let a = try put("a"), b = try put("b")
		func manifest(_ key: String, _ prior: String) throws {
			try ":root { --current: p\(key); --backup: p\(prior); }\n".write(
				to: root.appendingPathComponent("frames.css"), atomically: true, encoding: .utf8)
		}
		let size = CGSize(width: 768, height: 420)
		try manifest("none", "none")
		let view = try await fileView(root, size)
		try await check(view, "document.images.length === 0 && getComputedStyle(document.body).backgroundImage.includes('gradient')")
		try manifest(a, "none")
		try await wake(view)
		try await displayed(view, a, "a")
		_ = try await view.evaluateJavaScript("window.initial = document.images[0]; true")
		try await wake(view)
		try await check(view, "window.initial === document.images[0]")
		try manifest(b, a)
		try await wake(view)
		try await displayed(view, b, "b")
		print("PASS first offline start, wake, unchanged node, live replacement")
		for shape in [CGSize(width: 320, height: 800), size, CGSize(width: 1680, height: 1050),
					  CGSize(width: 2560, height: 1080)] {
			let fresh = try await fileView(root, shape)
			try await displayed(fresh, b, "b")
			print("PASS new WebKit view \(Int(shape.width))x\(Int(shape.height)), nine pixels")
		}
		let broken = root.appendingPathComponent(b + ".jpg")
		try Data("broken".utf8).write(to: broken, options: .atomic)
		let fallback = try await fileView(root, size)
		try await displayed(fallback, a, "a")
		_ = try put("b")
		try await wake(fallback)
		try await displayed(fallback, b, "b")
		print("PASS replaced a corrupt file under the same name on the open page")
		try fm.removeItem(at: broken)
		let missing = try await fileView(root, size)
		try await displayed(missing, a, "a")
		try fm.removeItem(at: root.appendingPathComponent(a + ".jpg"))
		try await wake(missing)
		try await displayed(missing, a, "a")
		let c = try put("c")
		try manifest(c, a)
		try await wake(missing)
		try await displayed(missing, c, "c")
		print("PASS broken or missing primary, two unavailable files, recovery")
	}

	static func main() async throws {
		let args = CommandLine.arguments
		let temp = URL(fileURLWithPath: args[2], isDirectory: true)
		if args[1] == "fixtures" {
			try fixtures(temp)
			return
		}
		NSApplication.shared.setActivationPolicy(.prohibited)
		if args[1] == "site" {
			let view = try await fileView(temp, CGSize(width: 960, height: 560))
			try await displayed(view, args[3], args[4])
			print("PASS updater output in a fresh WebKit view")
			return
		}
		try await restartControl(temp, URL(fileURLWithPath: args[4]))
		try await exercise(temp, URL(fileURLWithPath: args[3]))
	}
}
