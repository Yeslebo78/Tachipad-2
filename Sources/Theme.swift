import UIKit

enum Theme {
    static let background = UIColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1)
    static let surface = UIColor(red: 0.12, green: 0.12, blue: 0.14, alpha: 1)
    static let surface2 = UIColor(red: 0.18, green: 0.18, blue: 0.21, alpha: 1)
    static let accent = UIColor(red: 0.38, green: 0.56, blue: 1.0, alpha: 1)
    static let text = UIColor.white
    static let secondaryText = UIColor(white: 0.65, alpha: 1)
    static let readText = UIColor(white: 0.40, alpha: 1)

    static func applyAppearance() {
        let nav = UINavigationBar.appearance()
        nav.barStyle = .black
        nav.isTranslucent = false
        nav.barTintColor = surface
        nav.tintColor = accent
        nav.titleTextAttributes = [.foregroundColor: UIColor.white]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor.white]

        let tab = UITabBar.appearance()
        tab.barStyle = .black
        tab.isTranslucent = false
        tab.barTintColor = surface
        tab.tintColor = accent
        tab.unselectedItemTintColor = secondaryText

        UISwitch.appearance().onTintColor = accent
        UITextField.appearance(whenContainedInInstancesOf: [UISearchBar.self]).keyboardAppearance = .dark
    }

    static func styledButton(_ title: String, primary: Bool = false) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        b.layer.cornerRadius = 8
        b.backgroundColor = primary ? accent : surface2
        b.tintColor = .white
        b.setTitleColor(.white, for: .normal)
        b.setTitleColor(UIColor(white: 1, alpha: 0.35), for: .disabled)
        return b
    }

    /// Feuille d'actions compatible iPad (popover obligatoire sinon crash).
    static func actionSheet(title: String?, from source: UIView, options: [(String, () -> Void)]) -> UIAlertController {
        let a = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
        for (name, handler) in options {
            a.addAction(UIAlertAction(title: name, style: .default) { _ in handler() })
        }
        a.addAction(UIAlertAction(title: "Annuler", style: .cancel, handler: nil))
        a.popoverPresentationController?.sourceView = source
        a.popoverPresentationController?.sourceRect = source.bounds
        return a
    }
}

enum Grid {
    static let inset: CGFloat = 12
    static let spacing: CGFloat = 10

    static func itemSize(for width: CGFloat) -> CGSize {
        let minW: CGFloat = 130
        let avail = width - inset * 2
        let cols = max(2, Int((avail + spacing) / (minW + spacing)))
        let w = max(50, floor((avail - CGFloat(cols - 1) * spacing) / CGFloat(cols)))
        return CGSize(width: w, height: round(w * 1.45) + 40)
    }
}

/// Icônes dessinées en code (pas de SF Symbols sur iOS 12).
enum Icons {
    private static func make(_ draw: (CGContext) -> Void) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26))
        let img = renderer.image { ctx in
            UIColor.black.setStroke()
            UIColor.black.setFill()
            ctx.cgContext.setLineCap(.round)
            ctx.cgContext.setLineJoin(.round)
            draw(ctx.cgContext)
        }
        return img.withRenderingMode(.alwaysTemplate)
    }

    static let library: UIImage = make { c in
        c.setLineWidth(2)
        c.stroke(CGRect(x: 3, y: 4, width: 5, height: 18))
        c.stroke(CGRect(x: 10.5, y: 4, width: 5, height: 18))
        c.saveGState()
        c.translateBy(x: 17, y: 6.5)
        c.rotate(by: -0.28)
        c.stroke(CGRect(x: 0, y: 0, width: 5, height: 16.5))
        c.restoreGState()
    }

    static let browse: UIImage = make { c in
        c.setLineWidth(2.2)
        c.strokeEllipse(in: CGRect(x: 3, y: 3, width: 14, height: 14))
        c.setLineWidth(3)
        c.move(to: CGPoint(x: 15.5, y: 15.5))
        c.addLine(to: CGPoint(x: 23, y: 23))
        c.strokePath()
    }

    static let history: UIImage = make { c in
        c.setLineWidth(2)
        c.strokeEllipse(in: CGRect(x: 3, y: 3, width: 20, height: 20))
        c.move(to: CGPoint(x: 13, y: 7.5))
        c.addLine(to: CGPoint(x: 13, y: 13))
        c.addLine(to: CGPoint(x: 17, y: 16))
        c.strokePath()
    }

    static let settings: UIImage = make { c in
        c.setLineWidth(2)
        for (y, x) in [(7.0, 9.0), (13.0, 17.0), (19.0, 11.0)] {
            c.move(to: CGPoint(x: 3, y: y))
            c.addLine(to: CGPoint(x: 23, y: y))
            c.strokePath()
            c.fillEllipse(in: CGRect(x: x - 3, y: y - 3, width: 6, height: 6))
        }
    }
}
