import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red:Double((hex >> 16) & 255) / 255, green:Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name:nil) { a in
            NSColor(Color(hex:a.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua ? dark : light))
        })
    }
    static let canvas = adaptive(0xfdfdfc,0x1c1d1f)
    static let rail = adaptive(0xf3f4f2,0x151618)
    static let surface = adaptive(0xffffff,0x242629)
    static let ink = adaptive(0x202724,0xf1f2ef)
    static let muted = adaptive(0x68716d,0xa4aaa9)
    static let soft = adaptive(0x818883,0x929996)
    static let rule = adaptive(0xe3e5e2,0x343739)
    static let accentInk = adaptive(0x127058,0x6cdbb7)
    static let solid = adaptive(0x202925,0xe8eeea)
    static let onSolid = adaptive(0xffffff,0x17211c)
    static let tints: [Color] = [.adaptive(0x14785d,0x64d7b3), .adaptive(0x6c54b6,0xb59cfb),
                                 .adaptive(0xb06125,0xf8b66c), .adaptive(0x376bac,0x86b5fb), .adaptive(0xb3456c,0xf999ba)]
}

extension Account {
    var tint: Color { .tints[id-1] }
    var dot: Color {
        if status == .offline { return .red }
        if status != .ready { return .soft }
        if !pending.isEmpty { return .orange }
        if busy || starting { return .blue }
        return Color(hex:0x27af7e)
    }
}

struct Mark: View {
    var size: CGFloat = 32
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius:size * 0.28, style:.continuous)
                .fill(LinearGradient(colors:[Color(hex:0x23443c),Color(hex:0x102922)],startPoint:.topLeading,endPoint:.bottomTrailing))
            ForEach(0..<3) { i in
                Capsule().fill(Color(hex: [0x46bc93,0x82e1bc,0xe3fff1][i]))
                    .frame(width:size * 0.136,height:size * (i == 1 ? 0.60 : 0.38))
                    .offset(x:CGFloat(i-1)*size*0.195)
                    .rotationEffect(.degrees(24))
            }
        }.frame(width:size,height:size)
    }
}

struct Avatar: View {
    let account: Account
    var size: CGFloat = 34
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius:size*0.32,style:.continuous)
                .fill(account.tint.opacity(0.12))
            Text(String(format:"%02d",account.id)).font(.system(size:size*0.39,weight:.semibold,design:.rounded)).foregroundStyle(account.tint)
        }.frame(width:size,height:size)
        .overlay(alignment:.bottomTrailing) {
            if account.status != .vacant {
                Circle().fill(account.dot).frame(width:10,height:10)
                    .overlay(Circle().stroke(Color.rail,lineWidth:2)).offset(x:1,y:1)
            }
        }
    }
}

struct FlatButton: ButtonStyle {
    var active = false
    var radius: CGFloat = 8
    func makeBody(configuration: Configuration) -> some View {
        HoverBody(content: configuration.label, pressed:configuration.isPressed, active:active, radius:radius)
    }
    private struct HoverBody<Content:View>: View {
        let content: Content
        let pressed: Bool
        let active: Bool
        let radius: CGFloat
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            content.contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius:radius,style:.continuous)
                    .fill(Color.ink.opacity(pressed ? 0.12 : (active ? 0.086 : (hover && enabled ? 0.055 : 0)))))
                .onHover { hover = $0 }.opacity(enabled ? 1 : 0.42)
        }
    }
}

struct Primary: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:13,weight:.semibold))
            .foregroundStyle(Color.onSolid).padding(.horizontal,16).frame(height:36)
            .background(Color.solid,in:RoundedRectangle(cornerRadius:10,style:.continuous))
            .opacity(!enabled ? 0.38 : configuration.isPressed ? 0.8 : 1)
    }
}

struct IconButton: View {
    let icon: String
    let hint: String
    let action: () -> Void
    init(_ icon: String, _ hint: String, action: @escaping () -> Void) {
        self.icon = icon; self.hint = hint; self.action = action
    }
    var body: some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:15,weight:.medium)).frame(width:31,height:31)
        }.buttonStyle(FlatButton()).foregroundStyle(Color.muted).help(hint).accessibilityLabel(hint)
    }
}

struct SmallTag: View {
    let title: String
    var color: Color = .muted
    var body: some View {
        Text(title).font(.system(size:11,weight:.medium)).foregroundStyle(color)
            .padding(.horizontal,7).frame(height:21)
            .background(color.opacity(0.09),in:Capsule()).fixedSize()
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size:11, weight:.semibold)).foregroundStyle(Color.soft).tracking(0.4)
    }
}

struct SheetHeader: View {
    let title: String
    let icon: String
    @Environment(\.dismiss) var dismiss
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:icon).foregroundStyle(Color.accentInk)
            Text(title).font(.system(size:17,weight:.semibold))
            Spacer()
            IconButton("xmark", "Kapat") { dismiss() }.keyboardShortcut(.cancelAction)
        }
    }
}

func copyText(_ value: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(value, forType:.string)
}

struct CopyButton: View {
    let value: String
    var label = "Kopyala"
    @State private var copied = false
    var body: some View {
        Button {
            copyText(value)
            copied = true
            Task { try? await Task.sleep(for:.seconds(1.5)); copied = false }
        } label: {
            Label(copied ? "Kopyalandı" : label, systemImage:copied ? "checkmark" : "doc.on.doc")
                .font(.system(size:12,weight:.medium)).padding(6)
        }.foregroundStyle(Color.muted).buttonStyle(FlatButton())
    }
}
