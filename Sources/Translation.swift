import Foundation
import Translation

// Match complete, isolated UI labels only. Never replace words within prose.
enum InterfaceEnglish {
    private static let labels: [String: String] = [
        "file type":"文件类型", "image":"图像", "maximum size":"大小上限",
        "start recording":"开始录制", "stop recording":"停止录制",
        "setting":"设置", "document":"文档", "default value":"默认值", "request timeout":"请求超时",
        "general":"通用", "settings":"设置", "general settings":"通用设置",
        "preferences":"偏好设置", "system settings":"系统设置", "options":"选项",
        "account":"账户", "accounts":"账户", "profile":"个人资料", "privacy":"隐私",
        "privacy & security":"隐私与安全", "security":"安全性", "appearance":"外观",
        "notifications":"通知", "advanced":"高级", "accessibility":"辅助功能",
        "network":"网络", "display":"显示", "storage":"存储空间", "language":"语言",
        "extensions":"扩展", "keyboard shortcuts":"键盘快捷键", "dark mode":"深色模式",
        "light mode":"浅色模式", "launch at login":"登录时启动", "open at login":"登录时打开",
        "show in menu bar":"在菜单栏中显示", "show in finder":"在访达中显示",
        "check for updates":"检查更新", "automatic updates":"自动更新", "update now":"立即更新",
        "restore previous session":"恢复上次会话", "reopen closed tab":"重新打开关闭的标签页",
        "restore defaults":"恢复默认设置", "reset to defaults":"恢复默认设置",
        "sign in":"登录", "sign out":"退出登录", "sign up":"注册", "log in":"登录", "log out":"退出登录",
        "create account":"创建账户", "forgot password?":"忘记密码？", "remember me":"记住我",
        "email address":"电子邮件地址", "password":"密码", "username":"用户名",
        "ok":"好", "cancel":"取消", "done":"完成", "close":"关闭", "quit":"退出",
        "save":"保存", "save changes":"保存更改", "save as":"另存为", "discard changes":"放弃更改",
        "apply":"应用", "open":"打开", "copy":"复制", "copy link":"复制链接",
        "paste":"粘贴", "paste and match style":"粘贴并匹配样式", "edit":"编辑", "delete":"删除",
        "duplicate":"创建副本", "select all":"全选", "undo":"撤销", "redo":"重做",
        "rename":"重命名", "move to trash":"移到废纸篓", "new folder":"新建文件夹",
        "new window":"新建窗口", "new tab":"新建标签页", "open in new tab":"在新标签页中打开",
        "bookmarks":"书签", "reading list":"阅读列表", "history":"历史记录",
        "downloads":"下载", "upload":"上传", "download":"下载", "search":"搜索",
        "share":"共享", "favorites":"收藏夹", "recently deleted":"最近删除",
        "all rights reserved":"保留所有权利", "privacy policy":"隐私政策",
        "terms of service":"服务条款", "terms of use":"使用条款", "contact us":"联系我们",
        "learn more":"了解更多", "read more":"阅读全文", "show more":"显示更多",
        "show less":"收起", "get started":"开始使用", "try again":"重试", "retry":"重试",
        "skip":"跳过", "not now":"暂不", "maybe later":"稍后再说", "next":"下一步",
        "previous":"上一步", "continue":"继续", "go back":"返回", "back":"返回",
        "allow":"允许", "don't allow":"不允许", "deny":"拒绝", "accept all":"全部接受",
        "reject all":"全部拒绝", "manage cookies":"管理 Cookie", "more options":"更多选项",
        "check for updates automatically":"自动检查更新", "install updates automatically":"自动安装更新",
        "software update":"软件更新", "restart now":"立即重新启动", "remind me later":"稍后提醒我",
        "background refresh":"后台刷新", "default browser":"默认浏览器", "system default":"系统默认",
        "use system settings":"使用系统设置", "always on top":"窗口置顶", "full screen":"全屏",
        "zoom in":"放大", "zoom out":"缩小", "actual size":"实际大小", "fit to window":"适应窗口",
        "show sidebar":"显示边栏", "hide sidebar":"隐藏边栏", "show toolbar":"显示工具栏",
        "open recent":"打开最近使用的项目", "open with":"打开方式", "copy path":"复制路径",
        "move to folder":"移到文件夹", "save a copy":"存储副本", "export as pdf":"导出为 PDF",
        "print preview":"打印预览", "page setup":"页面设置", "find in page":"在页面中查找",
        "find and replace":"查找和替换", "replace all":"全部替换", "match case":"区分大小写",
        "select none":"取消全选", "clear all":"全部清除", "clear history":"清除历史记录",
        "open link in new tab":"在新标签页中打开链接", "copy link address":"复制链接地址",
        "copy image":"复制图像", "save image as":"将图像另存为", "reload page":"重新载入页面",
        "view all":"查看全部", "load more":"加载更多", "table of contents":"目录",
        "back to top":"返回顶部", "related articles":"相关文章", "estimated reading time":"预计阅读时间",
        "release notes":"更新说明", "what's new":"新功能", "getting started":"入门指南",
        "documentation":"文档", "help center":"帮助中心", "send feedback":"发送反馈",
        "free trial":"免费试用", "start free trial":"开始免费试用", "manage subscription":"管理订阅",
        "billing details":"账单详情", "payment method":"付款方式", "account settings":"账户设置",
        "change password":"更改密码", "confirm password":"确认密码", "reset password":"重设密码",
        "two-factor authentication":"双重认证", "verification code":"验证码", "resend code":"重新发送验证码",
        "keep me signed in":"保持登录状态", "sign in with apple":"通过 Apple 登录",
        "continue with google":"使用 Google 账号继续", "create new account":"创建新账户",
        "read only":"只读", "read & write":"读与写", "access denied":"访问被拒绝",
        "permission denied":"权限不足", "request access":"请求访问权限", "allow once":"允许一次",
        "no results found":"未找到结果", "no internet connection":"未连接到互联网",
        "connection failed":"连接失败", "something went wrong":"出了点问题", "try again later":"请稍后重试"
    ]
    // OCR can insert a space at a ligature or omit the space in a button.
    private static let joined = Dictionary(labels.map { ($0.key.filter { !$0.isWhitespace }, $0.value) },
                                           uniquingKeysWith:{ first,_ in first })
    static func lookup(_ paragraph: Paragraph) -> String? {
        guard paragraph.lines.count == 1, paragraph.text.count <= 48 else { return nil }
        let label = paragraph.text.lowercased().replacingOccurrences(of:"’",with:"'")
        let key = label.trimmingCharacters(in: CharacterSet(charactersIn:" \t.…:"))
        guard let match = labels[key] ?? joined[key.filter({ !$0.isWhitespace })] else { return nil }
        if label.hasSuffix("…") || label.hasSuffix("...") { return match+"…" }
        if label.hasSuffix(":") { return match+"：" }
        return match
    }

