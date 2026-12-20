import AppKit
import WebKit

// The first seven examples in each family are development cases. The final
// three are only rendered when explicitly requesting the acceptance run.
// Each row names the critical source fragments (in reading order) and
// the corresponding Chinese checks. A slash separates acceptable variants.
struct ScreenCase {
    enum Family:String, CaseIterable { case pdf, web, ui }
    let family: Family
    let number: Int
    let title: String
    let lines: [String]
    let checks: [(String,[String])]
    var name: String { family.rawValue + String(format:"-%02d",number) }
    var dark: Bool { [3,6,9].contains(number) }
    var small: Bool { [4,7,10].contains(number) }
    var columns: Bool { family != .ui && [2,6,8].contains(number) }
    var caption: String? {
        family == .pdf && number == 6 ? "Figure 1. The green indicator shows that the battery is fully charged." : nil
    }
    var table: Bool { family != .ui && [5,9].contains(number) }

    init(_ family:Family,_ row:String,_ number:Int) {
        self.family = family
        self.number = number
        let parts = row.components(separatedBy:"|")
        precondition(parts.count == 6)
        title = parts[0]
        lines = Array(parts[1...4])
        checks = parts[5].components(separatedBy:";").map { item in
            let tokens = item.components(separatedBy:"=")
            precondition(tokens.count == 2)
            return (tokens[0],tokens[1].components(separatedBy:","))
        }
    }

