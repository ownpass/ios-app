import OwnPassCore
import SwiftUI

/// The icon of the website of an item, and the icon of its type until that is there or without one.
struct TypeTile: View {
    let type: String
    var icons: SiteIcons?
    var url = ""
    @State private var image: UIImage?

    init(type: String, icons: SiteIcons? = nil, url: String = "") {
        self.type = type
        self.icons = icons
        self.url = url
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(width: 24, height: 24)
            } else {
                Image(systemName: typeSymbol(type)).foregroundStyle(Color.opNavy)
            }
        }
        .frame(width: 40, height: 40)
        .background(Color.porcelain, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
        // The row may be reused for another item.
        .task(id: url) {
            image = nil
            guard !url.isEmpty, let data = await icons?.load(url), let found = UIImage(data: data),
                  found.size.width <= 1024, found.size.height <= 1024
            else { return }
            image = found
        }
    }
}