    static func finish(_ text: String) -> String {
        text.trimmingCharacters(in:.whitespacesAndNewlines)
            .replacingOccurrences(of:"([。！？，；：]) +(?=[\\p{Han}“「])",with:"$1",options:.regularExpression)
            .replacingOccurrences(of:"([\\p{Han}])([A-Za-z0-9])",with:"$1 $2",options:.regularExpression)
            .replacingOccurrences(of:"([A-Za-z0-9])([\\p{Han}])",with:"$1 $2",options:.regularExpression)
    }
}

struct TranslationPlan {
    var direct: [Int:String] = [:]
    var pending: [String] = []
    var positions: [String:[Int]] = [:]
    var sections: [Range<Int>] = []
    private var masks = [ProtectedText]()

    init(_ reading: Reading) {
        var keys = [String:String]()
        var next = 1001
        for column in reading.columns {
            let start = pending.count
            for i in column where !reading.verbatim.contains(i) {
                let paragraph = reading.segments[i]
                if reading.selectionText == nil, let localized = InterfaceEnglish.lookup(paragraph) {
                    direct[i] = localized
                } else {
                    let text = paragraph.text
                    let key: String
                    if let duplicate = keys[text] {
                        key = duplicate
                    } else {
                        let mask = ProtectedText(text,start:next)
                        next += mask.count
                        key = mask.masked
                        keys[text] = key
                        pending.append(key)
                        masks.append(mask)
                    }
                    positions[key,default:[]].append(i)
                }
            }
            if pending.count > start { sections.append(start..<pending.count) }
        }
    }

