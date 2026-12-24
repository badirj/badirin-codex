import SwiftUI

struct RequestView: View {
    let account: Account
    let item: Decision
    @State private var answers = [String:String]()
    var details: String {
        var text = item.description
        if item.isFile, let patch = account.transcript.entries.first(where: { $0.id == item.params.string("itemId") }) {
            text += "\n" + patch.details
        }
        return text.trimmed
    }
    var canApprove: Bool {
        if item.isInput { return !item.questions.isEmpty && !item.questions.contains { (answers[$0.string("id")] ?? "").trimmed.isEmpty } }
        if item.isFile { return !item.params.string("grantRoot").isEmpty || account.transcript.entries.contains { $0.id == item.params.string("itemId") && !$0.details.isEmpty } }
        if item.isPermission { return !item.params.object("permissions").isEmpty }
        return !item.params.string("command").trimmed.isEmpty || !item.params.object("networkApprovalContext").isEmpty
    }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Label(item.title,systemImage:"hand.raised").font(.headline)
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    if item.isInput {
                        ForEach(item.questions.indices,id:\.self) { index in
                            question(item.questions[index])
                        }
                    } else {
                        Text(details.nonempty ?? "Ayrıntılar alınamadığı için istek onaylanamaz.")
                            .font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.frame(maxHeight:160)
            HStack {
                if account.pending.count > 1 { Text("\(account.pending.count) istek").foregroundStyle(Color.muted) }
                Spacer()
                Button(item.isInput ? "Atla" : "Reddet") { account.decide(item,allow:false) }
                Button(item.isInput ? "Gönder" : item.isPermission ? "Bu tur için izin ver" : "Bir kez izin ver") {
                    account.decide(item,allow:true,answers:answers)
                }.buttonStyle(Primary())
                    .disabled(!canApprove)
                if account.busy {
                    Button("Görevi durdur") { Task { await account.interrupt() } }
                        .disabled(account.turnID.isEmpty || account.interrupting)
                }
            }
        }.padding(16).background(Color.surface,in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).stroke(Color.orange.opacity(0.45))).padding(.horizontal,30)
    }
    func question(_ q:Object) -> some View {
        let id = q.string("id")
        let options = q.rows("options")
        let binding = Binding(get:{ answers[id] ?? "" },set:{ answers[id] = $0 })
        return VStack(alignment:.leading,spacing:5) {
            Text(q.string("question")).font(.system(size:13,weight:.medium))
            ForEach(options.indices,id:\.self) { index in
                let label = options[index].string("label")
                Button { answers[id] = label } label: {
                    Label(label,systemImage:answers[id] == label ? "checkmark.circle.fill" : "circle").padding(5)
                }.buttonStyle(FlatButton(active:answers[id] == label)).help(options[index].string("description"))
            }
            if q["isSecret"] as? Bool == true { SecureField("Yanıt",text:binding) }
            else { TextField("Yanıt",text:binding) }
        }
    }
}

struct ChangesView: View {
    let account: Account
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            SheetHeader(title:"Son turdaki değişiklikler",icon:"doc.badge.plus")
            ScrollView([.vertical,.horizontal]) {
                Text(account.diff).font(.system(size:12,design:.monospaced)).textSelection(.enabled)
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            CopyButton(value:account.diff)
        }.padding(22).frame(width:770,height:530).background(Color.canvas)
    }
}

struct TransferSheet: View {
    let panel: Panel
    let source: Account
    @State private var context = ""
    @State private var prompt = Handoff.followUp
    @State private var selection = 0
    @State private var preparing = true
    @State private var sending = false