    static func samples(acceptance:Bool) -> [ScreenCase] {
        let pdf = [
            "Field guide to backing up your library|Connect the external drive.|Copy the archive to the drive.|Wait 15 minutes before disconnecting.|Do not remove the original files.|Copy the archive=复制,存档/归档/档案;15 minutes=15,分;Do not remove=不要/请勿/别/不得/不,删除/移除",
            "A practical guide to reading books while offline|Select an article to read.|Save it to your reading list.|Turn off the network.|Open the saved article.|Select an article=选择;Save it=保存;Turn off=关闭;Open the saved=打开",
            "Laboratory notes for the night shift|Dim the display before starting.|Use a red light to read the chart.|Record the time every 30 minutes.|Do not open the door.|red light=红;30 minutes=30,分;Do not open=不/勿,打开/开门",
            "Migrating your settings|Close all open windows.|Open ~/Library/Preferences in Finder.|Copy the folder to your desktop.|Restart the application.|~/Library/Preferences=~/Library/Preferences;Copy the folder=复制;Restart=重新启动/重启",
            "Storage requirements|Document|Minimum space|Local archive|250 MB required|Document=文档/文件;Minimum space=最小/最低/至少;250 MB=250,MB",
            "Operating instructions for the battery charger|Connect the cable first.|Charge for 45 minutes.|Disconnect the cable.|Check the indicator light.|Connect the cable=连接/接;45 minutes=45,分;Disconnect=断开/拔;indicator light=指示灯",
            "Exporting a report|Select a local destination.|Choose the PDF format.|Do not include comments.|Save the report as a new file.|PDF format=PDF;Do not include=不/勿,评论/注释/批注;new file=新,文件",
            "Preparing the camera for a long recording session|Insert the memory card.|Set the timer to 10 seconds.|Start recording.|Check the sound level.|Insert the=插入;10 seconds=10,秒;Start recording=开始,录制/录像;Check the sound=检查",
            "Network access policy|Service|Policy|Public access|Disabled by default|Service=服务;Policy=策略/政策/规定;Disabled by default=默认,关闭/禁用/停用",
            "Updating printed maps|Visit https://example.com for updates.|Download the latest map.|Check the edition number.|Keep the previous version for reference.|https://example.com=https://example.com;Download=下载;previous version=之前/以前/上一/旧/先前/前一"
        ]
        let web = [
            "Configuring a development server|Open the terminal.|Run the following command.|npm install --no-cache|Restart the server after installation.|terminal=终端;Restart the server=重启/重新启动,服务器",
            "A quick guide to deploying your first application|Build the application.|Run the tests.|Upload the package.|Check the deployment status.|Build the=构建/创建/生成;Run the tests=测试;Upload=上传,软件包/安装包/程序包;deployment status=部署,状态",
            "Troubleshooting failed downloads|Check the network connection.|Use --no-cache if the download fails.|Wait 60 seconds and try again.|Do not clear your history.|--no-cache=--no-cache;60 seconds=60,秒;Do not clear=不/勿,历史",
            "Setting up a local workspace|Open https://example.com to continue.|Choose a new folder.|Save the project in ~/Projects/demo.|Keep a copy of the settings.|https://example.com=https://example.com;new folder=新,文件夹;~/Projects/demo=~/Projects/demo",
            "Connection limits|Setting|Default value|Request timeout|30 seconds|Setting=设置/设定;Default value=默认;timeout=超时;30 seconds=30,秒",
            "A practical guide to restoring a database backup|Stop the server.|Create a new database.|Import the backup file.|Start the server again.|Stop the=停止/关闭;new database=新,数据库;Import=导入;Start the=启动/打开",
            "Using the command line|Check the current version.|Use --verbose to display details.|Save the output in /tmp/report.txt.|Close the terminal window.|version=版本;--verbose=--verbose;/tmp/report.txt=/tmp/report.txt",
            "How to enable notifications for a shared project|Open the project.|Select the team.|Enable email notifications.|Send a test message.|Open the=打开;Select the=选择;Enable email=启用/打开/开启,邮件/邮箱;test message=测试",
            "Upload limits|File type|Maximum size|Image|50 MB per file|File type=文件,类型;Maximum size=最大/上限;Image=图像/图片;50 MB=50,MB",
            "Safe configuration changes|Back up the current settings.|Do not edit the original file.|Change the port to 8080.|Restart the service.|Back up=备份;Do not edit=不/勿,编辑/修改;8080=8080;Restart=重启/重新启动"
        ]
        let ui = [
            "General settings|Launch at login|Show in menu bar|Check for updates automatically|Restore previous session|Launch at login=登录;Show in=菜单栏;updates=更新",
            "Privacy and security|Allow notifications|Share usage data|Save passwords|Clear browsing data|notifications=通知;usage data=使用;passwords=密码",
            "Display options|Dark mode|Show toolbar|Show sidebar|Full screen|Dark mode=深色;toolbar=工具栏;sidebar=边栏;Full screen=全屏",
            "File preferences|Show hidden files|Save a local copy|Open files in new tabs|Keep files for 30 days|hidden files=隐藏;local copy=本地,副本;30 days=30,天",
            "Account settings|Change password|Two-factor authentication|Reset password|Sign out|Change password=修改/更改,密码;Reset password=重设/重置,密码;Sign out=退出",
            "Software update|Download updates automatically|Install security updates|Show release notes|Restart after installation|Download=下载;security updates=安全;Restart=重启/重新启动",
            "Audio preferences|Mute microphone|Play notification sounds|Reduce background noise|Show volume in menu bar|microphone=麦克风;notification=通知;noise=噪",
            "Reading preferences|Use larger text|Show bookmarks|Save articles offline|Sync across devices|larger text=大;bookmarks=书签;offline=离线;Sync=同步",
            "Network settings|Use a proxy server|Connect automatically|Limit downloads to 20 MB|Show connection status|proxy=代理;automatically=自动;20 MB=20,MB;status=状态",
            "Export options|Include page numbers|Remove personal information|Compress images|Open the file after export|page numbers=页码;personal information=个人;Compress=压缩;after export=导出,打开"
        ]
        return zip(Family.allCases,[pdf,web,ui]).flatMap { family,items in
            (acceptance ? 8...10 : 1...7).map { ScreenCase(family,items[$0-1],$0) }
        }
    }
}

@MainActor enum ScreenFixtures {
    static let size = CGSize(width:900,height:414)
    static let rect = CGRect(origin:.zero,size:size)
    static func lineBox(_ c:ScreenCase,_ i:Int) -> CGRect {
        if c.columns || c.table {
            let col = c.columns ? i/2 : i%2
            let row = c.columns ? i%2 : i/2
            return CGRect(x:34+col*448,y:126+row*113+(c.columns ? col*9 : 0),width:370,height:36)
        }
        return CGRect(x:34,y:94+i*76,width:740,height:34)
    }
    static func control(_ i:Int) -> CGRect {
        CGRect(x:788,y:92+i*76,width:74,height:32)
    }

