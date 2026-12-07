// The colours of a diff's text by its language (docs/adr/0288-the-diff-is-coloured-by-its-language.md,
// docs/ux/macos-conventions.md, "The colours of a diff's text").

import AppKit
import CGitDesk

/// The colour of the text of each scope of a diff's language: GitHub Desktop's `--syntax-*` colour
/// of that kind of token for the light and for the dark appearance (`.cm-s-default` of
/// `app/styles/ui/_diff.scss`, `app/styles/_variables.scss` and `app/styles/themes/_dark.scss` in
/// `desktop/desktop`), and with Increase Contrast one darker in the light appearance and lighter in
/// the dark, as far as 7:1 against the text's background and the tint of a line added or removed.
enum DiffSyntax {
    /// A colour of each appearance, as 0xRRGGBB.
    private struct Shades {
        let light: UInt32
        let dark: UInt32
        let lightContrast: UInt32
        let darkContrast: UInt32
    }

    /// The colour of `scope`.
    static func color(_ scope: gd_SyntaxScope) -> NSColor {
        let index = Int(scope.rawValue)
        return index < colors.count ? colors[index] : .labelColor
    }

    /// The colours by `gd_SyntaxScope`, in the order of its cases.
    private static let colors: [NSColor] = [
        // keyword: --syntax-keyword-color
        Shades(light: 0xD73A49, dark: 0xF97583, lightContrast: 0x902731, darkContrast: 0xFBA4AD),
        // string: --syntax-string-color
        Shades(light: 0x032F62, dark: 0xFFAB70, lightContrast: 0x032F62, darkContrast: 0xFFAB70),
        // comment: --syntax-comment-color
        Shades(light: 0x6A737D, dark: 0x959DA5, lightContrast: 0x494F56, darkContrast: 0xB7BCC2),
        // type: --syntax-type-color
        Shades(light: 0xD73A49, dark: 0xF97583, lightContrast: 0x902731, darkContrast: 0xFBA4AD),
        // function: --syntax-variable-color, which a function's name has
        Shades(light: 0x6F42C1, dark: 0xB392F0, lightContrast: 0x5D37A2, darkContrast: 0xC8B1F4),
        // constant: --syntax-atom-color
        Shades(light: 0x005CC5, dark: 0x79B8FF, lightContrast: 0x004BA2, darkContrast: 0x88C0FF),
        // property: --syntax-atom-color, which a property of CSS has
        Shades(light: 0x005CC5, dark: 0x79B8FF, lightContrast: 0x004BA2, darkContrast: 0x88C0FF),
        // attribute: --syntax-attribute-color
        Shades(light: 0x6F42C1, dark: 0xB392F0, lightContrast: 0x5D37A2, darkContrast: 0xC8B1F4),
        // tag: --syntax-tag-color
        Shades(light: 0x22863A, dark: 0x34D058, lightContrast: 0x175A27, darkContrast: 0x4AD56A),
        // link: --syntax-link-color
        Shades(light: 0x032F62, dark: 0x79B8FF, lightContrast: 0x032F62, darkContrast: 0x88C0FF),
        // heading: --syntax-header-color
        Shades(light: 0x0000FF, dark: 0xF97583, lightContrast: 0x0000FF, darkContrast: 0xFBA4AD),
        // quote: --syntax-quote-color
        Shades(light: 0x1A7E31, dark: 0x34D058, lightContrast: 0x135B23, darkContrast: 0x4AD56A),
    ].map(dynamic)

    /// A colour that follows the appearance and Increase Contrast.
    private static func dynamic(_ shades: Shades) -> NSColor {
        NSColor(name: nil) { appearance in
            let shade: UInt32 = switch appearance.bestMatch(from: [
                .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
            ]) {
            case .darkAqua?: shades.dark
            case .accessibilityHighContrastAqua?: shades.lightContrast
            case .accessibilityHighContrastDarkAqua?: shades.darkContrast
            default: shades.light
            }
            return NSColor(srgbRed: CGFloat(shade >> 16 & 0xFF) / 255, green: CGFloat(shade >> 8 & 0xFF) / 255,
                           blue: CGFloat(shade & 0xFF) / 255, alpha: 1)
        }
    }
}
