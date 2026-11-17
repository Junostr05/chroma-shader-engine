import CoreGraphics

struct Insets: Hashable {
    var top: CGFloat = 0
    var left: CGFloat = 0
    var bottom: CGFloat = 0
    var right: CGFloat = 0
}

/// A device the drawn area can be shown as: its size in points and its safe-area insets.
struct DeviceProfile: Identifiable, Hashable {
    var name: String
    var width: CGFloat              // points, held upright
    var height: CGFloat
    var isTablet: Bool
    /// Screen pixels per point; a shader's `scale` is a share of this.
    var nativeScale: CGFloat
    var portraitInsets: Insets
    var landscapeInsets: Insets
    var id: String { name }

    static let all: [DeviceProfile] = [
        DeviceProfile(name: "iPhone 17 Pro", width: 402, height: 874, isTablet: false, nativeScale: 3,
                      portraitInsets: Insets(top: 62, left: 0, bottom: 34, right: 0),
                      landscapeInsets: Insets(top: 0, left: 62, bottom: 21, right: 62)),
        DeviceProfile(name: "iPhone SE", width: 375, height: 667, isTablet: false, nativeScale: 2,
                      portraitInsets: Insets(top: 20, left: 0, bottom: 0, right: 0),
                      landscapeInsets: Insets()),
        DeviceProfile(name: "iPad Pro 11\"", width: 834, height: 1194, isTablet: true, nativeScale: 2,
                      portraitInsets: Insets(top: 24, left: 0, bottom: 20, right: 0),
                      landscapeInsets: Insets(top: 24, left: 0, bottom: 20, right: 0)),
    ]

    func size(landscape: Bool) -> CGSize {
        landscape ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    func insets(landscape: Bool) -> Insets { landscape ? landscapeInsets : portraitInsets }
}
