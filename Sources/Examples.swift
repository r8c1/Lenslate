import AppKit

enum Example: String, CaseIterable, Identifiable {
    case web = "密集网页", settings = "软件界面", sky = "图文"
    var id: Self { self }
}

extension TranslationDirection {
    // Manual line breaks only belong to the source image.
    func example(_ en:String,_ zh:String,_ ja:String) -> (String,String) {
        func string(_ language: TextLanguage) -> String {
            switch language {
            case .english: return en
            case .chinese: return zh
            case .japanese: return ja
            default: return ""
            }
        }
        return (string(source),string(target).replacingOccurrences(of:"\n",with:target.compact ? "" : " "))
    }
}

struct ExampleText {
    let source: TextLanguage
    let lines: [String]
    let translation: String
    let position: CGPoint
    let font: NSFont
    let pitch: CGFloat
    let color: NSColor

    init(_ direction:TranslationDirection, _ x: CGFloat, _ y: CGFloat, _ english: String, _ chinese: String, _ japanese:String,
         _ size: CGFloat, _ pitch: CGFloat, _ color: NSColor, _ weight: NSFont.Weight = .regular) {
        let pair = direction.example(english,chinese,japanese)
        source = direction.source
        lines = pair.0.components(separatedBy:"\n")
        translation = pair.1
        position = CGPoint(x:x,y:y)
        font = .systemFont(ofSize:size,weight:weight)
        self.pitch = pitch
        self.color = color
    }

    var paragraph: Paragraph {
        Paragraph(lines: lines.enumerated().map { i, s in
            let size = (s as NSString).size(withAttributes:[.font:font])
            let pt = CGPoint(x:position.x, y:position.y+CGFloat(i)*pitch)
            return TextLine(text:s,rect:CGRect(origin:pt,size:size))
        },source:source)
    }
    func draw() {
        for line in paragraph.lines {
            (line.text as NSString).draw(at:line.rect.origin,withAttributes:[.font:font,.foregroundColor:color])
        }
    }
}

extension Example {
    static let size = CGSize(width:768,height:284)
    var entries: [ExampleText] { entries(direction:.enZh) }

