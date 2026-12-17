import SwiftUI
import UIKit

/// 通用幻灯片加载视图：支持缩略图与保留全屏旋转自适应的无损双指/双击缩放画布
struct DeckSlideImage: View {
    let url: String
    var zoomEnabled: Bool = false
    var contentMode: ContentMode = .fit
    var onSingleTap: (() -> Void)? = nil

    @State private var loadedImage: UIImage?
    @State private var loadFailed = false

    var body: some View {
        ZStack {
            Color.black
            if let loadedImage {
                if zoomEnabled {
                    SlideZoomContainer(image: loadedImage, onSingleTap: onSingleTap)
                } else {
                    Image(uiImage: loadedImage)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                }
            } else if loadFailed {
                VStack(spacing: 10) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 24))
                    Text("幻灯片加载失败")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(.white.opacity(0.75))
                .contentShape(Rectangle())
                .onTapGesture { onSingleTap?() }
            } else {
                ProgressView()
                    .tint(.white)
                    .contentShape(Rectangle())
                    .onTapGesture { onSingleTap?() }
            }
        }
        .task(id: url) {
            loadedImage = nil
            loadFailed = false
            do {
                loadedImage = try await SlideImageVault.shared.image(for: url)
            } catch {
                loadFailed = true
            }
        }
    }
}

/// 保持横竖屏旋转时自适应容器且无黑边冲突的 UIKit 缩放滚动容器
final class SlideZoomCanvas: UIScrollView, UIScrollViewDelegate {
    private let slideView = UIImageView()
    private var currentImage: UIImage?
    private var previousBoundsSize: CGSize = .zero
    private var lastReportedZoomed = false
    private var singleTapHandler: (() -> Void)?
    private var zoomStateHandler: ((Bool) -> Void)?

    var isZoomed: Bool {
        zoomScale > 1.02
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        contentInsetAdjustmentBehavior = .never
        minimumZoomScale = 1.0
        maximumZoomScale = 4.5
        bounces = false
        alwaysBounceHorizontal = false
        alwaysBounceVertical = false
        bouncesZoom = true
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        backgroundColor = .black

        slideView.contentMode = .scaleAspectFit
        slideView.backgroundColor = .black
        addSubview(slideView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        addGestureRecognizer(singleTap)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(image: UIImage, onSingleTap: (() -> Void)?, onZoomStateChanged: ((Bool) -> Void)? = nil) {
        singleTapHandler = onSingleTap
        zoomStateHandler = onZoomStateChanged
        if currentImage !== image {
            currentImage = image
            slideView.image = image
            relayoutForCurrentBounds()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        if abs(bounds.width - previousBoundsSize.width) > 0.5 || abs(bounds.height - previousBoundsSize.height) > 0.5 {
            previousBoundsSize = bounds.size
            relayoutForCurrentBounds()
        } else {
            applyCenterInsets()
        }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        slideView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        bounces = isZoomed
        applyCenterInsets()
        notifyZoomStateIfChanged()
    }

    private func notifyZoomStateIfChanged() {
        let zoomedNow = isZoomed
        if zoomedNow != lastReportedZoomed {
            lastReportedZoomed = zoomedNow
            zoomStateHandler?(zoomedNow)
        }
    }

    private func relayoutForCurrentBounds() {
        guard let image = currentImage, bounds.width > 0, bounds.height > 0 else { return }
        if zoomScale != 1.0 {
            setZoomScale(1.0, animated: false)
        }
        bounces = false
        let targetSize = aspectFitSize(for: image.size, inside: bounds.size)
        slideView.frame = CGRect(origin: .zero, size: targetSize)
        contentSize = targetSize
        applyCenterInsets()
        contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
        notifyZoomStateIfChanged()
    }

    private func applyCenterInsets() {
        let horizontal = max((bounds.width - contentSize.width) * 0.5, 0)
        let vertical = max((bounds.height - contentSize.height) * 0.5, 0)
        contentInset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
    }

    private func aspectFitSize(for imageSize: CGSize, inside containerSize: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return containerSize }
        let ratio = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
        return CGSize(width: floor(imageSize.width * ratio), height: floor(imageSize.height * ratio))
    }

    @objc private func handleSingleTap() {
        singleTapHandler?()
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        if zoomScale > 1.05 {
            setZoomScale(1.0, animated: true)
            return
        }
        let point = gesture.location(in: slideView)
        let scale: CGFloat = 2.2
        let zoomWidth = bounds.width / scale
        let zoomHeight = bounds.height / scale
        let maxX = max(0, slideView.bounds.width - zoomWidth)
        let maxY = max(0, slideView.bounds.height - zoomHeight)
        let targetX = min(max(0, point.x - zoomWidth * 0.5), maxX)
        let targetY = min(max(0, point.y - zoomHeight * 0.5), maxY)
        zoom(to: CGRect(x: targetX, y: targetY, width: zoomWidth, height: zoomHeight), animated: true)
    }
}

struct SlideZoomContainer: UIViewRepresentable {
    let image: UIImage
    var onSingleTap: (() -> Void)?

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SlideZoomCanvas, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 240))
    }

    func makeUIView(context: Context) -> SlideZoomCanvas {
        let canvas = SlideZoomCanvas()
        canvas.update(image: image, onSingleTap: onSingleTap)
        return canvas
    }

    func updateUIView(_ uiView: SlideZoomCanvas, context: Context) {
        uiView.update(image: image, onSingleTap: onSingleTap)
    }
}

