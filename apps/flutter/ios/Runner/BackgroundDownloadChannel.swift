import Flutter
import Foundation

/// The files of video downloads on background `URLSession`s, so a download keeps going while the app is suspended and
/// the system relaunches the app when it finishes (the native app's `MediaDownloadEngine.swift`; Dart
/// `BackgroundMediaDownloadEngine`, channel `app.yorin/bg_download`). The session identifiers, the task description
/// (`<item id>\n<path>`) and the retry rule are the native app's, so a transfer the native app started continues here
/// after the in-place update. Delegate callbacks move the finished file into `<root>/<item>/<path>` themselves; events
/// for Dart are delivered live, or kept (in `UserDefaults`) until Dart asks for them after a relaunch.
final class BackgroundDownloadChannel: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
  static let shared = BackgroundDownloadChannel()
  static let identifierBase = (Bundle.main.bundleIdentifier ?? "app.yorin.ios") + ".media-downloads"
  private static let rootKey = "yorin.bgdl.root"
  private static let pendingKey = "yorin.bgdl.pending"

  private var channel: FlutterMethodChannel?
  private var wifiSession: URLSession!
  private var anySession: URLSession!
  private let operations = OperationQueue()
  private let lock = NSLock()
  private var attempts: [String: Int] = [:]
  private var statusFailures: [Int: Int] = [:]
  private var finishedTasks: Set<Int> = []
  private var completions: [String: () -> Void] = [:]
  private var dartListening = false

  private override init() {
    operations.maxConcurrentOperationCount = 1
    operations.name = "media-downloads"
    super.init()
    wifiSession = makeSession(wifiOnly: true)
    anySession = makeSession(wifiOnly: false)
  }

  /// Recreates the sessions at launch, so a relaunch for finished transfers reaches the delegate.
  static func resume() { _ = shared }

  static func owns(_ identifier: String) -> Bool { identifier.hasPrefix(identifierBase) }

  static func register(messenger: FlutterBinaryMessenger) {
    let instance = shared
    let channel = FlutterMethodChannel(name: "app.yorin/bg_download", binaryMessenger: messenger)
    instance.channel = channel
    channel.setMethodCallHandler { call, result in instance.handle(call, result) }
  }

  func handleBackgroundEvents(identifier: String, completion: @escaping () -> Void) {
    lock.withLock { completions[identifier] = completion }
  }

  private func makeSession(wifiOnly: Bool) -> URLSession {
    let configuration = URLSessionConfiguration.background(withIdentifier: Self.identifierBase + (wifiOnly ? ".wifi" : ".any"))
    configuration.sessionSendsLaunchEvents = true
    configuration.isDiscretionary = false
    configuration.allowsCellularAccess = !wifiOnly
    configuration.allowsExpensiveNetworkAccess = !wifiOnly
    configuration.httpMaximumConnectionsPerHost = 4
    configuration.httpCookieStorage = .shared
    configuration.timeoutIntervalForRequest = 60
    return URLSession(configuration: configuration, delegate: self, delegateQueue: operations)
  }

  private var root: URL? {
    UserDefaults.standard.string(forKey: Self.rootKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
  }

  private func folder(_ item: String) -> URL? { root?.appendingPathComponent(item, isDirectory: true) }
  private func key(_ item: String, _ path: String) -> String { "\(item)\n\(path)" }

  private func resumeDataURL(_ item: String, _ path: String) -> URL? {
    folder(item)?.appendingPathComponent(".resume-" + path.replacingOccurrences(of: "/", with: "_"))
  }

  // MARK: Dart

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "ready":
      // Dart is up: the folder it uses, and what finished while it was away.
      if let root = args["root"] as? String { UserDefaults.standard.set(root, forKey: Self.rootKey) }
      let pending = lock.withLock { () -> [[String: Any]] in
        dartListening = true
        let list = UserDefaults.standard.array(forKey: Self.pendingKey) as? [[String: Any]] ?? []
        UserDefaults.standard.removeObject(forKey: Self.pendingKey)
        return list
      }
      result(pending)
    case "start":
      start(args)
      result(nil)
    case "stop":
      stop(args["item"] as? String ?? "", keepResumeData: args["keepResumeData"] as? Bool ?? true)
      result(nil)
    case "running":
      let group = DispatchGroup()
      let found = NSMutableSet()
      for session in [wifiSession!, anySession!] {
        group.enter()
        session.getAllTasks { tasks in
          for task in tasks where task.state == .running {
            if let id = task.taskDescription?.split(separator: "\n").first { found.add(String(id)) }
          }
          group.leave()
        }
      }
      group.notify(queue: .main) { result(found.allObjects) }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func start(_ args: [String: Any]) {
    guard let item = args["item"] as? String, let folder = folder(item) else { return }
    let session = (args["wifiOnly"] as? Bool ?? false) ? wifiSession! : anySession!
    let headers = args["headers"] as? [String: String] ?? [:]
    let resources = (args["resources"] as? [[String: String]] ?? []).compactMap { r -> (String, String)? in
      guard let path = r["path"], let url = r["url"] else { return nil }
      return (path, url)
    }
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    lock.withLock { for (path, _) in resources { attempts[key(item, path)] = 0 } }
    session.getAllTasks { [self] tasks in
      let running = Set(tasks.compactMap { $0.state == .running || $0.state == .suspended ? $0.taskDescription : nil })
      for (path, address) in resources where !running.contains(key(item, path)) {
        guard let url = URL(string: address) else {
          emit(["type": "failed", "item": item, "path": path, "message": "Bad address", "attempts": 99])
          continue
        }
        if url.isFileURL {
          copyLocal(url, item: item, path: path)
          continue
        }
        let task: URLSessionDownloadTask
        if let resume = resumeDataURL(item, path), let data = try? Data(contentsOf: resume) {
          try? FileManager.default.removeItem(at: resume)
          task = session.downloadTask(withResumeData: data)
        } else {
          var request = URLRequest(url: url, timeoutInterval: 60)
          for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
          task = session.downloadTask(with: request)
        }
        task.taskDescription = key(item, path)
        task.priority = path.hasSuffix(".m3u8") ? URLSessionTask.highPriority : 0.5
        task.resume()
      }
    }
  }

  private func stop(_ item: String, keepResumeData: Bool) {
    for session in [wifiSession!, anySession!] {
      session.getAllTasks { [self] tasks in
        for task in tasks where task.taskDescription?.hasPrefix(item + "\n") == true {
          if keepResumeData, let download = task as? URLSessionDownloadTask {
            let path = String(task.taskDescription?.dropFirst(item.count + 1) ?? "")
            let target = resumeDataURL(item, path)
            download.cancel { data in
              guard let data, let target else { return }
              try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
              try? data.write(to: target)
            }
          } else {
            task.cancel()
          }
        }
      }
    }
  }

  private func copyLocal(_ source: URL, item: String, path: String) {
    guard let target = folder(item)?.appendingPathComponent(path) else { return }
    do {
      try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? FileManager.default.removeItem(at: target)
      try FileManager.default.copyItem(at: source, to: target)
      let size = (try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
      emit(["type": "finished", "item": item, "path": path, "bytes": size])
    } catch {
      emit(["type": "failed", "item": item, "path": path, "message": error.localizedDescription, "attempts": 99])
    }
  }

  /// To Dart now, or kept for its next start. Progress is never kept.
  private func emit(_ event: [String: Any]) {
    let live = lock.withLock { dartListening }
    if live {
      DispatchQueue.main.async { self.channel?.invokeMethod("event", arguments: event) }
      return
    }
    guard event["type"] as? String != "progress" else { return }
    lock.withLock {
      var list = UserDefaults.standard.array(forKey: Self.pendingKey) as? [[String: Any]] ?? []
      list.append(event)
      UserDefaults.standard.set(list, forKey: Self.pendingKey)
    }
  }

  private func split(_ task: URLSessionTask) -> (item: String, path: String)? {
    guard let description = task.taskDescription, let cut = description.firstIndex(of: "\n") else { return nil }
    return (String(description[..<cut]), String(description[description.index(after: cut)...]))
  }

  // MARK: URLSessionDownloadDelegate

  func urlSession(_: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
    guard let (item, path) = split(downloadTask) else { return }
    if let http = downloadTask.response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
      lock.withLock { statusFailures[downloadTask.taskIdentifier] = http.statusCode }
      return
    }
    guard let target = folder(item)?.appendingPathComponent(path) else { return }
    do {
      try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? FileManager.default.removeItem(at: target)
      try FileManager.default.moveItem(at: location, to: target)
      let size = (try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
      lock.withLock { _ = finishedTasks.insert(downloadTask.taskIdentifier) }
      emit(["type": "finished", "item": item, "path": path, "bytes": size])
    } catch {
      // The task then completes without a file: didCompleteWithError reports it.
    }
  }

  func urlSession(_: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
    guard let (item, path) = split(downloadTask) else { return }
    emit(["type": "progress", "item": item, "path": path, "written": totalBytesWritten, "expected": totalBytesExpectedToWrite])
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    guard let (item, path) = split(task) else { return }
    let (finished, status) = lock.withLock {
      (finishedTasks.remove(task.taskIdentifier) != nil, statusFailures.removeValue(forKey: task.taskIdentifier))
    }
    if finished, error == nil { return }
    if let error = error as? URLError, error.code == .cancelled { return }
    let message = status.map { "The server answered \($0)" } ?? error?.localizedDescription ?? "Download failed"
    let count = lock.withLock { () -> Int in
      let next = (attempts[key(item, path)] ?? 0) + 1
      attempts[key(item, path)] = next
      return next
    }
    // Transient failures are retried three times before the item fails (as native, and Media3).
    if count <= 3, status.map({ $0 >= 500 || $0 == 429 }) ?? true, let request = task.originalRequest {
      let retry = session.downloadTask(with: request)
      retry.taskDescription = task.taskDescription
      retry.earliestBeginDate = Date().addingTimeInterval(Double(count) * 2)
      retry.resume()
      return
    }
    emit(["type": "failed", "item": item, "path": path, "message": message, "attempts": count, "status": status ?? 0])
  }

  func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    guard let identifier = session.configuration.identifier else { return }
    let completion = lock.withLock { completions.removeValue(forKey: identifier) }
    DispatchQueue.main.async { completion?() }
  }
}
