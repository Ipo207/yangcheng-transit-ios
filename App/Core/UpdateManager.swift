import Foundation
import Combine

/// GitHub Release 返回的最新版本信息
struct AppRelease: Identifiable, Equatable {
    let version: String
    let tag: String
    let title: String
    let notes: String
    let pageURL: URL
    let assetName: String
    let assetURL: URL
    let assetSize: Int64

    var id: String { tag }
}

/// 启动检查更新 + 手动检查更新 + 自动下载新版未签名 IPA
/// 注：iOS 沙盒不允许 App 自行覆盖安装 IPA，下载完成后保存到「文件」App 的 羊城出行/Updates 目录，由用户用侧载工具安装。
final class UpdateManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = UpdateManager()

    private let apiURLString = "https://api.github.com/repos/Ipo207/yangcheng-transit-ios/releases/latest"

    @Published var latest: AppRelease?
    @Published var updateAvailable = false
    @Published var showPrompt = false
    @Published var isChecking = false
    @Published var isDownloading = false
    @Published var downloadProgress: Double = 0
    @Published var downloadedFileURL: URL?
    @Published var statusText = ""
    @Published var errorText: String?

    private var downloadSession: URLSession?
    private var downloadTask: URLSessionDownloadTask?
    private var launchCallback: (() -> Void)?
    private var checkedOnLaunch = false
    private var currentFileName = "YangchengTransit-update.ipa"

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    var currentBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    }

    private override init() {
        super.init()
    }

    // MARK: - 启动时检查

    /// 打开 App 时调用：先检查 GitHub 最新 Release；有新版本则弹窗询问，否则直接继续启动流程。
    func checkOnLaunch(onNoUpdate: @escaping () -> Void) {
        if checkedOnLaunch {
            if !showPrompt { onNoUpdate() }
            return
        }
        checkedOnLaunch = true

        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-skipLocation") || args.contains("-skipUpdate") {
            onNoUpdate()
            return
        }
        #endif

        launchCallback = onNoUpdate
        fetchLatest(promptIfNewer: true)
    }

    /// 弹窗选择「暂不更新」或开始下载后调用，继续定位 / 最近站上岛流程
    private func finishPromptAndContinue() {
        let cb = launchCallback
        launchCallback = nil
        cb?()
    }

    func postponeFromPrompt() {
        showPrompt = false
        finishPromptAndContinue()
    }

    func updateFromPrompt() {
        showPrompt = false
        finishPromptAndContinue()
        downloadLatest()
    }

    // MARK: - 手动检查

    func checkManual() {
        guard !isChecking, !isDownloading else { return }
        errorText = nil
        updateAvailable = false
        fetchLatest(promptIfNewer: false)
    }

    private func fetchLatest(promptIfNewer: Bool) {
        guard !isChecking else {
            if promptIfNewer { finishPromptAndContinue() }
            return
        }
        guard let url = URL(string: apiURLString) else {
            finishCheckFailure("更新地址无效", promptIfNewer: promptIfNewer)
            return
        }
        isChecking = true
        errorText = nil
        statusText = "正在检查更新…"

        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("YangchengTransit/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if err != nil {
                    self.fetchLatestViaReleasePage(promptIfNewer: promptIfNewer)
                    return
                }
                guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode), let data = data else {
                    // GitHub API 公共 IP 容易触发 60 次/小时限流（403），自动改用 Release 页面跳转检测
                    self.fetchLatestViaReleasePage(promptIfNewer: promptIfNewer)
                    return
                }
                do {
                    let gh = try JSONDecoder().decode(GHRelease.self, from: data)
                    let ver = Self.normalizeVersion(gh.tag_name)
                    let ipa = gh.assets.first {
                        $0.name.lowercased().hasSuffix(".ipa") && $0.name.lowercased().contains("unsigned")
                    } ?? gh.assets.first { $0.name.lowercased().hasSuffix(".ipa") }
                    guard let ipa = ipa,
                          let assetURL = URL(string: ipa.browser_download_url),
                          let pageURL = URL(string: gh.html_url) else {
                        self.fetchLatestViaReleasePage(promptIfNewer: promptIfNewer)
                        return
                    }
                    let release = AppRelease(
                        version: ver,
                        tag: gh.tag_name,
                        title: gh.name ?? gh.tag_name,
                        notes: (gh.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        pageURL: pageURL,
                        assetName: ipa.name,
                        assetURL: assetURL,
                        assetSize: ipa.size ?? 0
                    )
                    self.applyRelease(release, promptIfNewer: promptIfNewer)
                } catch {
                    self.fetchLatestViaReleasePage(promptIfNewer: promptIfNewer)
                }
            }
        }.resume()
    }

    /// 备用检测：不经过 GitHub API（避免匿名 API 每小时 60 次限流），
    /// 直接访问 releases/latest 看跳转到的 tag，并按仓库固定的产物命名拼出 IPA 下载地址。
    private func fetchLatestViaReleasePage(promptIfNewer: Bool) {
        guard let url = URL(string: "https://github.com/Ipo207/yangcheng-transit-ios/releases/latest") else {
            finishCheckFailure("检查更新失败", promptIfNewer: promptIfNewer)
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.setValue("YangchengTransit/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        URLSession.shared.dataTask(with: req) { [weak self] _, resp, err in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let err = err {
                    self.finishCheckFailure("检查更新失败：\(err.localizedDescription)", promptIfNewer: promptIfNewer)
                    return
                }
                guard let finalURL = resp?.url,
                      let range = finalURL.absoluteString.range(of: "/releases/tag/") else {
                    self.finishCheckFailure("检查更新失败（无法读取最新版本）", promptIfNewer: promptIfNewer)
                    return
                }
                let rawTag = String(finalURL.absoluteString[range.upperBound...])
                let tag = rawTag.components(separatedBy: CharacterSet(charactersIn: "?#")).first ?? rawTag
                guard !tag.isEmpty, tag != "latest" else {
                    self.finishCheckFailure("检查更新失败（尚未发布版本）", promptIfNewer: promptIfNewer)
                    return
                }
                let ver = Self.normalizeVersion(tag)
                let assetName = "YangchengTransit-\(ver)-unsigned.ipa"
                guard let assetURL = URL(string: "https://github.com/Ipo207/yangcheng-transit-ios/releases/download/\(tag)/\(assetName)") else {
                    self.finishCheckFailure("检查更新失败（下载地址无效）", promptIfNewer: promptIfNewer)
                    return
                }
                let release = AppRelease(
                    version: ver,
                    tag: tag,
                    title: "羊城出行 v\(ver)",
                    notes: "",
                    pageURL: finalURL,
                    assetName: assetName,
                    assetURL: assetURL,
                    assetSize: 0
                )
                self.applyRelease(release, promptIfNewer: promptIfNewer)
            }
        }.resume()
    }

    private func applyRelease(_ release: AppRelease, promptIfNewer: Bool) {
        isChecking = false
        latest = release
        let newer = Self.isNewer(release.version, than: currentVersion)
        updateAvailable = newer
        errorText = nil
        if newer {
            statusText = "发现新版本 v\(release.version)（当前 v\(currentVersion)）"
            if promptIfNewer { showPrompt = true }
        } else {
            statusText = "已是最新版本（v\(currentVersion)）"
            if promptIfNewer { finishPromptAndContinue() }
        }
    }

    private func finishCheckFailure(_ message: String, promptIfNewer: Bool) {
        isChecking = false
        errorText = message
        statusText = ""
        if promptIfNewer { finishPromptAndContinue() }
    }

    // MARK: - 下载 IPA

    func downloadLatest() {
        guard let rel = latest, !isDownloading else { return }
        isDownloading = true
        downloadProgress = 0
        downloadedFileURL = nil
        errorText = nil
        statusText = "正在下载 v\(rel.version)…"
        let name = rel.assetName.trimmingCharacters(in: .whitespacesAndNewlines)
        currentFileName = name.isEmpty ? "YangchengTransit-\(rel.version)-unsigned.ipa" : name

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 900
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
        downloadSession = session
        var req = URLRequest(url: rel.assetURL)
        req.setValue("YangchengTransit/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: req)
        downloadTask = task
        task.resume()
    }

    func cancelDownload() {
        guard isDownloading else { return }
        downloadTask?.cancel()
        isDownloading = false
        downloadProgress = 0
        statusText = ""
        errorText = "已取消下载"
        downloadSession?.invalidateAndCancel()
        downloadSession = nil
        downloadTask = nil
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let p = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0), 1)
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.isDownloading else { return }
            self.downloadProgress = p
            self.statusText = "正在下载 v\(self.latest?.version ?? "") · \(Int(p * 100))%"
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else {
            DispatchQueue.main.async { [weak self] in
                self?.errorText = "找不到可保存文件的目录"
            }
            return
        }
        let dir = docs.appendingPathComponent("Updates", isDirectory: true)
        let dest = dir.appendingPathComponent(currentFileName)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.copyItem(at: location, to: dest)
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.downloadedFileURL = dest
                self.downloadProgress = 1
                self.errorText = nil
                self.statusText = "已下载 v\(self.latest?.version ?? "") IPA"
            }
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.errorText = "保存 IPA 失败：\(error.localizedDescription)"
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.isDownloading = false
            self.downloadSession = nil
            self.downloadTask = nil
            if let error = error {
                let ns = error as NSError
                if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
                self.errorText = "下载失败：\(error.localizedDescription)"
                self.statusText = ""
                self.downloadedFileURL = nil
            } else if self.downloadedFileURL == nil {
                self.errorText = "下载完成但文件保存失败，请重试"
                self.statusText = ""
            }
        }
    }

    // MARK: - 版本比较

    static func normalizeVersion(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        return s
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.split(separator: ".").map { part in
                let digits = part.prefix { $0.isNumber }
                return Int(digits) ?? 0
            }
        }
        let a = parts(normalizeVersion(candidate))
        let b = parts(normalizeVersion(current))
        let n = max(a.count, b.count)
        for i in 0..<n {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private struct GHRelease: Decodable {
        let tag_name: String
        let name: String?
        let body: String?
        let html_url: String
        let assets: [GHAsset]
    }

    private struct GHAsset: Decodable {
        let name: String
        let browser_download_url: String
        let size: Int64?
    }
}
