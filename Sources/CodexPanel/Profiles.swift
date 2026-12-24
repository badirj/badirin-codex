import SwiftUI

struct LoginView: View {
    let panel: Panel
    let account: Account
    var body: some View {
        VStack(spacing:16) {
            Spacer()
            Avatar(account:account,size:66).padding(.bottom,5)
            switch account.status {
            case .vacant:
                Text("\(account.id). hesabı bağla").font(.system(size:27,weight:.semibold)).tracking(-0.7)
                Text("Tarayıcıda bu hesap için kullanacağın e-postayı ve çalışma alanını seç. Giriş bilgilerini Codex saklar.")
                    .multilineTextAlignment(.center).font(.system(size:14)).lineSpacing(4).foregroundStyle(Color.muted).frame(maxWidth:370)
                if let pending = panel.loginInProgress {
                    Button("Hesap \(pending.id) girişine dön") { panel.select(pending.id) }.buttonStyle(Primary())
                } else {
                    Button { Task { await account.login() } } label: {
                        Label("ChatGPT ile giriş yap",systemImage:"arrow.up.right.square")
                    }.buttonStyle(Primary()).padding(.top,7)
                    Button("Cihaz koduyla giriş yap") { Task { await account.login(device:true) } }.buttonStyle(.link)
                }
            case .signingIn:
                Text("Girişi tarayıcıda tamamla").font(.title2.weight(.semibold))
                if !account.userCode.isEmpty {
                    Text(account.userCode).font(.system(size:27,weight:.semibold,design:.monospaced)).textSelection(.enabled)
                    Text("Kodu yalnızca OpenAI sayfasına gir.").foregroundStyle(Color.muted)
                } else {
                    Text("Yanlış hesap açılırsa giriş bağlantısını kopyalayıp gizli bir pencerede aç.").frame(maxWidth:360).multilineTextAlignment(.center).foregroundStyle(Color.muted)
                }
                if let link = account.loginLink {
                    Button("Tarayıcıda tekrar aç") { NSWorkspace.shared.open(link) }.buttonStyle(Primary())
                    CopyButton(value:link.absoluteString,label:"Giriş bağlantısını kopyala")
                } else { ProgressView().controlSize(.small) }
                Button("Girişi iptal et") { account.cancelLogin() }.buttonStyle(.link)
            case .offline:
                Text("Hesaba bağlanılamadı").font(.title2.weight(.semibold))
                Text(account.notice).foregroundStyle(Color.muted).multilineTextAlignment(.center).frame(maxWidth:420).textSelection(.enabled)
                Button("Tekrar dene") { Task { await account.connect() } }.buttonStyle(Primary())
            default:
                ProgressView().controlSize(.small)
                Text(account.stateText).foregroundStyle(Color.muted)
            }
            Spacer()
            Label(account.usesMain ? "Bu profil Mac’teki ana Codex oturumunu kullanır." : "Bu profilin ayarları ve sohbetleri ayrı tutulur.",systemImage:"lock")
                .font(.system(size:12)).foregroundStyle(Color.soft).padding(.bottom,30)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}

struct ProfileSettings: View {
    let account: Account
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var confirm = false
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            SheetHeader(title:"Hesap ayarları",icon:"person.crop.circle")
            HStack(spacing:12) {
                Avatar(account:account,size:43)
                VStack(alignment:.leading,spacing:4) {
                    Text(account.identity?.email.nonempty ?? account.name).font(.headline).textSelection(.enabled)
                    Text(account.identity?.plan ?? account.stateText).foregroundStyle(Color.muted)
                }
                Spacer()
                SmallTag(title:"Hesap \(account.id)",color:account.tint)
            }
            TextField("Panelde görünen ad",text:$name).textFieldStyle(.roundedBorder)
            if account.status == .ready {
                Divider()
                HStack {
                    SectionTitle(text:"KALAN KULLANIM")
                    Spacer()
                    if account.loadingUsage { ProgressView().controlSize(.small) }
                    IconButton("arrow.clockwise","Kullanımı yenile") { Task { await account.loadUsage() } }.disabled(account.loadingUsage)
                }
                if !account.usageNote.isEmpty { Text(account.usageNote).foregroundStyle(Color.muted) }
                ForEach(account.usage) { window in
                    VStack(alignment:.leading,spacing:7) {
                        HStack {
                            Text(window.label).fontWeight(.medium)
                            Spacer()
                            Text("%\(window.remaining)").monospacedDigit()
                        }
                        ProgressView(value:Double(window.remaining),total:100).tint(account.tint)
                        if let reset = window.reset {
                            Text("Yenilenme  \(reset.formatted(date:.abbreviated,time:.shortened))").font(.caption).foregroundStyle(Color.muted)
                        }
                    }
                }
            }
            Divider()
            Text(account.usesMain ? "Ana profil mevcut Codex girişini kullanır. Oturumu korumak için buradan çıkış yapılamaz." : "Bu hesabın Codex oturumu, geçmişi ve ayarları Mac’te ayrı bir klasörde saklanır.")
                .foregroundStyle(Color.muted).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            if account.id == 1 {
                Button(account.usesMain ? "Ana oturumu koru, burada ayrı hesap kullan" : "Mac’teki ana Codex oturumuna dön") {
                    dismiss()
                    Task { await account.togglePrimaryStorage() }
                }.buttonStyle(.link).disabled(!account.free || account.hasDraft || ![.ready,.vacant,.offline].contains(account.status))
                Text("Geçiş iki oturumu da açık tutar. Hesap 1 için seçtiğin ad ve son proje listesi sıfırlanır.")
                    .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
            }
            HStack {
                if !account.usesMain && account.status == .ready {
                    Button("Bağlantıyı kaldır",role:.destructive) { confirm = true }.disabled(!account.free)
                }
                Spacer()
                Button("Kaydet") { account.saveAlias(name); dismiss() }.buttonStyle(Primary()).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width:440).background(Color.canvas)
        .task { name = account.alias; await account.loadUsage() }
        .alert("Hesap \(account.id) bağlantısı kaldırılsın mı?",isPresented:$confirm) {
            Button("Vazgeç",role:.cancel) {}
            Button("Çıkış yap",role:.destructive) { dismiss(); Task { await account.unlink() } }
        } message: { Text("Bu profilin Codex oturumu kapatılır. Eski sohbetler diskte kalır ve sonraki girişte yeni bir profil oluşturulur.") }
    }
}

struct Overview: View {
    let panel: Panel
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                HStack {
                    VStack(alignment:.leading,spacing:7) {
                        Text("Çalışma durumu").font(.system(size:25,weight:.semibold)).tracking(-0.6)
                        Text("\(panel.connected) hesap bağlı   ·   \(panel.working) görev çalışıyor").foregroundStyle(Color.muted)
                    }
                    Spacer()
                    Button { for item in panel.accounts where item.status == .ready { Task { await item.loadUsage() } } } label: {
                        Label("Kullanımı yenile",systemImage:"arrow.clockwise").padding(8)
                    }.buttonStyle(FlatButton()).disabled(panel.connected == 0)
                }.padding(.bottom,3)
                ForEach(panel.accounts) { item in
                    Button { panel.select(item.id) } label: {
                        HStack(spacing:15) {
                            Avatar(account:item,size:40)
                            VStack(alignment:.leading,spacing:6) {
                                HStack {
                                    Text(item.name).font(.system(size:14,weight:.semibold)).lineLimit(1).truncationMode(.middle)
                                    SmallTag(title:item.stateText,color:item.status == .vacant ? .muted : item.tint)
                                }
                                Text(detail(item)).lineLimit(1).font(.system(size:12.5)).foregroundStyle(Color.muted)
                                if !item.usage.isEmpty {
                                    Text(item.usage.map { $0.label + " %\($0.remaining) kaldı" }.joined(separator:"   ·   "))
                                        .font(.system(size:11.5)).foregroundStyle(item.tint)
                                } else if !item.usageNote.isEmpty { Text(item.usageNote).font(.caption).foregroundStyle(Color.muted) }
                            }
                            Spacer(minLength:8)
                            if item.loadingUsage || item.busy { ProgressView().controlSize(.small) }
                            Text(item.status == .vacant ? "Bağla" : "Aç").foregroundStyle(Color.accentInk)
                            Image(systemName:"chevron.right").font(.caption).foregroundStyle(Color.soft)
                        }.padding(.horizontal,20).frame(minHeight:82)
                            .background(Color.surface,in:RoundedRectangle(cornerRadius:15))
                            .overlay(RoundedRectangle(cornerRadius:15).stroke(Color.rule))
                    }.buttonStyle(FlatButton(radius:15))
                }
            }.frame(maxWidth:850).padding(34).frame(maxWidth:.infinity)
        }
    }
    func detail(_ item: Account) -> String {
        if item.status == .vacant { return "Ayrı bir ChatGPT hesabı ekle" }
        if let question = item.pending.first { return question.title }
        if item.status == .offline { return item.notice }
        let last = item.transcript.entries.last
        if let last, last.kind != .user { return String(last.text.prefix(160)).replacingOccurrences(of:"**",with:"") }
        return item.threadName.nonempty ?? item.history.first?.title ?? "Yeni sohbete hazır"
    }
}
