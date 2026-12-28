import SwiftUI

struct PortfolioView: View {
    @Environment(API.self) private var api
    @Environment(Routes.self) private var route

    var body: some View {
        @Bindable var route = route
        ScrollView {
            if let portfolio = api.catalogData.value {
                LazyVStack(spacing: 18) {
                    ForEach(portfolio.products) { product in
                        ProductCard(product: product)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .ready("portfolio")
                if portfolio.products.isEmpty {
                    ContentUnavailableView("暂无作品", systemImage: "gamecontroller")
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("作品集")
        .loading(api.catalogData) { refresh in try await api.catalog(refresh: refresh) }
        .sheet(item: $route.gallery) { item in
            Gallery(product: item.product, selection: item.id)
        }
    }
}

struct GallerySelection: Identifiable {
    let product: Product
    let id: String
}

private struct ProductCard: View {
    let product: Product
    @Environment(API.self) private var api
    @Environment(Routes.self) private var route

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                if let icon = ServiceURL.asset(product.icon) {
                    api.images.thumbnail(icon)
                        .frame(width: 46, height: 46).clipShape(.rect(cornerRadius: 11))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(product.displayName).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(product.genre).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if let start = product.start {
                    Text(start).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        .accessibilityLabel("立项时间 \(start)")
                }
            }
            .padding(.horizontal, 16)
            Text(product.intro).font(.subheadline).lineSpacing(3)
                .padding(.horizontal, 16)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(product.images) { shot in
                        Button {
                            route.gallery = GallerySelection(product: product, id: shot.id)
                        } label: {
                            api.images.thumbnail(ServiceURL.asset(shot.preview ?? shot.src),
                                                 fallback: ServiceURL.asset(shot.src))
                                .frame(width: shot.previewWidth, height: 206)
                                .background(.quaternary)
                                .clipShape(.rect(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(shot.alt ?? "查看截图")
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            if !product.tags.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { platforms }
                    VStack(alignment: .leading, spacing: 10) { platforms }
                }
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 16)
            }
        }
        .padding(.vertical, 18)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
    }

    private var platforms: some View {
        ForEach(product.tags, id: \.self) { tag in
            let key = String(tag.prefix { $0 != ":" })
            let name = ["googleplay": "Google Play", "wechat": "微信小游戏", "douyin": "抖音小游戏"][key] ?? key
            if tag.hasSuffix(":0") {
                Text("\(name) · 计划上架").foregroundStyle(.secondary)
            } else if let url = destination(for: key) {
                Link(destination: url) {
                    HStack(spacing: 3) {
                        Text(name)
                        Image(systemName: key == "googleplay" ? "arrow.up.right" : "qrcode").font(.caption)
                    }.fixedSize()
                }
            } else {
                Text(name).foregroundStyle(.secondary).fixedSize()
            }
        }
    }

    private func destination(for platform: String) -> URL? {
        switch platform {
        case "wechat": return ServiceURL.asset(product.qr)
        case "douyin": return ServiceURL.asset(product.douyinQr)
        default:
            guard let link = product.link, let url = URL(string: link), url.scheme == "https" else { return nil }
            return url
        }
    }
}

private extension Product.Screenshot {
    var previewWidth: CGFloat {
        min(300, max(86, 206 * CGFloat(width ?? 1) / CGFloat(max(height ?? 2, 1))))
    }
}

private struct Gallery: View {
    @Environment(API.self) private var api
    let product: Product
    @State var selection: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TabView(selection: $selection) {
                ForEach(product.images) { shot in
                    VStack(spacing: 12) {
                        api.images.thumbnail(ServiceURL.asset(shot.src))
                        if let alt = shot.alt { Text(alt).font(.footnote).padding(.horizontal) }
                    }.padding(.bottom, 52).tag(shot.id)
                }
            }
            .tabViewStyle(.page)
            .navigationTitle(product.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
            .ready("gallery")
        }.preferredColorScheme(.dark)
    }
}

struct PortfolioImages {
    let cache: PortfolioCache
    let versions: [String: String]

    func thumbnail(_ url: URL?, fallback: URL? = nil) -> some View {
        let files = [url, fallback == url ? nil : fallback].compactMap { PortfolioFile($0, versions: versions) }
        return PortfolioImage(cache: cache, files: files).id(files)
    }
}

private struct PortfolioImage: View {
    let cache: PortfolioCache
    let files: [PortfolioFile]
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let current = image ?? files.first.flatMap(cache.cachedImage) {
                Image(uiImage: current).resizable().scaledToFit()
            }
            else { Image(systemName: "photo").foregroundStyle(.secondary) }
        }.task {
            guard image == nil else { return }
            for file in files {
                guard !Task.isCancelled else { return }
                if let result = try? await cache.image(file) {
                    image = result
                    return
                }
            }
        }
    }
}
