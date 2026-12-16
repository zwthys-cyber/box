import SwiftUI
import UIKit

/// Plain poster placeholder; the old circular state icon is deliberately absent.
struct MoviePosterThumbnail: View {
    let url: URL?
    var width: CGFloat = 60
    var height: CGFloat = 90
    private var pixelWidth: Int { width > 100 ? 420 : 180 }
    private var cacheKey: String { (url?.absoluteString ?? "none") + "#poster-" + String(pixelWidth) }
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(.secondarySystemFill)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
        .task(id: cacheKey) {
            image = nil
            guard let url else { return }
            if let cached = ImageCache.shared.get(cacheKey) {
                image = cached
                return
            }
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                try Task.checkCancellation()
                guard let response = response as? HTTPURLResponse, (200...299).contains(response.statusCode),
                      let original = UIImage(data: data) else { return }
                let resized = original.preparingThumbnail(of: CGSize(width: CGFloat(pixelWidth), height: CGFloat(pixelWidth) * 1.5)) ?? original
                ImageCache.shared.set(cacheKey, image: resized)
                image = resized
            } catch { /* Keep the neutral placeholder when artwork is unavailable. */ }
        }
    }
}
