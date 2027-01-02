//! Rules for every file: AppKit syntax the UIKit stand-ins cannot absorb.
use crate::rule::{Rule, text, with};

pub const RULES: &[Rule] = &[
    // The phone's motion is springs: short timed curves keep their length. Long ones, loops and Reduce Motion fallbacks stay.
    text(r"(?<![?] )[.]ease(?:In|Out|InOut)\(duration: (0[.][0-3][0-9]*)\)(?!\s*[.]repeat)", r".snappy(duration: \g<1>)"),
    // Every drawn corner follows its container's curve, never tighter than the Mac's radius.
    text(r"\bRoundedRectangle\(cornerRadius: (?!(?:[^\n]*\n){0,2}[^\n]*[.]strokeBorder)", "ConcentricRectangle.curve("),
    text(r"containerShape\(ConcentricRectangle[.]curve\(", "containerShape(RoundedRectangle(cornerRadius: "),
    // Declared as a RoundedRectangle, which a container shape or typed property requires.
    text(r"(: RoundedRectangle [{] )ConcentricRectangle[.]curve\(", r"\g<1>RoundedRectangle(cornerRadius: "),
    text(r"\b(\w*[sS]croll(?:View)?[?]?)[.]contentSize\b", r"\g<1>.nsContentSize"),
    with(r"\bproposal[.](width|height) *[?][?]", |m| format!("proposal.finite{} ??", if &m[1] == "width" { "Width" } else { "Height" })),
    text(r"\bCTLineCreateWithAttributedString\(", "AKCTLineCreate("),
    text(r"\bCTFramesetterCreateWithAttributedString\(", "AKCTFramesetterCreate("),
    text(r"\bCTTypesetterCreateWithAttributedString\(", "AKCTTypesetterCreate("),
    text(
        r"[.]applying\(\s*(?:NSImage[.]SymbolConfiguration|[.]init)\(\s*paletteColors:\s*",
        ".ak_applying(NSImage.SymbolConfiguration.ak_palette(",
    ),
    text(r"(?:NSImage[.]SymbolConfiguration|[.]init)\(\s*paletteColors:\s*", "NSImage.SymbolConfiguration.ak_palette("),
    text("(?m)^(@preconcurrency )?import AppKit$", "import AppKitShim"),
    text(r"\bAppKit[.]", "AppKitShim."),
    text(r"\[[.]withSecurityScope[^\]]*\]", "[]"),
    // UIKit declares these non-optional; AppKit declares them optional.
    text(r"\b(layer|textStorage|layoutManager|textContainer)\?(?=[.\[])", r"\g<1>"),
    text(r"\.selectedRange\(\)", ".nsSelectedRange()"),
    text(r"\.nextResponder", ".next"),
    text(r"(?<![.\w])nextResponder\b", "next"),
    text(r"\brenderer[.]nsImage\b", "renderer.uiImage"),
    text(r"guard let (\w+) = NSApp else [{] return (?:nil )?[}]", r"let \g<1>: NSApplication = NSApp"),
    text(r"[.]identifier[?][.]rawValue\b", ".identifier"),
    text("[.]window[?][.]screen[?][.]", ".window?.screen."),
    text(r"(let screen = )(\w+[.]screen)(?=\s*(?:,|else\b|\{))", r"\g<1>Optional(\g<2>)"),
    text("override var wantsUpdateLayer", "var wantsUpdateLayer"),
    text(r"(\blet \w+ = )(\w+[.]layer)(?=\s*(?:,|else\b|\{))", r"\g<1>Optional(\g<2>)"),
    text("(?<![A-Za-z_.])(textContainerInset)(?![A-Za-z_])", "nsTextContainerInset"),
    text("[.]textContainerInset(?![A-Za-z_])", ".nsTextContainerInset"),
    text(
        "(?<![A-Za-z_])((?:[a-zA-Z]*[tT]extView|[a-zA-Z]*[Ff]ield|search)[?]?)[.]delegate(?![A-Za-z_])",
        r"\g<1>.nsDelegate",
    ),
    text(r"\[[.]withSecurityScope\]", "[]"),
    text(r"(bookmarkData[(]\s*options: )[.]withSecurityScope", r"\g<1>[]"),
    text("[.]withSecurityScope", ".withoutUI"),
    text(
        r"((?:guard|if|,)\s+let )(textStorage|layoutManager|textContainer|layer)(?=\s*(?:,|else\b|\{))",
        r"\g<1>\g<2> = Optional(\g<2>)",
    ),
    text(
        r"(?m)((?:guard|if|,)\s+let \w+ = )(\w*[tT]extView\.(?:textStorage|layoutManager|textContainer))(?=\s*(?:,|else\b|\{|$))",
        r"\g<1>Optional(\g<2>)",
    ),
    text(
        r"override (func (?:draggingEntered|draggingUpdated|draggingExited|draggingEnded|prepareForDragOperation|performDragOperation|concludeDragOperation|wantsPeriodicDraggingUpdates|resize\(withOldSuperviewSize oldSize: NSSize\)\s*(?=[{])|__none__)\()",
        r"\g<1>",
    ),
    text(r"(?m)(@Entry var \w+: [^=\n]+\?)[ ]*$", r"\g<1> = nil"),
    text(r"(?<![.\w])selectedRange\(\)", "nsSelectedRange()"),
    text(
        "(?m)^import PhotosUI$",
        r"import PhotosUI
import _PhotosUI_SwiftUI",
    ),
    text(
        "(?m)^import AVKit$",
        r"import AVKit
import _AVKit_SwiftUI",
    ),
    text(
        "(?m)^import Translation$",
        r"import Translation
import _Translation_SwiftUI",
    ),
    text(r"(coordinator(?: _)?: )\(\)", r"\g<1>Coordinator"),
    text(r"\\.openSettings\b", r"\.nsOpenSettings"),
    text(r"(?<![.\w])ContentMode\b", "SwiftUI.ContentMode"),
    text("[.]screen[?][.]visibleFrame", ".screen.visibleFrame"),
    text("selectedValue[.]rangeValue", "selectedValue"),
    text(r"override func (view(?:Did|Will)(?:Appear|Disappear))\(\)", r"override func \g<1>(_ animated: Bool)"),
    text(r"super[.](view(?:Did|Will)(?:Appear|Disappear))\(\)", r"super.\g<1>(animated)"),
    text(r"override func viewDidLayout\(\)", "override func viewDidLayoutSubviews()"),
    text(r"super[.]viewDidLayout\(\)", "super.viewDidLayoutSubviews()"),
    text(r"(?s)guard let copy = event[.]cgEvent.*?return NSEvent\(cgEvent: copy\) [?][?] event", "return event"),
    text(r"[.]toggleStyle\([.]checkbox\)", ".toggleStyle(NSCheckboxToggleStyle())"),
    text(r"override func (accessibility[A-Z]\w*|isAccessibilityElement)\(", r"func nsa_\g<1>("),
    text(r"super[.]accessibilityChildren\(\)", "Optional<[Any]>.none"),
    text(r"super[.]accessibilityPerformPress\(\)", "false"),
    text(
        r"[.](accessibility(?:Children|Frame|PerformPress|ActionNames|IsIgnored|VisibleRows|Value|Rows|Role|Label|CustomActions|Parent|Help|Title|Identifier)|isAccessibilityElement)\(\)",
        r".nsa_\g<1>()",
    ),
    text(
        r"(?<![\w.])(accessibility(?:Children|Frame|PerformPress|ActionNames|IsIgnored|VisibleRows|Value|Rows|Role|Label|CustomActions|Parent|Help|Title|Identifier)|isAccessibilityElement)\(\)",
        r"nsa_\g<1>()",
    ),
    text(r"override var isOpaque: Bool [{] (\w+) [}]", r"override var isOpaque: Bool { get { \g<1> } set {} }"),
    text(
        r"let (\w+) = NSImage\(size: ([^\n]+)\)\s*\1[.]addRepresentation\((\w+)\)(?!\s*\1[.]alignmentRect)",
        r"let \g<1> = NSImage(representation: \g<3>, size: \g<2>)",
    ),
    text(r"\bNSValue\(size:", "NSValue(cgSize:"),
    text(r"\bNSValue\(point:", "NSValue(cgPoint:"),
    text(r"(?s)playerLayer[.]autoresizingMask = \[.*?\]", "_ = ()"),
    text(r"[.]withSymbolicTraits\(", ".nsWithSymbolicTraits("),
    text("progressIndicator[.]style = ", "progressIndicator.nsStyle = "),
    text(r"[.]buttonStyle\([.]link\)", ".buttonStyle(NSLinkButtonStyle())"),
    text(r"(_ control: )NSControl(,\s*textView:)", r"\g<1>UIControl\g<2>"),
    text(r"NSTextContainer\(\s*containerSize:", "NSTextContainer(size:"),
    text(r"(?<!Metrics)[.]containerSize\b", ".size"),
    text("for: [.]windowToolbar", "for: .navigationBar"),
    text(r"[.]gesture\(WindowDragGesture\(\)\)", ""),
    text(
        r"let image = NSImage\(size: (NSSize\([^)]*\))\)\s*image[.]lockFocus\(\)",
        r"let image = NSImage(size: \g<1>, flipped: true) { _ in",
    ),
    text(r"image[.]unlockFocus\(\)", "return true }"),
    text(r"image[.]size = (NSSize\([^)]*\))\s*return image", r"return image.ak_resized(to: \g<1>)"),
    text(r"\s*[.]windowResizeBehavior\([.]\w+\)", ""),
    text(r"window[.]toolbarStyle = [.]\w+", "_ = window"),
    text(
        r"(?s)private func centerWindow\(\) [{].*?\n        [}]\n",
        r"private func centerWindow() {}
",
    ),
    text("_ = textSystemPrewarmer[.]textContentStorage", "_ = textSystemPrewarmer.textStorage"),
    text(r"for: [.]window\)", "for: .navigation)"),
    text(r"\bNSFont[.]systemFontSize", "NSFont.macSystemFontSize"),
    text(r"\bNSFont[.]smallSystemFontSize", "NSFont.macSmallSystemFontSize"),
    text(r"field[.]isEditable = (\w+)", r"field.isEnabled = \g<1>"),
    text("keyWindow[?][.]screen[?][.]", "keyWindow?.screen."),
    text(
        r"path[.]transform\(using: AffineTransform\(scaleByX: 1, byY: -1\)\)",
        "path.apply(CGAffineTransform(scaleX: 1, y: -1))",
    ),
    text(
        r"let rasterized = NSImage\(size: size\)\s*rasterized[.]addRepresentation\(representation\)\s*rasterized[.]alignmentRect = image[.]alignmentRect",
        "let rasterized = NSImage(representation: representation, size: size)",
    ),
    text(r"[.]pickerStyle\([.]radioGroup\)", ".pickerStyle(.segmented)"),
    text(r"\s*[.]horizontalRadioGroupLayout\(\)", ""),
    text(r"\s*[.]collapsible\(false\)", ""),
    text(r#"Image\("(discord|thread|github)", bundle: [.]module\)"#, r#"SakuraCordSystemSymbol.bundledImage("\g<1>")"#),
    text(r#"Image\("gif[.]square", bundle: [.]module\)"#, r#"SakuraCordSystemSymbol.bundledImage("gif_square")"#),
    // Below the menu's button: these anchors are flipped here and not on macOS.
    text(r"at: NSPoint\(x: 0, y: -4\), in: (\w+)\)", r"at: NSPoint(x: 0, y: \g<1>.bounds.maxY + 4), in: \g<1>)"),
    text(r"NSFont\.preferredFont\(", "NSFont.macPreferredFont("),
    // A phone shows no scroll bar, including where the Mac asks for one.
    // A phone shows no scroll bar, including where the Mac asks for one.
    text(r"[.]scrollIndicators\([^\n]*[.]visible[^\n]*\)", ".scrollIndicators(.hidden)"),
];
