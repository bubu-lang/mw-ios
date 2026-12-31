import SwiftUI

// Leave one-finger drags to the surrounding album and detail scroll view
// until the photo has actually been enlarged.
private final class PhotoScrollView: UIScrollView {
    private var lastSize = CGSize.zero
    weak var photo: UIImageView?

    override func layoutSubviews() {
        super.layoutSubviews()
        guard lastSize != bounds.size else { return }
        lastSize = bounds.size
        setZoomScale(1, animated: false)
        photo?.frame = CGRect(origin: .zero, size: lastSize)
        contentSize = lastSize
    }
}

@MainActor
struct ZoomImage: UIViewRepresentable {
    let image: UIImage

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = PhotoScrollView()
        scroll.delegate = context.coordinator
        scroll.maximumZoomScale = 5
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.panGestureRecognizer.isEnabled = false
        let imageView = context.coordinator.imageView
        imageView.contentMode = .scaleAspectFit
        imageView.image = image
        scroll.photo = imageView
        scroll.addSubview(imageView)
        let doubleTap = UITapGestureRecognizer(target: context.coordinator,
                                               action: #selector(Coordinator.zoom(_:)))
        doubleTap.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(doubleTap)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        if context.coordinator.imageView.image !== image {
            scroll.setZoomScale(1, animated: false)
            context.coordinator.imageView.image = image
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate {
        let imageView = UIImageView()

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            scrollView.panGestureRecognizer.isEnabled = scrollView.zoomScale > 1
        }

        @objc func zoom(_ sender: UITapGestureRecognizer) {
            guard let scroll = sender.view as? UIScrollView else { return }
            if scroll.zoomScale > 1 {
                scroll.setZoomScale(1, animated: true)
            } else {
                let point = sender.location(in: imageView)
                let width = scroll.bounds.width / 2.5
                let height = scroll.bounds.height / 2.5
                scroll.zoom(to: CGRect(x: point.x - width / 2, y: point.y - height / 2,
                                       width: width, height: height), animated: true)
            }
        }
    }
}
