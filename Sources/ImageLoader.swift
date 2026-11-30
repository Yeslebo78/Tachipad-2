import UIKit
import ImageIO

/// Chargement + cache d'images, avec réduction de taille pour économiser la RAM
/// (les iPad sous iOS 12 n'ont souvent que 1 Go).
final class ImageLoader {
    static let shared = ImageLoader()

    private let cache = NSCache<NSString, UIImage>()
    /// En-têtes d'authentification par hôte (sources personnalisées protégées).
    var authHeaders: [String: String] = [:]
    private let session: URLSession
    private let decodeQueue = DispatchQueue(label: "tachipad.decode", qos: .userInitiated, attributes: .concurrent)

    private init() {
        cache.totalCostLimit = 60 * 1024 * 1024
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache(memoryCapacity: 8 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024, diskPath: "tachipad-images")
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.httpMaximumConnectionsPerHost = 4
        cfg.timeoutIntervalForRequest = 30
        session = URLSession(configuration: cfg)
        NotificationCenter.default.addObserver(self, selector: #selector(clearMemory),
                                               name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }

    @objc func clearMemory() {
        cache.removeAllObjects()
    }

    func clearAll() {
        cache.removeAllObjects()
        session.configuration.urlCache?.removeAllCachedResponses()
        CBZ.clearCache()
    }

    private func key(_ url: URL, _ width: CGFloat) -> NSString {
        return "\(url.absoluteString)#\(Int(width))" as NSString
    }

    @discardableResult
    func load(_ url: URL, targetWidth: CGFloat, referer: URL? = nil, completion: @escaping (UIImage?) -> Void) -> URLSessionDataTask? {
        let k = key(url, targetWidth)
        if let img = cache.object(forKey: k) {
            completion(img)
            return nil
        }
        if url.isFileURL {
            decodeQueue.async { [weak self] in
                let data = try? Data(contentsOf: url, options: .alwaysMapped)
                let img = data.flatMap { ImageLoader.downsample($0, targetWidthPx: targetWidth) }
                if let img = img { self?.cache.setObject(img, forKey: k, cost: img.costBytes) }
                DispatchQueue.main.async { completion(img) }
            }
            return nil
        }
        var req = URLRequest(url: url)
        if let referer = referer {
            req.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
        }
        req.setValue("Mozilla/5.0 (iPad; CPU OS 12_5_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/12.1.2 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        if let host = url.host, let auth = authHeaders[host] {
            req.setValue(auth, forHTTPHeaderField: "Authorization")
        }
        let task = session.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self, let data = data else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self.decodeQueue.async {
                let img = ImageLoader.downsample(data, targetWidthPx: targetWidth)
                if let img = img {
                    self.cache.setObject(img, forKey: k, cost: img.costBytes)
                }
                DispatchQueue.main.async { completion(img) }
            }
        }
        task.resume()
        return task
    }

    static func downsample(_ data: Data, targetWidthPx: CGFloat) -> UIImage? {
        let srcOpts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, srcOpts) else { return nil }
        guard let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let wn = props[kCGImagePropertyPixelWidth] as? NSNumber,
              let hn = props[kCGImagePropertyPixelHeight] as? NSNumber else {
            return UIImage(data: data)
        }
        let w = CGFloat(wn.doubleValue), h = CGFloat(hn.doubleValue)
        guard w > 0, h > 0 else { return UIImage(data: data) }

        let maxDim = max(w, h)
        var maxPixel = maxDim
        if w > targetWidthPx { maxPixel = targetWidthPx * maxDim / w }
        maxPixel = min(maxPixel, 6000)

        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: NSNumber(value: Double(maxPixel))
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
            return UIImage(data: data)
        }
        return UIImage(cgImage: cg)
    }
}

extension UIImage {
    var costBytes: Int {
        guard let cg = cgImage else { return 1 }
        return cg.bytesPerRow * cg.height
    }
}

final class RemoteImageView: UIImageView {
    private var task: URLSessionDataTask?
    private(set) var url: URL?
    var placeholderColor = Theme.surface2

    func setImage(url: URL?, targetWidth: CGFloat, referer: URL? = nil, completion: ((UIImage?) -> Void)? = nil) {
        task?.cancel()
        task = nil
        self.url = url
        image = nil
        backgroundColor = placeholderColor
        guard let url = url else { completion?(nil); return }
        task = ImageLoader.shared.load(url, targetWidth: targetWidth, referer: referer) { [weak self] img in
            guard let self = self, self.url == url else { return }
            self.image = img
            if img != nil { self.backgroundColor = .clear }
            completion?(img)
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        url = nil
        image = nil
    }
}
