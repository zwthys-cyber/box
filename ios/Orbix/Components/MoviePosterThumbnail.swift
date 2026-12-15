import SwiftUI
import UIKit

/// Plain poster placeholder; the old circular state icon is deliberately absent.
struct MoviePosterThumbnail: View {
    let url: URL?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(.secondarySystemFill)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .frame(width: 60, height: 90)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
        .task(id: url) {
            image = nil
            guard let url else { return }
            if let cached = ImageCache.shared.get(url.absoluteString) {
                image = cached
                return
            }
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                try Task.checkCancellation()
                guard let response = response as? HTTPURLResponse, (200...299).contains(response.statusCode),
                      let original = UIImage(data: data) else { return }
                let resized = original.preparingThumbnail(of: CGSize(width: 180, height: 270)) ?? original
                ImageCache.shared.set(url.absoluteString, image: resized)
                image = resized
            } catch { /* Keep the neutral placeholder when artwork is unavailable. */ }
        }
    }
}
