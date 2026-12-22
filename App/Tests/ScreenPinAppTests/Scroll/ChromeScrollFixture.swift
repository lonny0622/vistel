import AppKit
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform
import XCTest

/// The opt-in trial owns a fresh Chrome process. A title marker ties viewport data to this run.
@MainActor final class ChromeScrollFixture {
    struct Reading: Equatable {
        let offset: Int
        let viewport: Int
        let end: Int
        let wheels: Int

        init?(_ title: String?, marker: String) {
            guard let title, title.hasPrefix(marker + "/") else { return nil }
            let parts = title.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count >= 6, let offset = Int(parts[1]), let height = Int(parts[2]),
                let end = Int(parts[3]), let wheels = Int(parts[4]), (320...1200).contains(height),
                (1...4000).contains(end), (0...end).contains(offset), wheels >= 0
            else { return nil }
            self.offset = offset
            viewport = height
            self.end = end
            self.wheels = wheels
        }
    }

    let images = ImagePipeline()
    lazy var capture = ScreenCaptureService(images: images)
    private let marker = "Snaprill-" + UUID().uuidString
    private let previous = NSWorkspace.shared.frontmostApplication
    private var chrome: NSRunningApplication?
    private var window: WindowDescriptor?
    private(set) var initial: Reading?

    private func desktopSpace() throws -> CaptureSpace {
        let access = PermissionService()
        print(
            "trial_permissions",
            access.screenRecordingAllowed,
            access.accessibilityAllowed,
            access.directedEventsAllowed
        )
        guard access.screenRecordingAllowed,
            let desktop = CGSessionCopyCurrentDictionary() as? [String: Any],
            desktop["CGSSessionScreenIsLocked"] as? Bool != true
        else { throw ScreenPinError(.permissionDenied, operation: "chromeTrial") }
        let spaces = try capture.captureSpaces()
        guard spaces.count == 1, let space = spaces.first else {
            throw ScreenPinError(.displayChanged, operation: "chromeTrial")
        }
        return space
    }

    func launch(path: String) async throws -> CaptureRegion {
        let space = try desktopSpace()
        let instance = try await open(path: path)
        chrome = instance
        instance.activate(options: [])
        for _ in 0..<70 {
            let windows = try await capture.captureWindows(in: space)
            if let target = windows.first(where: { $0.pid == instance.processIdentifier }),
                let page = Reading(target.title, marker: marker), page.offset == 0,
                instance.isActive
            {
                window = target
                initial = page
                let bounds = ScreenCoordinateMapper.appKitRect(target.bounds)
                let frame = CGRect(
                    x: bounds.minX + 28,
                    y: bounds.minY + 2,
                    width: min(bounds.width - 64, 560),
                    height: CGFloat(page.viewport - 4)
                )
                guard bounds.contains(frame),
                    ScreenCoordinateMapper.appKitRect(space.appKitFrame).contains(frame)
                else { throw ScreenPinError(.invalidInput, operation: "chromeBounds") }
                print("trial_viewport", page, "frame", frame.size)
                return try ScreenCoordinateMapper.region(for: frame, in: space)
            }
            try await Task.sleep(for: .milliseconds(150))
        }
        throw ScreenPinError(.timeout, operation: "chromeFixture")
    }

    private func open(path: String) async throws -> NSRunningApplication {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        let bundle = try XCTUnwrap(Bundle(url: url))
        let identifier = "com.google.Chrome"
        guard bundle.bundleIdentifier == identifier else {
            throw ScreenPinError(.invalidInput, operation: "chromeTrial")
        }
        let old = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(marker)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let page = directory.appendingPathComponent("trial.html")
        try html.write(to: page, atomically: true, encoding: .utf8)
        let launch = NSWorkspace.OpenConfiguration()
        launch.createsNewApplicationInstance = true
        launch.promptsUserIfNeeded = false
        launch.arguments = [
            "--user-data-dir=\(directory.appendingPathComponent("profile").path)", "--no-first-run",
            "--no-default-browser-check", "--disable-background-networking", "--disable-sync",
            "--disable-component-update", "--force-renderer-accessibility",
            "--window-position=100,110", "--window-size=880,700", "--new-window",
            page.absoluteString,
        ]
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: launch)
        guard app.bundleIdentifier == identifier,
            !old.contains(where: { $0.processIdentifier == app.processIdentifier })
        else { throw ScreenPinError(.targetLost, operation: "isolatedChrome") }
        return app
    }

    func read() async throws -> Reading {
        let target = try XCTUnwrap(window)
        let windows = try await capture.captureWindows(in: target.region.space)
        guard chrome?.isActive == true, let row = windows.first(where: { $0.pid == target.pid }),
            row.matchesTarget(target), let page = Reading(row.title, marker: marker),
            page.viewport == initial?.viewport, page.end == initial?.end
        else { throw ScreenPinError(.targetLost, operation: "fixtureChanged") }
        return page
    }

    func close() {
        if let chrome, !chrome.isTerminated { chrome.terminate() }
        previous?.activate(options: [])
    }

    func check(_ target: ScrollTarget) throws {
        guard chrome?.isActive == true, window?.matchesTarget(target.window) == true else {
            throw ScreenPinError(.targetLost, operation: "chromeTrialBinding")
        }
    }

    private var html: String {
        """
        <!doctype html><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; media-src blob:">
        <style>
        body{margin:0;font:18px system-ui}
        header,footer{position:fixed;left:0;right:0;background:#183952;color:white;height:34px;text-align:center}
        header{top:0}footer{bottom:0}video{position:fixed;left:110px;top:76px;width:80px;height:54px}
        #rows{padding:34px 0;background:linear-gradient(#ffe6de,#a4dcea)}
        </style>
        <div id="rows"></div><header>Snaprill · TEST HEADER</header><footer>TEST FOOTER</footer>
        <video autoplay muted playsinline></video>
        <script>
        const rows=document.getElementById('rows');
        for(let i=1;i<=41;i++){
          const row=document.createElement('div');
          row.style.cssText='height:'+(32+i*19%39)+'px;border-bottom:2px solid #526b87;padding-left:'+(24+i*29%160)+'px';
          row.textContent='Row '+i+' — '+(i*29713)+' · '+String.fromCharCode(65+i%26).repeat(i%17+2);
          rows.append(row);
        }
        const canvas=document.createElement('canvas'),ctx=canvas.getContext('2d');
        const film=document.querySelector('video');
        film.srcObject=canvas.captureStream(12);
        setInterval(()=>{ctx.fillStyle='hsl('+Math.floor(performance.now()/10)+' 60% 42%)';ctx.fillRect(0,0,300,150)},80);
        let wheels=0;
        function publish(){
          document.title='\(marker)/'+Math.round(scrollY)+'/'+innerHeight+'/'+(document.documentElement.scrollHeight-innerHeight)+'/'+wheels+'/';
        }
        addEventListener('wheel',()=>{wheels++;publish()},{passive:true});
        addEventListener('scroll',publish);addEventListener('resize',publish);
        film.addEventListener('playing',publish);
        </script>
        """
    }
}