    static func native(_ c:ScreenCase,folder:URL) throws -> CGImage {
        let host = NSWindow(contentRect:rect,styleMask:.borderless,backing:.buffered,defer:false)
        let view = NSView(frame:rect)
        host.contentView = view
        host.appearance = NSAppearance(named:c.dark ? .darkAqua : .aqua)
        let bg = NSBox(frame:rect)
        bg.boxType = .custom
        bg.borderWidth = 0
        bg.fillColor = NSColor(hex:c.dark ? 0x19212B : 0xF8FAFB)
        view.addSubview(bg)
        func place(_ item:NSView,_ box:CGRect) {
            item.frame = CGRect(x:box.minX,y:size.height-box.maxY,width:box.width,height:box.height)
            view.addSubview(item)
        }
        for (i,s) in ([c.title]+c.lines).enumerated() {
            let field = NSTextField(labelWithString:s)
            field.font = .systemFont(ofSize:i == 0 ? 24 : c.small ? 13 : 17,weight:i == 0 ? .bold : .regular)
            field.textColor = NSColor(hex:c.dark ? 0xF0F5F9 : 0x1B3444)
            place(field,i == 0 ? CGRect(x:34,y:25,width:825,height:42) : lineBox(c,i-1))
            if i > 0 && c.family == .ui {
                let toggle = NSSwitch()
                toggle.state = i % 2 == 1 ? .on : .off
                place(toggle,control(i-1))
            }
            if i == 0 || c.table || c.family == .ui {
                let rule = NSBox()
                rule.boxType = .separator
                place(rule,CGRect(x:28,y:i == 0 ? 74 :
                                    size.height-field.frame.minY+24,width:844,height:1))
            }
        }
        if let caption = c.caption {
            let lamp = NSBox()
            lamp.boxType = .custom
            lamp.fillColor = NSColor(hex:0x61DB9A)
            lamp.borderWidth = 0
            lamp.cornerRadius = 6
            place(lamp,CGRect(x:36,y:304,width:118,height:15))
            let label = NSTextField(labelWithString:caption)
            label.font = .systemFont(ofSize:15)
            label.textColor = NSColor(hex:0xF0F5F9)
            place(label,CGRect(x:34,y:340,width:820,height:30))
        }
        view.layoutSubtreeIfNeeded()
        if c.family == .pdf {
            let data = view.dataWithPDF(inside:rect)
            try data.write(to:folder.appendingPathComponent(c.name+".pdf"))
            guard let provider = CGDataProvider(data:data as CFData),
                  let page = CGPDFDocument(provider)?.page(at:1) else { throw ReaderError.noText }
            let bitmap = CGContext(data:nil,width:1800,height:828,bitsPerComponent:8,bytesPerRow:0,
                                   space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            bitmap.scaleBy(x:2,y:2)
            bitmap.drawPDFPage(page)
            return bitmap.makeImage()!
        }
        let rep = view.bitmapImageRepForCachingDisplay(in:rect)!
        view.cacheDisplay(in:rect,to:rep)
        return rep.cgImage!
    }

    static func web(_ c:ScreenCase,folder:URL) async throws -> CGImage {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let page = WKWebView(frame:rect,configuration:config)
        var html = """
        <!doctype html><meta charset=utf-8><style>
        body {background:\(c.dark ? "#17212f" : "#fafcff");color:\(c.dark ? "#eff7ff" : "#153452");font:\(c.small ? 13 : 17)px system-ui}
        h1 {margin:24px;font-size:25px} p {margin:0;position:absolute}
        code {font:16px monospace} hr {border:1px solid #6a8ca6}
        </style><h1>\(c.title)</h1><hr>
        """
        for (i,line) in c.lines.enumerated() {
            let box = lineBox(c,i)
            let value = line.hasPrefix("npm ") ? "<code>\(line)</code>" : line
            html += "<p style='top:\(box.minY)px;left:\(box.minX)px'>\(value)</p>"
        }
        try html.write(to:folder.appendingPathComponent(c.name+".html"),atomically:true,encoding:.utf8)
        page.loadHTMLString(html,baseURL:nil)
        for _ in 0..<300 {
            if !page.isLoading { break }
            try await Task.sleep(for:.milliseconds(20))
        }
        guard !page.isLoading else { throw EngineError.timeout }
        let snapshot = WKSnapshotConfiguration()
        snapshot.snapshotWidth = 1800
        let content = try await page.takeSnapshot(configuration:snapshot)
        guard let image = content.cgImage(forProposedRect:nil,context:nil,hints:nil) else { throw ReaderError.noText }
        return image
    }
}
