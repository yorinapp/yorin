import XCTest

/// A scripted walk through an installed app (`SHOT_APP`), for side-by-side comparisons of the native app and the
/// Flutter rewrite. `SHOT_STEPS` is a list of steps separated by `;;`:
///   launch:<args...>   relaunch with these arguments (plus the clean-start ones)
///   launchraw:<args...> relaunch keeping the app's data (no -uitest-reset), for live checks with real sources
///   attach             use the running app as it is
///   sbtap:<label>      tap a button in a system alert (SpringBoard), e.g. "Allow Paste"
///   wait:<s>:<label>   wait up to s seconds for an element (prefix ~ for contains)
///   field:<n>:<text>   tap the n-th text, search or secure field and type
///   tab:<title>        tap a tab bar button
///   tap:<label>        first element whose label equals or starts with <label>, (case-insensitive contains with ~)
///   tapn:<n>:<label>   the n-th match
///   long:<label>       long press it
///   tapxy:<x>,<y>      tap a normalized point; longxy:<x>,<y> long-presses it
///   drag:<x1>,<y1>,<x2>,<y2>   drag between normalized points (edge back swipe, swipe actions)
///   swipe:up|down|left|right   on the app
///   type:<text>        types into the focused field
///   sleep:<s>          wait
///   shot:<name>        screenshot to SHOT_DIR/<name>-<SHOT_SUFFIX>.png (and the tree to SHOT_DUMP)
///   dump:<name>        only the accessibility tree
final class StepShots: XCTestCase {
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    @MainActor
    func testSteps() {
        continueAfterFailure = true
        let bundle = env["SHOT_APP"] ?? "app.yorin.ios"
        let dir = URL(fileURLWithPath: env["SHOT_DIR"] ?? NSTemporaryDirectory())
        let suffix = env["SHOT_SUFFIX"] ?? "light"
        let steps = (env["SHOT_STEPS"] ?? "").components(separatedBy: ";;")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let app = XCUIApplication(bundleIdentifier: bundle)
        func point(_ s: String) -> XCUICoordinate {
            let p = s.split(separator: ",").map { CGFloat(Double($0.trimmingCharacters(in: .whitespaces)) ?? 0.5) }
            return app.coordinate(withNormalizedOffset: CGVector(dx: p[0], dy: p[1]))
        }
        func find(_ raw: String, index: Int = 0) -> XCUIElement? {
            let contains = raw.hasPrefix("~")
            let label = contains ? String(raw.dropFirst()) : raw
            let pred = contains
                ? NSPredicate(format: "label CONTAINS[c] %@ OR identifier CONTAINS[c] %@", label, label)
                : NSPredicate(format: "label == %@ OR label BEGINSWITH %@ OR identifier == %@", label, label + ",", label)
            let q = app.descendants(matching: .any).matching(pred)
            _ = q.firstMatch.waitForExistence(timeout: 4)
            let all = q.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
            if all.count > index { return all[index] }
            let any = q.allElementsBoundByIndex
            return any.count > index ? any[index] : nil
        }
        func dump(_ name: String) {
            guard let path = env["SHOT_DUMP"], !path.isEmpty else { return }
            let folder = URL(fileURLWithPath: path)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? app.debugDescription.write(to: folder.appendingPathComponent("\(name).txt"), atomically: true,
                                            encoding: .utf8)
        }
        for step in steps {
            let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
            let cmd = parts[0], arg = parts.count > 1 ? parts[1] : ""
            print("STEP \(step)")
            switch cmd {
            case "launch":
                app.launchArguments = arg.split(separator: " ").map(String.init) + [
                    "-uitest-reset", "-skip-notification-prompt", "-onboarding_completed", "YES",
                ]
                app.launch()
            case "launchraw":
                // Relaunch keeping the app's data (no -uitest-reset): live checks with real sources.
                app.launchArguments = arg.split(separator: " ").map(String.init) + [
                    "-skip-notification-prompt", "-onboarding_completed", "YES",
                ]
                app.launch()
            case "attach": app.activate()
            case "sbtap":
                // sbtap:<label>  a button in a system alert (SpringBoard), such as "Allow Paste".
                let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
                let b = sb.buttons[arg].firstMatch
                if b.waitForExistence(timeout: 5) { b.tap() } else { print("MISS \(step)") }
            case "wait":
                // wait:<seconds>:<label> until an element with that label (or ~contains) exists.
                let p = arg.split(separator: ":", maxSplits: 1).map(String.init)
                let raw = p.count > 1 ? p[1] : p[0]
                let contains = raw.hasPrefix("~")
                let label = contains ? String(raw.dropFirst()) : raw
                let pred = contains
                    ? NSPredicate(format: "label CONTAINS[c] %@ OR identifier CONTAINS[c] %@", label, label)
                    : NSPredicate(format: "label == %@ OR label BEGINSWITH %@ OR identifier == %@", label, label + ",", label)
                if !app.descendants(matching: .any).matching(pred).firstMatch
                    .waitForExistence(timeout: Double(p.count > 1 ? p[0] : "10") ?? 10) { print("MISS \(step)") }
            case "field":
                // field:<n>:<text>  taps the n-th text field (search fields included) and types.
                let p = arg.split(separator: ":", maxSplits: 1).map(String.init)
                let fields = app.descendants(matching: .any).matching(NSPredicate(
                    format: "elementType == %d OR elementType == %d OR elementType == %d", XCUIElement.ElementType.textField.rawValue,
                    XCUIElement.ElementType.searchField.rawValue, XCUIElement.ElementType.secureTextField.rawValue))
                    .allElementsBoundByIndex.filter { $0.exists }
                let i = Int(p[0]) ?? 0
                if fields.count > i {
                    fields[i].tap(); Thread.sleep(forTimeInterval: 0.6)
                    // Clears what is there first (field:<n>: with no text only clears).
                    let old = (fields[i].value as? String) ?? ""
                    if !old.isEmpty, old != fields[i].placeholderValue {
                        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2))
                    }
                    app.typeText(p.count > 1 ? p[1] : "")
                }
                else { print("MISS \(step)") }
            case "tab":
                let b = app.tabBars.buttons[arg].firstMatch
                let slots = ["Library": 0.16, "Recents": 0.33, "Browse": 0.5, "Search": 0.67, "Settings": 0.84]
                if b.waitForExistence(timeout: 2) { b.tap() } else if let x = slots[arg] {
                    // Flutter's tab bar is not in the accessibility tree: its slot on screen.
                    print("TABXY \(arg)")
                    point("\(x),0.941").tap()
                } else if let e = find(arg) { e.tap() } else { print("MISS \(step)") }
            case "tap", "long":
                if let e = find(arg) { cmd == "tap" ? e.tap() : e.press(forDuration: 1.2) } else { print("MISS \(step)") }
            case "tapn":
                let p = arg.split(separator: ":", maxSplits: 1).map(String.init)
                if let e = find(p[1], index: Int(p[0]) ?? 0) { e.tap() } else { print("MISS \(step)") }
            case "stap":
                // A list row by title (also "Title\nsubtitle" rows), scrolled to; never the tab bar.
                let pred = NSPredicate(format: "label == %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@", arg, arg + ",", arg + "\n")
                let screenH = app.frame.height
                var done = false
                for attempt in 0 ..< 16 {
                    let hits = app.descendants(matching: .any).matching(pred).allElementsBoundByIndex.filter {
                        $0.exists && $0.isHittable && $0.frame.minY > 140 && $0.frame.maxY < screenH * 0.88 && $0.frame.height > 0
                    }
                    if let e = hits.first { e.tap(); done = true; break }
                    let s = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: attempt < 8 ? 0.7 : 0.35))
                    s.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: attempt < 8 ? 0.35 : 0.7)))
                }
                if !done { print("MISS \(step)") }
            case "tapxy": point(arg).tap()
            case "longxy": point(arg).press(forDuration: 1.2)
            case "drag":
                let p = arg.split(separator: ",").map(String.init)
                point("\(p[0]),\(p[1])").press(forDuration: 0.05, thenDragTo: point("\(p[2]),\(p[3])"))
            case "swipe":
                switch arg {
                case "up": app.swipeUp()
                case "down": app.swipeDown()
                case "left": app.swipeLeft()
                default: app.swipeRight()
                }
            case "type": app.typeText(arg.replacingOccurrences(of: "\\n", with: "\n"))
            case "sleep": Thread.sleep(forTimeInterval: Double(arg) ?? 1)
            case "shot":
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try? XCUIScreen.main.screenshot().pngRepresentation
                    .write(to: dir.appendingPathComponent("\(arg)-\(suffix).png"))
                dump(arg)
            case "dump": dump(arg)
            default: print("UNKNOWN \(step)")
            }
        }
    }
}