/// 单页幻灯片原生容器：直接托管 SlideZoomCanvas，支持左右手势划页、双指缩放与单击隐藏/唤醒控制栏
final class SlidePageItemController: UIViewController {
    let pageIndex: Int
    let url: String
    var onSingleTap: (() -> Void)?
    var onZoomStateChanged: ((Bool) -> Void)?

    let canvas = SlideZoomCanvas()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let errorStack = UIStackView()
    private var bgTap: UITapGestureRecognizer?
    private var fetchTask: Task<Void, Never>?

    init(
        pageIndex: Int,
        url: String,
        onSingleTap: (() -> Void)?,
        onZoomStateChanged: ((Bool) -> Void)?
    ) {
        self.pageIndex = pageIndex
        self.url = url
        self.onSingleTap = onSingleTap
        self.onZoomStateChanged = onZoomStateChanged
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        fetchTask?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        canvas.frame = view.bounds
        canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        canvas.isHidden = true
        view.addSubview(canvas)

        spinner.color = .white
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])

        let errorLabel = UILabel()
        errorLabel.text = "幻灯片加载失败"
        errorLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        errorLabel.textColor = UIColor.white.withAlphaComponent(0.75)

        var retryConfig = UIButton.Configuration.filled()
        retryConfig.title = "点击重试"
        retryConfig.baseBackgroundColor = UIColor.white.withAlphaComponent(0.16)
        retryConfig.baseForegroundColor = .white
        retryConfig.cornerStyle = .capsule
        let retryBtn = UIButton(configuration: retryConfig)
        retryBtn.addTarget(self, action: #selector(retryLoad), for: .touchUpInside)

        errorStack.axis = .vertical
        errorStack.alignment = .center
        errorStack.spacing = 10
        errorStack.isHidden = true
        errorStack.translatesAutoresizingMaskIntoConstraints = false
        errorStack.addArrangedSubview(errorLabel)
        errorStack.addArrangedSubview(retryBtn)
        view.addSubview(errorStack)
        NSLayoutConstraint.activate([
            errorStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            errorStack.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleBackgroundTap))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
        bgTap = tap

        loadSlide()
    }

    @objc private func handleBackgroundTap() {
        onSingleTap?()
    }

    @objc private func retryLoad() {
        loadSlide()
    }

    private func loadSlide() {
        fetchTask?.cancel()
        errorStack.isHidden = true
        canvas.isHidden = true
        bgTap?.isEnabled = true
        spinner.startAnimating()

        let targetURL = url
        fetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let image = try await SlideImageVault.shared.image(for: targetURL)
                guard !Task.isCancelled else { return }
                self.spinner.stopAnimating()
                self.canvas.isHidden = false
                self.bgTap?.isEnabled = false
                self.canvas.update(
                    image: image,
                    onSingleTap: { [weak self] in self?.onSingleTap?() },
                    onZoomStateChanged: { [weak self] zoomed in self?.onZoomStateChanged?(zoomed) }
                )
            } catch {
                guard !Task.isCancelled else { return }
                self.spinner.stopAnimating()
                self.errorStack.isHidden = false
            }
        }
    }
}

private final class EmptySlidePlaceholderController: UIViewController {
    var onSingleTap: (() -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        view.addGestureRecognizer(tap)
    }

    @objc private func handleTap() {
        onSingleTap?()
    }
}