    func entries(direction:TranslationDirection,dark:Bool = false) -> [ExampleText] {
        guard direction.hasDetailedExamples else { return [] }
        let ink = NSColor(hex:dark ? 0xF0F3F3 : 0x1B2426)
        let body = NSColor(hex:dark ? 0xD5DADB : 0x344144)
        let paper = NSColor(hex:0xE7F1F4)
        switch self {
        case .web:
            return [
                ExampleText(direction,23,16,"Reading on the web","在网页上阅读","ウェブで読む",20,0,ink,.semibold),
                ExampleText(direction,23,63,"When a page is hard to read, open the View menu\nand choose a larger text size. This changes only\nthe current website, leaving the rest of your browser\njust as it was.","如果页面难以阅读，请打开“显示”菜单，\n调大字号。这只会影响当前网站，\n浏览器的其他部分保持不变。","ページが読みにくいときは「表示」メニューで\n文字を大きくしてください。変更は現在のサイト\nだけに適用され、ほかのページには影響しません。",14,20,body),
                ExampleText(direction,23,161,"Reader mode removes ads and navigation links\nso you can focus on the article. To return to the\noriginal page, select the reader icon again or press\nthe Escape key on your keyboard.","阅读器模式会隐藏广告和导航链接，\n方便你专心阅读。再次点按阅读器图标\n或按 Esc 键即可返回原页面。","リーダーは広告とナビゲーションを非表示にし、\n記事に集中できるようにします。元に戻るには\nリーダーのアイコンをもう一度選択するか、\nEsc キーを押してください。",14,20,body),
                ExampleText(direction,407,16,"Offline access","离线访问","オフラインで読む",20,0,ink,.semibold),
                ExampleText(direction,407,63,"Save an article to your reading list before you go\noffline. You can still open the saved copy when\nyour device is in airplane mode, even if the website\nis temporarily unavailable.","断网前先将文章加入阅读列表。\n即使网站暂时无法访问，设备处于飞行模式时\n也能打开已保存的副本。","オフラインになる前に、記事をリーディング\nリストに保存しましょう。サイトが一時的に\n使えなくても、機内モードで保存した記事を\n読むことができます。",14,20,body),
                ExampleText(direction,407,161,"Your bookmarks will sync across devices when you\nsign in with the same account. If a bookmark is\nmissing, check your sync settings before you add\nthe page again.","使用同一账号登录后，书签会在设备间同步。\n若找不到书签，请先检查同步设置，\n再考虑重新添加。","同じアカウントでログインすると、端末間で\nブックマークが同期されます。見つからない\n場合は、ページを追加し直す前に同期設定を\n確認してください。",14,20,body)]
        case .settings:
            return [
                ExampleText(direction,25,18,"Preferences","偏好设置","環境設定",21,0,.white,.semibold),
                ExampleText(direction,25,72,"General","通用","一般",14,0,paper,.semibold),
                ExampleText(direction,25,112,"Appearance","外观","外観",14,0,paper),
                ExampleText(direction,25,152,"Notifications","通知","通知",14,0,paper),
                ExampleText(direction,25,192,"Privacy","隐私","プライバシー",14,0,paper),
                ExampleText(direction,25,232,"Advanced","高级","詳細",14,0,paper),
                ExampleText(direction,248,20,"General settings","通用设置","一般設定",19,0,.white,.semibold),
                ExampleText(direction,248,73,"Launch at login","登录时启动","ログイン時に起動",15,0,paper,.medium),
                ExampleText(direction,248,118,"Show in menu bar","在菜单栏中显示","メニューバーに表示",15,0,paper,.medium),
                ExampleText(direction,248,163,"Check for updates automatically","自动检查更新","アップデートを自動で確認",15,0,paper,.medium),
                ExampleText(direction,248,208,"Restore previous session","恢复上次会话","前回のセッションを復元",15,0,paper,.medium),
                ExampleText(direction,248,248,"Changes are saved automatically.","更改会自动保存。","変更は自動的に保存されます。",13,0,NSColor(hex:0xACC3CD))]
        case .sky: return []
        }
    }

    func draw(direction:TranslationDirection = .enZh,dark:Bool = false) {
        let bounds = CGRect(origin:.zero,size:Self.size)
        func fill(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ color:Int,_ radius:CGFloat = 0) {
            NSColor(hex: color).setFill()
            NSBezierPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),xRadius:radius,yRadius:radius).fill()
        }
        switch self {
        case .web:
            NSColor(hex:dark ? 0x24272A : 0xFFFFFF).setFill()
            bounds.fill()
            fill(383,16,1,252,dark ? 0x414649 : 0xDDE2E2)
        case .settings:
            fill(0,0,768,284,0x24272A)
            fill(0,0,216,284,0x1B1E21)
            fill(12,60,192,40,0x354143,8)
            for i in 0..<4 {
                let y = CGFloat(73+i*45)
                let on = i != 1
                fill(700,y,38,22,on ? 0x169C86 : 0x566975,11)
                fill(on ? 718 : 702,y+2,18,18,0xFFFFFF,9)
                fill(248,y+33,492,1,0x414649)
            }
        case .sky: break
        }
        entries(direction:direction,dark:dark).forEach { $0.draw() }
    }

    func image() -> CGImage {
        Self.rasterize { draw() }
    }
    static func rasterize(_ draw: () -> Void) -> CGImage {
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1536,pixelsHigh:568,bitsPerSample:8,samplesPerPixel:4,
            hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        let cg = NSGraphicsContext(bitmapImageRep:rep)!.cgContext
        cg.translateBy(x:0,y:568)
        cg.scaleBy(x:2,y:-2)
        NSGraphicsContext.current = NSGraphicsContext(cgContext:cg,flipped:true)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage!
    }
}
