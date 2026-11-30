import UIKit

// MARK: - Cellules

/// Page en mode « pages » : zoom par pincement.
final class PageCell: UICollectionViewCell, UIScrollViewDelegate {
    static let reuseId = "PageCell"
    private let scrollView = UIScrollView()
    private let imageView = RemoteImageView()
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .black
        scrollView.delegate = self
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 4
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        imageView.contentMode = .scaleAspectFit
        imageView.placeholderColor = .black
        spinner.hidesWhenStopped = true
        contentView.addSubview(scrollView)
        scrollView.addSubview(imageView)
        contentView.addSubview(spinner)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = contentView.bounds
        if scrollView.zoomScale == 1 {
            imageView.frame = scrollView.bounds
            scrollView.contentSize = scrollView.bounds.size
        }
        spinner.center = CGPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
    }

    func configure(url: URL, targetWidth: CGFloat, referer: URL? = nil) {
        scrollView.setZoomScale(1, animated: false)
        spinner.startAnimating()
        imageView.setImage(url: url, targetWidth: targetWidth, referer: referer) { [weak self] _ in
            self?.spinner.stopAnimating()
        }
        setNeedsLayout()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { return imageView }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageView.cancel()
        scrollView.setZoomScale(1, animated: false)
    }
}

/// Page en mode vertical (webtoon) : la hauteur suit le ratio de l'image.
final class WebtoonCell: UICollectionViewCell {
    static let reuseId = "WebtoonCell"
    private let imageView = RemoteImageView()
    private let spinner = UIActivityIndicatorView(style: .white)

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .black
        imageView.contentMode = .scaleAspectFit
        imageView.placeholderColor = UIColor(white: 0.06, alpha: 1)
        imageView.frame = contentView.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        spinner.hidesWhenStopped = true
        contentView.addSubview(imageView)
        contentView.addSubview(spinner)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override func layoutSubviews() {
        super.layoutSubviews()
        spinner.center = CGPoint(x: contentView.bounds.midX, y: min(contentView.bounds.midY, 120))
    }

    func configure(url: URL, targetWidth: CGFloat, referer: URL? = nil, onLoad: @escaping (UIImage?) -> Void) {
        spinner.startAnimating()
        imageView.setImage(url: url, targetWidth: targetWidth, referer: referer) { [weak self] img in
            self?.spinner.stopAnimating()
            onLoad(img)
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageView.cancel()
    }
}

// MARK: - Lecteur

final class ReaderViewController: UIViewController, UICollectionViewDataSource,
                                  UICollectionViewDelegateFlowLayout, UIGestureRecognizerDelegate {
    private let manga: MangaSummary
    private let chapters: [Chapter]
    private var index: Int
    private var mode: ReaderMode

    private var pages: [URL] = []
    private var ratios: [Int: CGFloat] = [:]
    private var prefetched = Set<Int>()
    private var pendingPage: Int?
    private var currentPage = 0
    private var loadGeneration = 0
    private var didMarkRead = false
    private var overlayVisible = true
    private var changingChapter = false

    private var collectionView: UICollectionView!
    private let topBar = UIView()
    private let bottomBar = UIView()
    private let titleLabel = UILabel()
    private let pageLabel = UILabel()
    private let slider = UISlider()
    private let closeButton = UIButton(type: .system)
    private let modeButton = UIButton(type: .system)
    private let prevButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)
    private let messageLabel = UILabel()
    private let toastLabel = UILabel()

    typealias PageLoader = (Chapter, @escaping (Result<[URL], Error>) -> Void) -> Void
    private let pageLoader: PageLoader?
    private let opdsRef: OPDSHistoryRef?
    private let pageRefererProvider: ((Chapter) -> URL?)?
    private var pageReferer: URL?