/// 原生横向分页滑动容器：
/// - 未缩放时支持直接在 PPT 画面上左右手指拖动翻页（120Hz 跟手交互）
/// - 放大后自动锁定外层翻页滚动，保证双指/单指自由平移查看公式与细节，缩回 1x 立即恢复划页
struct DeckPagerView: UIViewControllerRepresentable {
    let urls: [String]
    @Binding var currentIndex: Int
    var onSingleTap: (() -> Void)?

    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController: UIPageViewController, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 240))
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pager = UIPageViewController(
            transitionStyle: .scroll,
            navigationOrientation: .horizontal,
            options: [.interPageSpacing: 16]
        )
        pager.view.backgroundColor = .black
        pager.view.clipsToBounds = true
        pager.dataSource = context.coordinator
        pager.delegate = context.coordinator
        context.coordinator.pager = pager
        context.coordinator.urls = urls

        let initialVC = context.coordinator.makeInitialController(requestedIndex: currentIndex)
        pager.setViewControllers([initialVC], direction: .forward, animated: false)
        context.coordinator.setPagingScrollEnabled(urls.count > 1)
        return pager
    }

    func updateUIViewController(_ pager: UIPageViewController, context: Context) {
        let coord = context.coordinator
        coord.parent = self

        let urlsChanged = coord.urls != urls
        if urlsChanged {
            coord.urls = urls
            coord.pendingSwipeIndex = nil
            let clamped = urls.isEmpty ? 0 : min(max(0, currentIndex), urls.count - 1)
            let targetVC = coord.makeInitialController(requestedIndex: clamped)
            pager.setViewControllers([targetVC], direction: .forward, animated: false)
            coord.setPagingScrollEnabled(urls.count > 1)
            return
        }

        guard !urls.isEmpty, !coord.isDragging else { return }
        let clamped = min(max(0, currentIndex), urls.count - 1)
        let activePage = pager.viewControllers?.first as? SlidePageItemController
        if let pending = coord.pendingSwipeIndex {
            if clamped == pending {
                coord.pendingSwipeIndex = nil
            } else if activePage?.pageIndex == pending {
                return
            } else {
                coord.pendingSwipeIndex = nil
            }
        }
        if activePage?.pageIndex != clamped {
            let previousIndex = activePage?.pageIndex ?? clamped
            let direction: UIPageViewController.NavigationDirection = clamped >= previousIndex ? .forward : .reverse
            let animated = abs(clamped - previousIndex) == 1
            if let nextVC = coord.makePageController(at: clamped) {
                pager.setViewControllers([nextVC], direction: direction, animated: animated)
                coord.setPagingScrollEnabled(urls.count > 1)
            }
        } else if let activePage {
            activePage.onSingleTap = onSingleTap
        }
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: DeckPagerView
        var urls: [String] = []
        weak var pager: UIPageViewController?
        var isDragging = false
        var pendingSwipeIndex: Int?

        init(parent: DeckPagerView) {
            self.parent = parent
        }

        func setPagingScrollEnabled(_ enabled: Bool) {
            guard let pager else { return }
            let scroll = pager.view.subviews.first(where: { $0 is UIScrollView }) as? UIScrollView
            scroll?.isScrollEnabled = enabled && urls.count > 1
        }

        func makeInitialController(requestedIndex: Int) -> UIViewController {
            if urls.isEmpty {
                let placeholder = EmptySlidePlaceholderController()
                placeholder.onSingleTap = { [weak self] in self?.parent.onSingleTap?() }
                return placeholder
            }
            let clamped = min(max(0, requestedIndex), urls.count - 1)
            return makePageController(at: clamped) ?? EmptySlidePlaceholderController()
        }

        func makePageController(at index: Int) -> SlidePageItemController? {
            guard urls.indices.contains(index) else { return nil }
            let item = SlidePageItemController(
                pageIndex: index,
                url: urls[index],
                onSingleTap: { [weak self] in
                    self?.parent.onSingleTap?()
                },
                onZoomStateChanged: { [weak self] zoomed in
                    guard let self,
                          let current = self.pager?.viewControllers?.first as? SlidePageItemController,
                          current.pageIndex == index else {
                        return
                    }
                    self.setPagingScrollEnabled(!zoomed)
                }
            )
            return item
        }

        func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
            guard let current = viewController as? SlidePageItemController else { return nil }
            return makePageController(at: current.pageIndex - 1)
        }

        func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
            guard let current = viewController as? SlidePageItemController else { return nil }
            return makePageController(at: current.pageIndex + 1)
        }

        func pageViewController(_ pageViewController: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) {
            isDragging = true
        }

        func pageViewController(
            _ pageViewController: UIPageViewController,
            didFinishAnimating finished: Bool,
            previousViewControllers: [UIViewController],
            transitionCompleted completed: Bool
        ) {
            isDragging = false
            guard completed,
                  let active = pageViewController.viewControllers?.first as? SlidePageItemController else {
                return
            }
            setPagingScrollEnabled(!active.canvas.isZoomed)
            let newIdx = active.pageIndex
            if parent.currentIndex != newIdx {
                pendingSwipeIndex = newIdx
                DispatchQueue.main.async {
                    self.parent.currentIndex = newIdx
                }
            } else {
                pendingSwipeIndex = nil
            }
            prefetchNeighbors(around: newIdx)
        }

        private func prefetchNeighbors(around index: Int) {
            let candidateIndices = [index - 1, index + 1, index + 2].filter { urls.indices.contains($0) }
            let prefetchURLs = candidateIndices.map { urls[$0] }
            guard !prefetchURLs.isEmpty else { return }
            Task {
                await SlideImageVault.shared.warmUp(prefetchURLs)
            }
        }
    }
}
