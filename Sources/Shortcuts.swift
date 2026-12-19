import SwiftUI
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    var key = "T"
    var control = false
    var option = true
    var shift = true
    var command = false
    static let standard = Shortcut()
    static let preference = "captureShortcut.v1"
    static let keys = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789").map(String.init)
    // Physical key codes, independent of the selected input method.
    private static let codes: [UInt32] = [0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6,
                                          29,18,19,20,21,23,22,26,28,25]
    var code: UInt32? { Self.keys.firstIndex(of:key).map { Self.codes[$0] } }
    var valid: Bool { code != nil && (control || option || command) }
    var display: String {
        [(control ? "⌃" : ""), (option ? "⌥" : ""), (shift ? "⇧" : ""), (command ? "⌘" : ""),key]
            .filter { !$0.isEmpty }.joined(separator:" ")
    }
    var modifiers: UInt32 {
        var flags: UInt32 = 0
        if control { flags |= UInt32(controlKey) }
        if option { flags |= UInt32(optionKey) }
        if shift { flags |= UInt32(shiftKey) }
        if command { flags |= UInt32(cmdKey) }
        return flags
    }
    static func load(from defaults:UserDefaults = .standard) -> Shortcut {
        guard let data = defaults.data(forKey:preference),
              let setting = try? JSONDecoder().decode(Shortcut.self,from:data),setting.valid else { return .standard }
        return setting
    }
    func save(to defaults:UserDefaults = .standard) {
        if valid { defaults.set(try? JSONEncoder().encode(self),forKey:Self.preference) }
    }
}

struct ShortcutSettings: View {
    @ObservedObject var app: AppModel
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("框选快捷键").font(.system(size:20,weight:.bold))
                Spacer()
                Text(app.draftShortcut.display).font(.system(size:17,weight:.semibold)).foregroundStyle(teal)
            }
            Text("选择修饰键和一个字母或数字。建议使用两个修饰键，避免与常用命令冲突。")
                .font(.system(size:12)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:6) {
                Toggle("⌃ Control",isOn:$app.draftShortcut.control)
                Toggle("⌥ Option",isOn:$app.draftShortcut.option)
                Toggle("⇧ Shift",isOn:$app.draftShortcut.shift)
                Toggle("⌘ Command",isOn:$app.draftShortcut.command)
                Picker("按键",selection:$app.draftShortcut.key) {
                    ForEach(Shortcut.keys,id:\.self) { Text($0).tag($0) }
                }.labelsHidden().frame(width:60)
            }.toggleStyle(.button).controlSize(.large)
            if !app.draftShortcut.valid {
                Text("至少选择 Control、Option 或 Command 中的一个。").foregroundStyle(.orange)
            } else if !app.shortcutError.isEmpty {
                Text(app.shortcutError).foregroundStyle(.red)
            }
            Divider()
            Text("框选后可按 P 固定，按 ⌘C 复制译文。下次框选时按回车可翻译上次区域。")
                .font(.system(size:12)).foregroundStyle(.secondary)
            HStack {
                Button("恢复默认") { app.draftShortcut = .standard }
                Spacer()
                Button("取消") { app.editingShortcut = false }.keyboardShortcut(.cancelAction)
                Button("保存快捷键") { app.changeShortcut?(app.draftShortcut) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(!app.draftShortcut.valid)
            }.controlSize(.large)
        }.padding(24).frame(width:564)
            .onChange(of:app.draftShortcut) { app.shortcutError = "" }
            .tint(teal).background(Color(nsColor:NSColor(hex:0xF5F8F8))).environment(\.colorScheme,.light)
    }
}