    init(manga: MangaSummary, chapters: [Chapter], index: Int, startPage: Int,
         pageLoader: PageLoader? = nil, opdsRef: OPDSHistoryRef? = nil,
         pageRefererProvider: ((Chapter) -> URL?)? = nil) {
        self.manga = manga
        self.chapters = chapters
        self.index = index
        self.pageLoader = pageLoader
        self.opdsRef = opdsRef
        self.pageRefererProvider = pageRefererProvider
        self.mode = Settings.shared.readerMode
        self.pendingPage = startPage
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override var prefersStatusBarHidden: Bool { return !overlayVisible }
    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { return .fade }

    private var pixelScale: CGFloat { return UIScreen.main.scale }
    private var webtoonTargetWidth: CGFloat { return view.bounds.width * pixelScale }
    private var pagedTargetWidth: CGFloat { return max(view.bounds.width, view.bounds.height) * pixelScale }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        buildCollectionView()
        buildOverlay()

        spinner.hidesWhenStopped = true
        view.addSubview(spinner)

        messageLabel.textColor = Theme.secondaryText
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.isHidden = true
        view.insertSubview(messageLabel, aboveSubview: collectionView)

        toastLabel.backgroundColor = UIColor(white: 0.15, alpha: 0.95)
        toastLabel.textColor = .white
        toastLabel.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        toastLabel.textAlignment = .center
        toastLabel.layer.cornerRadius = 10
        toastLabel.clipsToBounds = true
        toastLabel.alpha = 0
        view.addSubview(toastLabel)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.delegate = self
        view.addGestureRecognizer(tap)

        loadChapter(index, page: pendingPage)
    }

    // MARK: Construction

    private func buildCollectionView() {
        collectionView?.removeFromSuperview()
        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        layout.scrollDirection = (mode == .vertical) ? .vertical : .horizontal

        let cv = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        cv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cv.backgroundColor = .black
        cv.isPagingEnabled = (mode != .vertical)
        cv.showsVerticalScrollIndicator = false
        cv.showsHorizontalScrollIndicator = false
        cv.contentInsetAdjustmentBehavior = .never
        cv.alwaysBounceVertical = (mode == .vertical)
        cv.alwaysBounceHorizontal = (mode != .vertical)
        cv.semanticContentAttribute = (mode == .pagedRTL) ? .forceRightToLeft : .forceLeftToRight
        cv.register(PageCell.self, forCellWithReuseIdentifier: PageCell.reuseId)
        cv.register(WebtoonCell.self, forCellWithReuseIdentifier: WebtoonCell.reuseId)
        cv.dataSource = self
        cv.delegate = self
        view.insertSubview(cv, at: 0)
        collectionView = cv
        slider.semanticContentAttribute = (mode == .pagedRTL) ? .forceRightToLeft : .forceLeftToRight
    }

