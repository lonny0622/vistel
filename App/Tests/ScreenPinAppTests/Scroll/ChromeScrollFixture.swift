import AppKit
import ScreenPinCore
import ScreenPinImaging
import ScreenPinMacPlatform
import XCTest

/// The opt-in trial owns a fresh Chrome process. A title marker ties viewport data to this run.
@MainActor final class ChromeScrollFixture {
    struct Reading: Equatable {
        let offset: Double
        let viewport: Int
        let end: Double
        let wheels: Int

        init?(_ title: String?, marker: String) {
            guard let title, title.hasPrefix(marker + "/") else { return nil }
            let parts = title.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count >= 6, let offset = Double(parts[1]), let height = Int(parts[2]),
                let end = Double(parts[3]), let wheels = Int(parts[4]),
                (320...1200).contains(height), (1...4000).contains(end), (0...end).contains(offset),
                wheels >= 0
            else { return nil }
            self.offset = offset
            viewport = height
            self.end = end
            self.wheels = wheels
        }
    }

    let images = ImagePipeline()
    var scenario: ChromeBoundaryTrial.Scenario?
    lazy var capture = ScreenCaptureService(images: images)
    // Chrome elides long titles in the middle. Keep the entire marker and counters visible.
    private let marker =
        "SP-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(18)
    private let previous = NSWorkspace.shared.frontmostApplication
    private var directory: URL?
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
        var candidate: WindowDescriptor?
        var ready = 0
        for index in 0..<70 {
            try await Task.sleep(for: .milliseconds(150))
            let windows = try await capture.captureWindows(in: space)
            if index == 60 { reportReadiness(windows, app: instance, marker: String(marker)) }
            guard let target = windows.first(where: { $0.pid == instance.processIdentifier }),
                let page = Reading(target.title, marker: marker), page.offset == 0,
                instance.isActive
            else {
                ready = 0
                continue
            }
            let same = candidate?.matchesTarget(target) == true && candidate?.title == target.title
            ready = same ? ready + 1 : 1
            candidate = target
            guard ready >= 15 else { continue }
            window = target
            initial = page
            let bounds = ScreenCoordinateMapper.appKitRect(target.bounds)
            let frame = CGRect(
                x: bounds.minX + 28,
                y: bounds.minY + 2,
                width: min(bounds.width - 64, 464),
                height: CGFloat(page.viewport - 4)
            )
            guard bounds.contains(frame),
                ScreenCoordinateMapper.appKitRect(space.appKitFrame).contains(frame)
            else { throw ScreenPinError(.invalidInput, operation: "chromeBounds") }
            print("trial_viewport", page, "frame", frame.size)
            return try ScreenCoordinateMapper.region(for: frame, in: space)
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
        self.directory = directory
        let page = directory.appendingPathComponent("trial.html")
        try html.write(to: page, atomically: true, encoding: .utf8)
        let launch = NSWorkspace.OpenConfiguration()
        launch.createsNewApplicationInstance = true
        launch.promptsUserIfNeeded = false
        launch.arguments = [
            "--user-data-dir=\(directory.appendingPathComponent("profile").path)", "--no-first-run",
            "--no-default-browser-check", "--disable-background-networking", "--disable-sync",
            "--disable-component-update", "--force-renderer-accessibility", trialWindowPosition,
            "--window-size=880,700", "--new-window",
            scenario == .move ? "--app=" + page.absoluteString : page.absoluteString,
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

    /// Only the fixture observes this local marker. No keyboard or wheel events are generated.
    func animate(step: Int) async throws -> Reading {
        let initial = try await read()
        try signal(step: step)
        if scenario == .repaint && step == 2 { return initial }
        let delta = step == 2 ? scenario?.secondPosition : nil
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(50))
            let current = try await read()
            if current.offset == min(Double(delta ?? step * 180), initial.end) { return current }
        }
        throw ScreenPinError(.timeout, operation: "chromeFixtureMotion")
    }

    func signal(step: Int) throws {
        let directory = try XCTUnwrap(directory)
        let pixel = "R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw=="
        let data = try XCTUnwrap(Data(base64Encoded: pixel))
        try data.write(to: directory.appendingPathComponent("step-\(step).gif"), options: .atomic)
    }

    func moveWindow() async throws {
        let target = try XCTUnwrap(window)
        let page = try await read()
        try signal(step: 1)
        for _ in 0..<50 {
            try await Task.sleep(for: .milliseconds(50))
            let windows = try await capture.captureWindows(in: target.region.space)
            guard chrome?.isActive == true,
                let row = windows.first(where: { $0.pid == target.pid && $0.id == target.id }),
                Reading(row.title, marker: marker) == page
            else { throw ScreenPinError(.targetLost, operation: "chromeMove") }
            if row.bounds.x == target.bounds.x + 80 {
                let old = ScreenCoordinateMapper.appKitRect(target.bounds)
                let new = ScreenCoordinateMapper.appKitRect(row.bounds)
                XCTAssertEqual(new, old.offsetBy(dx: 80, dy: 0))
                print("trial_moved", target.bounds, row.bounds)
                return
            }
        }
        throw ScreenPinError(.timeout, operation: "chromeMove")
    }