    var options: [Account] {
        panel.accounts.filter { $0.id != source.id && $0.status == .ready }
    }
    var target: Account? { options.first(where: { $0.id == selection }) }
    func obstacle(_ account: Account) -> String? {
        if !account.free { return "Görevi sürüyor" }
        if account.hasDraft { return "Taslak var" }
        if panel.accounts.contains(where:{ $0.id != source.id && ($0.starting || $0.busy) && !$0.readOnly && !source.readOnly && Runtime.overlaps($0.project,source.project) }) {
            return "Bu klasörde çalışan başka bir hesap var"
        }
        return nil
    }
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            SheetHeader(title:"Başka bir hesapta devam et",icon:"arrow.left.arrow.right")
            HStack(spacing:12) {
                Avatar(account:source)
                VStack(alignment:.leading,spacing:3) {
                    Text(source.name).lineLimit(1).truncationMode(.middle).fontWeight(.medium)
                    Text("Mevcut sohbet").font(.caption).foregroundStyle(Color.muted)
                }.frame(maxWidth:206,alignment:.leading)
                Image(systemName:"arrow.right").foregroundStyle(Color.soft)
                if options.isEmpty {
                    Text("Önce başka bir hesap bağla.").foregroundStyle(Color.muted)
                    Spacer()
                } else {
                    Picker("Hedef hesap",selection:$selection) {
                        Text("Hesap seç").tag(0)
                        ForEach(options) { item in
                            Text("\(item.id) · \(item.identity?.email.nonempty ?? item.name)").tag(item.id)
                        }
                    }.labelsHidden().frame(maxWidth:.infinity)
                }
            }
            if let target, let reason = obstacle(target) { Text(reason).foregroundStyle(.orange) }
            Label(source.project.path.abbreviated,systemImage:"folder").foregroundStyle(Color.muted).lineLimit(1).truncationMode(.middle).help(source.project.path)
            Text("Hedef hesap bu proje klasöründe çalışabilecek. Yeni sohbet aşağıdaki özet ve isteğinle başlar. Paylaşma yetkini kontrol et ve özel bilgileri çıkar.")
                .font(.callout).foregroundStyle(Color.muted).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            HStack {
                SectionTitle(text:"DEVİR ÖZETİ")
                Spacer()
                if preparing { ProgressView().controlSize(.small) }
                else { Text("\(context.count) karakter").font(.caption).foregroundStyle(Color.soft); CopyButton(value:context) }
            }
            TextEditor(text:$context).font(.system(size:13)).scrollContentBackground(.hidden).padding(10)
                .frame(height:205).background(Color.surface,in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.rule)).disabled(preparing)
            SectionTitle(text:"YENİ İSTEK")
            TextEditor(text:$prompt).font(.system(size:13)).scrollContentBackground(.hidden).padding(8)
                .frame(height:61).background(Color.surface,in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.rule))
            HStack {
                Button("Vazgeç") { panel.showingTransfer = false }
                Spacer()
                if options.isEmpty, let empty = panel.accounts.first(where: { $0.status == .vacant }) {
                    Button("Hesap bağla") { panel.showingTransfer = false; panel.select(empty.id) }.buttonStyle(Primary())
                } else {
                    Button("Aktar ve devam et") {
                        guard let target else { return }
                        sending = true
                        Task {
                            await panel.transfer(from:source,to:target,context:context,prompt:prompt)
                            sending = false
                        }
                    }.buttonStyle(Primary()).disabled(preparing || sending || target == nil || target.flatMap(obstacle) != nil || context.trimmed.isEmpty || prompt.trimmed.isEmpty)
                }
            }
        }.padding(24).frame(width:660).background(Color.canvas)
        .task {
            selection = options.first(where:{ obstacle($0) == nil })?.id ?? options.first?.id ?? 0
            context = await source.prepareHandoff()
            if !source.draft.trimmed.isEmpty { prompt = Handoff.redact(source.draft) }
            preparing = false
        }
    }
}

struct ProjectEntry: View {
    let panel: Panel
    let account: Account
    @Environment(\.dismiss) var dismiss
    @State private var path = ""
    @State private var issue = ""
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            SheetHeader(title:"Proje klasörü seç",icon:"folder")
            TextField("Örn. ~/Documents/GitHub/codex-manager",text:$path)
                .textFieldStyle(.roundedBorder).focused($focused).onSubmit(select)
                .accessibilityLabel("Proje klasörü yolu")
            if !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
            HStack {
                Button("Finder’dan seç…") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline:.now() + 0.3) { panel.browseProject() }
                }
                Spacer()
                Button("Klasörü aç",action:select).buttonStyle(Primary()).keyboardShortcut(.defaultAction)
                    .disabled(path.trimmed.isEmpty)
            }
        }.padding(22).frame(width:535).background(Color.canvas)
            .task { focused = true }
    }
    func select() {
        let expanded = (path.trimmed as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { issue = "Klasörün tam yolunu gir."; return }
        account.selectProject(URL(fileURLWithPath:expanded,isDirectory:true).standardizedFileURL)
        issue = account.notice
        if issue.isEmpty { dismiss() }
    }
}