    private func buildOverlay() {
        let barColor = UIColor(white: 0.08, alpha: 0.94)
        topBar.backgroundColor = barColor
        bottomBar.backgroundColor = barColor

        closeButton.setTitle("✕", for: .normal)
        closeButton.titleLabel?.font = UIFont.systemFont(ofSize: 24, weight: .medium)
        closeButton.tintColor = .white
        closeButton.addTarget(self, action: #selector(close), for: .touchUpInside)

        modeButton.setTitle("Mode", for: .normal)
        modeButton.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        modeButton.addTarget(self, action: #selector(chooseMode), for: .touchUpInside)

        titleLabel.textColor = .white
        titleLabel.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2

        slider.minimumTrackTintColor = Theme.accent
        slider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)

        pageLabel.textColor = .white
        pageLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .medium)
        pageLabel.textAlignment = .center

        prevButton.setTitle("◀︎ Préc.", for: .normal)
        nextButton.setTitle("Suiv. ▶︎", for: .normal)
        for b in [prevButton, nextButton] {
            b.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        }
        prevButton.addTarget(self, action: #selector(prevChapterTapped), for: .touchUpInside)
        nextButton.addTarget(self, action: #selector(nextChapterTapped), for: .touchUpInside)

        topBar.addSubview(closeButton)
        topBar.addSubview(titleLabel)
        topBar.addSubview(modeButton)
        bottomBar.addSubview(slider)
        bottomBar.addSubview(pageLabel)
        bottomBar.addSubview(prevButton)
        bottomBar.addSubview(nextButton)
        view.addSubview(topBar)
        view.addSubview(bottomBar)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = view.bounds.width, h = view.bounds.height
        let safe = view.safeAreaInsets
        let top = max(safe.top, 20)

        topBar.frame = CGRect(x: 0, y: 0, width: w, height: top + 52)
        closeButton.frame = CGRect(x: 8, y: top + 4, width: 48, height: 44)
        modeButton.frame = CGRect(x: w - 72, y: top + 4, width: 64, height: 44)
        titleLabel.frame = CGRect(x: 64, y: top, width: w - 144, height: 52)

        let bh = safe.bottom + 100
        bottomBar.frame = CGRect(x: 0, y: h - bh, width: w, height: bh)
        slider.frame = CGRect(x: 20, y: 12, width: w - 40, height: 32)
        prevButton.frame = CGRect(x: 12, y: 52, width: 110, height: 40)
        nextButton.frame = CGRect(x: w - 122, y: 52, width: 110, height: 40)
        pageLabel.frame = CGRect(x: 130, y: 52, width: w - 260, height: 40)

        spinner.center = CGPoint(x: w / 2, y: h / 2)
        messageLabel.frame = view.bounds.insetBy(dx: 40, dy: 120)

        if let p = pendingPage, !pages.isEmpty {
            pendingPage = nil
            collectionView.layoutIfNeeded()
            scrollTo(p, animated: false)
            pageChanged(p)
        }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        let p = currentPage
        changingChapter = true
        coordinator.animate(alongsideTransition: { _ in
            self.collectionView.collectionViewLayout.invalidateLayout()
        }, completion: { _ in
            self.changingChapter = false
            self.scrollTo(p, animated: false)
            self.pageChanged(p)
        })
    }

    // MARK: Chargement d'un chapitre

    private func loadChapter(_ i: Int, page: Int?) {
        loadGeneration += 1
        let gen = loadGeneration
        index = i
        pages = []
        ratios = [:]
        prefetched = []
        didMarkRead = false
        currentPage = 0
        collectionView.reloadData()
        spinner.startAnimating()
        messageLabel.isHidden = true
        updateOverlay()

        let ch = chapters[i]
        pageReferer = pageRefererProvider?(ch)
        Store.shared.addHistory(manga: manga, chapter: ch, opds: opdsRef)

        let loader: PageLoader = pageLoader ?? { chapter, done in
            MangaDexAPI.shared.pages(chapterId: chapter.id, dataSaver: Settings.shared.dataSaver, completion: done)
        }
        loader(ch) { [weak self] result in
            guard let self = self, gen == self.loadGeneration else { return }
            self.spinner.stopAnimating()
            switch result {
            case .success(let urls):
                if urls.isEmpty {
                    self.showError("Ce chapitre n'a pas de pages.")
                    return
                }
                self.pages = urls
                self.pendingPage = min(max(page ?? 0, 0), urls.count - 1)
                self.collectionView.reloadData()
                self.updatePageUI()
                self.view.setNeedsLayout()
            case .failure(let e):
                self.showError("Erreur de chargement.\n\(e.localizedDescription)\n\nTouche l'écran pour réessayer.")
            }
        }
    }

    private func showError(_ text: String) {
        messageLabel.text = text
        messageLabel.isHidden = false
        if !overlayVisible { toggleOverlay() }
    }

    private func prefetch(around p: Int) {
        guard !pages.isEmpty else { return }
        let upper = min(p + 4, pages.count - 1)
        guard p + 1 <= upper else { return }
        let gen = loadGeneration
        let vertical = (mode == .vertical)
        let width = vertical ? webtoonTargetWidth : pagedTargetWidth
        for i in (p + 1)...upper where !prefetched.contains(i) {
            prefetched.insert(i)
            ImageLoader.shared.load(pages[i], targetWidth: width) { [weak self] img in
                guard let self = self, gen == self.loadGeneration else { return }
                if vertical, self.mode == .vertical { self.imageLoaded(img, at: i) }
            }
        }
    }

    /// En mode vertical, ajuste la hauteur de la cellule dès que le ratio est connu.
    private func imageLoaded(_ img: UIImage?, at i: Int) {
        guard let img = img, img.size.width > 0, mode == .vertical, i < pages.count else { return }
        let r = img.size.height / img.size.width
        let old = ratios[i] ?? 1.45
        if ratios[i] != nil, abs(old - r) < 0.01 { return }
        let w = collectionView.bounds.width
        let delta = w * (r - old)
        let attrs = collectionView.layoutAttributesForItem(at: IndexPath(item: i, section: 0))
        ratios[i] = r
        collectionView.collectionViewLayout.invalidateLayout()
        if let a = attrs, a.frame.maxY <= collectionView.contentOffset.y + 1, abs(delta) > 0.5 {
            collectionView.layoutIfNeeded()
            collectionView.contentOffset.y += delta
        }
    }

    // MARK: Navigation

    private func scrollTo(_ p: Int, animated: Bool) {
        guard p >= 0, p < pages.count else { return }
        let ip = IndexPath(item: p, section: 0)
        collectionView.scrollToItem(at: ip, at: mode == .vertical ? .top : .centeredHorizontally, animated: animated)
    }

    private func pageChanged(_ p: Int) {
        guard p >= 0, p < pages.count, index < chapters.count else { return }
        currentPage = p
        updatePageUI()
        Store.shared.setProgress(mangaId: manga.id, chapterId: chapters[index].id, page: p)
        prefetch(around: p)
        if p == pages.count - 1 && !didMarkRead {
            didMarkRead = true
            Store.shared.setRead(chapters[index].id, mangaId: manga.id, read: true)
        }
    }

    private func nextPage() {
        if currentPage < pages.count - 1 { scrollTo(currentPage + 1, animated: true) } else { goNextChapter() }
    }

    private func prevPage() {
        if currentPage > 0 { scrollTo(currentPage - 1, animated: true) } else { goPrevChapter(toEnd: true) }
    }

    private func goNextChapter() {
        guard index + 1 < chapters.count else { toast("Dernier chapitre disponible"); return }
        toast(chapters[index + 1].shortLabel)
        loadChapter(index + 1, page: 0)
    }

    private func goPrevChapter(toEnd: Bool) {
        guard index > 0 else { toast("Premier chapitre"); return }
        toast(chapters[index - 1].shortLabel)
        loadChapter(index - 1, page: toEnd ? Int.max : 0)
    }

    @objc private func nextChapterTapped() { goNextChapter() }
    @objc private func prevChapterTapped() { goPrevChapter(toEnd: false) }

    @objc private func close() {
        dismiss(animated: true)
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        if pages.isEmpty {
            if !spinner.isAnimating && !messageLabel.isHidden { loadChapter(index, page: currentPage) }
            return
        }
        if mode == .vertical { toggleOverlay(); return }
        let x = g.location(in: view).x
        let w = view.bounds.width
        if x < w * 0.3 {
            mode == .pagedRTL ? nextPage() : prevPage()
        } else if x > w * 0.7 {
            mode == .pagedRTL ? prevPage() : nextPage()
        } else {
            toggleOverlay()
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let v = touch.view else { return true }
        if overlayVisible && (v.isDescendant(of: topBar) || v.isDescendant(of: bottomBar)) { return false }
        return true
    }

    @objc private func chooseMode() {
        let options: [(String, () -> Void)] = ReaderMode.all.map { m in
            ((m == mode ? "✓ " : "") + m.title, { [weak self] in self?.setMode(m) })
        }
        present(Theme.actionSheet(title: "Mode de lecture", from: modeButton, options: options), animated: true)
    }

    private func setMode(_ m: ReaderMode) {
        guard m != mode else { return }
        Settings.shared.readerMode = m
        let p = currentPage
        mode = m
        buildCollectionView()
        view.bringSubviewToFront(messageLabel)
        pendingPage = p
        view.setNeedsLayout()
    }

    @objc private func sliderChanged() {
        let p = Int(slider.value.rounded())
        pageLabel.text = "\(p + 1) / \(pages.count)"
        if p != currentPage { scrollTo(p, animated: false) }
    }

    // MARK: Interface

    private func toggleOverlay() {
        overlayVisible.toggle()
        UIView.animate(withDuration: 0.2) {
            self.topBar.alpha = self.overlayVisible ? 1 : 0
            self.bottomBar.alpha = self.overlayVisible ? 1 : 0
            self.setNeedsStatusBarAppearanceUpdate()
        }
    }

    private func updateOverlay() {
        titleLabel.text = "\(manga.title)\n\(chapters[index].label)"
        prevButton.isEnabled = index > 0
        nextButton.isEnabled = index < chapters.count - 1
        updatePageUI()
    }

    private func updatePageUI() {
        pageLabel.text = pages.isEmpty ? "" : "\(currentPage + 1) / \(pages.count)"
        slider.minimumValue = 0
        slider.maximumValue = Float(max(pages.count - 1, 1))
        slider.isEnabled = pages.count > 1
        if !slider.isTracking { slider.value = Float(currentPage) }
    }

    private func toast(_ text: String) {
        toastLabel.text = text
        let s = toastLabel.intrinsicContentSize
        let w = min(s.width + 40, view.bounds.width - 40)
        toastLabel.frame = CGRect(x: (view.bounds.width - w) / 2, y: view.bounds.height * 0.42, width: w, height: 44)
        toastLabel.layer.removeAllAnimations()
        toastLabel.alpha = 1
        UIView.animate(withDuration: 0.4, delay: 1.2, options: [], animations: {
            self.toastLabel.alpha = 0
        }, completion: nil)
    }

    // MARK: Collection view

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return pages.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let i = indexPath.item
        if mode == .vertical {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: WebtoonCell.reuseId, for: indexPath) as! WebtoonCell
            let gen = loadGeneration
            cell.configure(url: pages[i], targetWidth: webtoonTargetWidth, referer: pageReferer) { [weak self] img in
                guard let self = self, gen == self.loadGeneration else { return }
                self.imageLoaded(img, at: i)
            }
            return cell
        }
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PageCell.reuseId, for: indexPath) as! PageCell
        cell.configure(url: pages[i], targetWidth: pagedTargetWidth, referer: pageReferer)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let b = collectionView.bounds.size
        guard b.width > 0, b.height > 0 else { return CGSize(width: 1, height: 1) }
        if mode == .vertical {
            return CGSize(width: b.width, height: round(b.width * (ratios[indexPath.item] ?? 1.45)))
        }
        return b
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === collectionView, !pages.isEmpty, pendingPage == nil, !changingChapter else { return }
        var p: Int?
        if mode == .vertical,
           scrollView.contentOffset.y + scrollView.bounds.height >= scrollView.contentSize.height - 4 {
            p = pages.count - 1
        } else {
            let center = CGPoint(x: collectionView.bounds.midX, y: collectionView.bounds.midY)
            p = collectionView.indexPathForItem(at: center)?.item
        }
        if let p = p, p != currentPage { pageChanged(p) }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard scrollView === collectionView, !pages.isEmpty else { return }
        let o = scrollView.contentOffset
        let size = scrollView.contentSize
        let b = scrollView.bounds.size
        let pull: CGFloat = 70
        if mode == .vertical {
            if o.y > size.height - b.height + pull { goNextChapter() }
            else if o.y < -pull, currentPage == 0 { goPrevChapter(toEnd: true) }
        } else {
            let maxX = size.width - b.width
            let pastEnd = (mode == .pagedRTL) ? (o.x < -pull) : (o.x > maxX + pull)
            let pastStart = (mode == .pagedRTL) ? (o.x > maxX + pull) : (o.x < -pull)
            if pastEnd, currentPage == pages.count - 1 { goNextChapter() }
            else if pastStart, currentPage == 0 { goPrevChapter(toEnd: true) }
        }
    }
}