    /// A strip before all glyphs and outside the video contains each row separator exactly once.
    static func verifyRows(_ image: CGImage, scale: Double) throws {
        let provider = try XCTUnwrap(image.dataProvider)
        let data = try XCTUnwrap(provider.data)
        let pixels = try XCTUnwrap(CFDataGetBytePtr(data))
        guard image.bitsPerPixel == 32, image.width > 10,
            CFDataGetLength(data) >= image.height * image.bytesPerRow
        else { throw ScreenPinError(.invalidInput, operation: "verifyRows") }
        var separators: [Int] = []
        var fixed: [Int] = []
        for row in 0..<image.height {
            let red = pixels[row * image.bytesPerRow + 8]
            if red < 55 { fixed.append(row) } else if red < 120 { separators.append(row) }
        }
        let unit = Int(scale)
        var start = 32 * unit
        var expected: [Int] = []
        for index in 1...41 {
            start += (32 + index * 19 % 39) * unit
            expected.append(contentsOf: start..<(start + 2 * unit))
            start += 2 * unit
        }
        let head = 32 * unit
        print("trial_rows", separators.count, expected.count, fixed.count, image.height)
        XCTAssertEqual(separators, expected)
        XCTAssertEqual(fixed, Array(0..<head) + Array((image.height - head)..<image.height))
    }

    func terminateTarget() throws {
        guard let chrome, chrome.isActive, chrome.terminate() else {
            throw ScreenPinError(.targetLost, operation: "terminateTestChrome")
        }
    }

    var targetExited: Bool { chrome?.isTerminated == true }

    func close() {
        if let chrome, !chrome.isTerminated { chrome.terminate() }
        previous?.activate(options: [])
    }

    func check(_ target: ScrollTarget) throws {
        guard chrome?.isActive == true, window?.matchesTarget(target.window) == true else {
            throw ScreenPinError(.targetLost, operation: "chromeTrialBinding")
        }
    }
}

extension ChromeScrollFixture {
    private var html: String {
        """
        <!doctype html><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; media-src blob:; img-src 'self' file:">
        <style>
        body{margin:0;font:18px system-ui}
        header,footer{position:fixed;left:0;right:0;background:#183952;color:white;height:34px;text-align:center}
        header{top:0}footer{bottom:0}video{position:fixed;left:110px;top:76px;width:80px;height:54px}
        #rows{padding:34px 0;background:linear-gradient(#ffe6de,#a4dcea)}
        </style>
        <div id="rows"></div><header>Snaprill · TEST HEADER</header><footer>TEST FOOTER</footer>
        <video autoplay muted playsinline></video>
        <script>
        document.title='\(marker)-loading';
        const rows=document.getElementById('rows');
        for(let i=1;i<=41;i++){
          const row=document.createElement('div');
          row.style.cssText='height:'+(32+i*19%39)+'px;border-bottom:2px solid #526b87;padding-left:'+(24+i*29%160)+'px';
          row.textContent='Row '+i+' — '+(i*29713)+' · '+String.fromCharCode(65+i%26).repeat(i%17+2);
          if('\(scenario?.rawValue ?? "forward")'==='repeated'){
            row.style.cssText='height:49px;border-bottom:2px solid #526b87;background:#fafafa;padding-left:45px';
            row.textContent='Repeated message · Repeated message';
          }
          rows.append(row);
        }
        const canvas=document.createElement('canvas'),ctx=canvas.getContext('2d');
        const film=document.querySelector('video');
        film.srcObject=canvas.captureStream(12);
        setInterval(()=>{ctx.fillStyle='hsl('+Math.floor(performance.now()/10)+' 60% 42%)';ctx.fillRect(0,0,300,150)},80);
        let wheels=0;
        function publish(){
          document.title='\(marker)/'+scrollY+'/'+innerHeight+'/'+(document.documentElement.scrollHeight-innerHeight)+'/'+wheels+'/';
        }
        addEventListener('wheel',()=>{wheels++;publish()},{passive:true});
        addEventListener('scroll',publish);addEventListener('resize',publish);
        film.addEventListener('playing',publish);
        let next=1;
        function probe(){
          const signal=new Image();
          signal.onload=()=>{
            const scenario='\(scenario?.rawValue ?? "forward")';
            if(\(fractionalProbe)){scrollTo(0,266.5);return;}
            if(scenario==='move'){window.moveBy(80,0);return;}
            if(next===2 && scenario==='repaint'){
              document.body.style.background='black';
              Array.from(document.body.children).forEach(item=>item.style.visibility='hidden');
              setInterval(()=>document.body.style.background='hsl('+Math.floor(performance.now()/10)+' 60% 42%)',60);
              return;
            }
            const second=\(scenario?.secondPosition ?? 360);
            scrollTo(0,next===2 ? second : 180*next);
            next++;
            setTimeout(probe,100);
          };
          signal.onerror=()=>setTimeout(probe,100);
          signal.src='step-'+next+'.gif?'+performance.now();
        }
        probe();
        </script>
        """
    }
}
