import SwiftUI
import Carbon.HIToolbox

enum ShortcutAction: CaseIterable {
    case capture, selection
    var title:String { self == .capture ? "框选" : "划词" }
    var preference:String { self == .capture ? "captureShortcut.v1" : "selectionShortcut.v1" }
    var initial:Shortcut { self == .capture ? .standard : Shortcut(key:"D",shift:false) }
}

struct Shortcut: Codable, Equatable {
    var key = "T"
    var control = false
    var option = true
    var shift = true
    var command = false
    static let standard = Shortcut()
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
    static func load(_ action:ShortcutAction = .capture, from defaults:UserDefaults = .standard) -> Shortcut {
        guard let data = defaults.data(forKey:action.preference),
              let setting = try? JSONDecoder().decode(Shortcut.self,from:data),setting.valid else { return action.initial }
        return setting
    }
    func save(_ action:ShortcutAction = .capture, to defaults:UserDefaults = .standard) {
        if valid { defaults.set(try? JSONEncoder().encode(self),forKey:action.preference) }
    }
}

struct ShortcutSettings: View {
    @ObservedObject var app: AppModel
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(app.shortcutAction.title+"快捷键").font(.system(size:20,weight:.bold))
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
            Text(app.shortcutAction == .capture ? "框选后可按 P 固定，按 ⌘C 复制译文。下次框选时按回车可翻译上次区域。" :
                 "先在其他应用选中英文，再按划词快捷键。首次使用需要允许辅助功能。")
                .font(.system(size:12)).foregroundStyle(.secondary)
            HStack {
                Button("恢复默认") { app.draftShortcut = app.shortcutAction.initial }
                Spacer()
                Button("取消") { app.editingShortcut = false }.keyboardShortcut(.cancelAction)
                Button("保存快捷键") { app.changeShortcut?(app.shortcutAction,app.draftShortcut) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(!app.draftShortcut.valid)
            }.controlSize(.large)
        }.padding(24).frame(width:564)
            .onChange(of:app.draftShortcut) { app.shortcutError = "" }
            .tint(teal).background(Color(nsColor:NSColor(hex:0xF5F8F8))).environment(\.colorScheme,.light)
    }
}


// Install the replacement first so a failed registration cannot break an
// existing shortcut. Ignore queued events from registrations that were retired.
struct ShortcutBindings {
    private(set) var keys = [ShortcutAction:Shortcut]()
    private var ids = [ShortcutAction:UInt32]()
    private var serial: UInt32 = 0

    mutating func install(_ key:Shortcut, for action:ShortcutAction, register:(UInt32) -> Bool) -> Bool {
        if keys[action] == key { return true }
        guard key.valid, !keys.values.contains(key) else { return false }
        let next = serial &+ 1
        guard register(next) else { return false }
        serial = next
        ids[action] = next
        keys[action] = key
        return true
    }
    func action(for id:UInt32) -> ShortcutAction? { ids.first(where:{ $0.value == id })?.key }
}

final class HotKeys {
    private var refs = [ShortcutAction:EventHotKeyRef]()
    private var handler: EventHandlerRef?
    private(set) var bindings = ShortcutBindings()
    let perform: (ShortcutAction) -> Void
    init(registerDefaults:Bool = true, _ perform:@escaping (ShortcutAction) -> Void) {
        self.perform = perform
        var type = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _,event,pointer in
            guard let event, let pointer else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                                           nil,MemoryLayout<EventHotKeyID>.size,nil,&id)
            let receiver = Unmanaged<HotKeys>.fromOpaque(pointer).takeUnretainedValue()
            guard status == noErr, id.signature == 0x49505452,
                  let action = receiver.bindings.action(for:id.id) else { return OSStatus(eventNotHandledErr) }
            receiver.perform(action)
            return noErr
        },1,&type,Unmanaged.passUnretained(self).toOpaque(),&handler)
        guard status == noErr, registerDefaults else { return }
        // A user upgrading with an existing ⌥D capture binding keeps it.
        for action in ShortcutAction.allCases { _ = install(.load(action),for:action) }
    }

    func install(_ key:Shortcut, for action:ShortcutAction) -> Bool {
        guard handler != nil, let code = key.code else { return false }
        return bindings.install(key,for:action) { [self] serial in
            var next: EventHotKeyRef?
            let id = EventHotKeyID(signature:0x49505452,id:serial)
            guard RegisterEventHotKey(code,key.modifiers,id,GetApplicationEventTarget(),0,&next) == noErr,
                  let next else { return false }
            if let old = refs[action] { UnregisterEventHotKey(old) }
            refs[action] = next
            return true
        }
    }
    deinit {
        for ref in refs.values { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}