    func restore(_ text:String, at index:Int) -> String? {
        masks[index].restored(text)
    }
}

enum OfflineTranslation {
    static let en = Locale.Language(identifier: "en")
    static let zh = Locale.Language(identifier: "zh-Hans")
    static var configuration: TranslationSession.Configuration { .init(source: en, target: zh) }

    @available(macOS 26, *)
    static func session(fluent: Bool) -> TranslationSession {
        if #available(macOS 26.4,*), fluent {
            return TranslationSession(installedSource:en,target:zh,preferredStrategy:.highFidelity)
        }
        return TranslationSession(installedSource:en,target:zh)
    }

    // Standalone English terms can have a nontechnical default sense in
    // the offline model. Leave sentences, screen labels and remote output alone.
    static func technicalWord(_ selection:String?) -> String? {
        guard let selection, selection.utf8.count <= 40 else { return nil }
        switch selection.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() {
        case "configuration": return "配置"
        case "repository": return "代码仓库"
        case "dependency": return "依赖项"
        case "cache": return "缓存"
        case "deployment": return "部署"
        default: return nil
        }
    }

    // A batch may complete out of order. Emit usable results immediately and reuse
    // repeated phrases within this capture, without a cross-capture text cache.
    @MainActor static func run(_ reading: Reading, using session: TranslationSession,
                      onInvalid: ([Int]) -> Void = { _ in }, onProgress: ([Int:String]) -> Void = { _ in }) async throws -> [Int: String] {
        let plan = TranslationPlan(reading)
        let preferred = technicalWord(reading.selectionText)
        // The offline model sometimes uses the postal meaning of "package"
        // even in a deployment guide. Restrict the correction to software text.
        let software = reading.segments.contains {
            $0.text.range(of:#"(?i)\b(deploy(?:ing|ment)?|installer|dependencies|npm|pip)\b"#,options:.regularExpression) != nil
        }
        var output = plan.direct
        if !output.isEmpty { onProgress(output) }
        let requests = plan.pending.enumerated().map {
            TranslationSession.Request(sourceText:$0.element,clientIdentifier:String($0.offset))
        }
        var altered = false
        for start in stride(from:0,to:requests.count,by:24) {
            try Task.checkCancellation()
            let batch = Array(requests[start..<min(start+24,requests.count)])
            for try await item in session.translate(batch:batch) {
                try Task.checkCancellation()
                guard let key = item.clientIdentifier.flatMap(Int.init), plan.pending.indices.contains(key) else { continue }
                var result = InterfaceEnglish.finish(item.targetText)
                guard !result.isEmpty, let ids = plan.positions[plan.pending[key]] else { continue }
                if software, result.contains("包裹"),
                   plan.pending[key].range(of:#"(?i)\bpackages?\b"#,options:.regularExpression) != nil {
                    result = result.replacingOccurrences(of:"包裹",with:"软件包")
                }
                guard let restored = plan.restore(result,at:key) else {
                    altered = true
                    onInvalid(ids)
                    continue
                }
                for id in ids { output[id] = preferred ?? restored }
                onProgress(output)
            }
        }
        if altered { throw ReaderError.alteredLiteral }
        guard !output.isEmpty || plan.pending.isEmpty else { throw ReaderError.translation }
        return output
    }
}
