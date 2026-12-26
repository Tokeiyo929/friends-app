import SwiftUI

struct ArticleFigure: View {
    let cache: BlogCache
    let file: BlogFile?
    @State private var image: UIImage?
    @State private var failed = false
    @State private var enlarged = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let image = image ?? file.flatMap(cache.cachedImage) {
                Button { enlarged = true } label: {
                    Image(uiImage: image).resizable().scaledToFit()
                        .clipShape(.rect(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("放大文章配图")
                .fullScreenCover(isPresented: $enlarged) {
                    ZoomableImage(image: image)
                        .ignoresSafeArea()
                        .background(.black)
                        .overlay(alignment: .topTrailing) {
                            Button("关闭", systemImage: "xmark.circle.fill") { enlarged = false }
                                .labelStyle(.iconOnly).font(.title).foregroundStyle(.white, .black.opacity(0.6))
                                .padding()
                        }
                        .preferredColorScheme(.dark)
                }
            } else if file == nil {
                Image(systemName: "photo").foregroundStyle(.secondary)
            } else if failed {
                Button("图片加载失败，点此重试", systemImage: "arrow.clockwise") { attempt += 1 }
                    .frame(minHeight: 64)
            } else {
                ProgressView().frame(minHeight: 80)
            }
        }
        .task(id: attempt) {
            guard image == nil, let file else { return }
            failed = false
            image = try? await cache.image(file)
            failed = image == nil && !Task.isCancelled
        }
    }
}

private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> Canvas {
        let canvas = Canvas()
        canvas.photo.image = image
        canvas.photo.contentMode = .scaleAspectFit
        canvas.addSubview(canvas.photo)
        canvas.delegate = canvas
        canvas.maximumZoomScale = 6
        canvas.contentInsetAdjustmentBehavior = .never
        let tap = UITapGestureRecognizer(target: canvas, action: #selector(Canvas.toggleZoom(_:)))
        tap.numberOfTapsRequired = 2
        canvas.addGestureRecognizer(tap)
        return canvas
    }

    func updateUIView(_ view: Canvas, context: Context) {}

    final class Canvas: UIScrollView, UIScrollViewDelegate {
        let photo = UIImageView()
        private var viewport = CGSize.zero

        override func layoutSubviews() {
            super.layoutSubviews()
            guard viewport != bounds.size, let image = photo.image else { return }
            viewport = bounds.size
            zoomScale = 1
            let scale = min(viewport.width / image.size.width, viewport.height / image.size.height)
            photo.frame = CGRect(origin: .zero, size: CGSize(width: image.size.width * scale, height: image.size.height * scale))
            contentSize = photo.bounds.size
            scrollViewDidZoom(self)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { photo }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            photo.center = CGPoint(x: max(contentSize.width, bounds.width) / 2,
                                   y: max(contentSize.height, bounds.height) / 2)
        }

        @objc func toggleZoom(_ tap: UITapGestureRecognizer) {
            if zoomScale > 1 { setZoomScale(1, animated: true); return }
            let point = tap.location(in: photo)
            let size = CGSize(width: bounds.width / 3, height: bounds.height / 3)
            zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                            width: size.width, height: size.height), animated: true)
        }
    }
}
