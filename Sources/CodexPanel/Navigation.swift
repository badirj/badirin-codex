import SwiftUI

struct Sidebar: View {
    let panel: Panel
    var account: Account { panel.account }

    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:9) {
                Spacer()
                IconButton("sidebar.left","Kenar çubuğunu gizle") { panel.showSidebar = false }
            }.frame(height:46).padding(.trailing,9)
            HStack(spacing:10) {
                Mark(size:33)
                Text("Codex Panel").font(.system(size:18,weight:.bold)).tracking(-0.5)
            }.padding(.horizontal,20).padding(.bottom,20)
            Button { panel.overview = true } label: {
                HStack(spacing:12) {
                    Image(systemName:"square.grid.2x2").font(.system(size:15,weight:.medium))
                    Text("Tüm hesaplar").font(.system(size:13,weight:.medium))
                    Spacer()
                    if panel.working > 0 { SmallTag(title:"\(panel.working) aktif", color:.accentInk) }
                    else { key(0) }
                }.padding(.horizontal,11).frame(height:37)
            }.buttonStyle(FlatButton(active:panel.overview)).padding(.horizontal,11)
            HStack {
                SectionTitle(text:"HESAPLAR")
                Spacer()
                Text("\(panel.connected) / 5 bağlı").font(.system(size:11)).foregroundStyle(Color.soft)
            }.padding(.horizontal,21).padding(.top,20).padding(.bottom,7)
            ForEach(panel.accounts) { item in
                Button { panel.select(item.id) } label: {
                    HStack(spacing:10) {
                        Avatar(account:item)
                        VStack(alignment:.leading,spacing:3) {
                            Text(item.name).font(.system(size:13,weight:.medium)).lineLimit(1).truncationMode(.middle)
                            Text(item.stateText).foregroundStyle(item.unread || item.busy ? item.tint : Color.muted).font(.system(size:11.5))
                        }
                        Spacer(minLength:2)
                        if !item.pending.isEmpty { Image(systemName:"exclamationmark.circle.fill").foregroundStyle(.orange) }
                        else if item.busy || item.status == .connecting { ProgressView().controlSize(.small) }
                        else if item.unread { Circle().fill(item.tint).frame(width:8,height:8) }
                        else { key(item.id) }
                    }.padding(.horizontal,10).frame(height:51).frame(maxWidth:.infinity,alignment:.leading)
                }.buttonStyle(FlatButton(active:!panel.overview && panel.selected == item.id, radius:11))
                    .padding(.horizontal,11).padding(.vertical,1)
                    .help(item.identity?.email.nonempty ?? item.name)
            }
            Color.rule.frame(height:1).padding(.horizontal,20).padding(.top,16)
            if account.status == .ready && !panel.overview { History(account:account).id(account.id) }
            else { Spacer() }
            HStack(spacing:7) {
                Image(systemName:"lock.shield").font(.system(size:13))
                Text("Yerel Codex bağlantısı").font(.system(size:11.5,weight:.medium))
                Spacer()
                IconButton("gearshape","Hesap ayarları  ⌘,") { panel.settings = true }
            }.foregroundStyle(Color.muted).padding(.leading,20).padding(.trailing,10).padding(.bottom,11)
        }
    }

    func key(_ n: Int) -> some View {
        Text("⌘\(n)").font(.system(size:11,design:.rounded)).foregroundStyle(Color.soft).fixedSize()
    }
}

struct History: View {
    let account: Account
    @State private var query = ""
    @State private var searching = false
    var body: some View {
        VStack(spacing:4) {
            HStack(spacing:0) {
                SectionTitle(text:"SOHBETLER")
                Spacer()
                IconButton("magnifyingglass","Yüklenen sohbetlerde ara") { searching.toggle(); query = "" }
                IconButton("arrow.clockwise","Sohbetleri yenile") { Task { await account.refreshHistory() } }
            }.padding(.leading,21).padding(.trailing,12).padding(.top,7)
            if searching { TextField("Sohbet ara",text:$query).textFieldStyle(.roundedBorder).padding(.horizontal,14) }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:2) {
                    if account.history.isEmpty {
                        Text(account.loadingHistory ? "Yükleniyor…" : account.historyNote.nonempty ?? "Sohbetlerin burada görünecek.")
                            .font(.system(size:12)).foregroundStyle(Color.soft).padding(.horizontal,10).padding(.top,4)
                    }
                    ForEach(account.history.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }) { chat in
                        Button { Task { await account.open(chat) } } label: {
                            HStack(spacing:8) {
                                Image(systemName:"bubble.left").font(.system(size:12)).foregroundStyle(Color.soft)
                                Text(chat.title).font(.system(size:12.5)).lineLimit(1)
                                Spacer(minLength:0)
                            }.frame(height:31).padding(.horizontal,10)
                        }.buttonStyle(FlatButton(active:chat.id == account.threadID))
                            .disabled(!account.free).help(chat.title + "\n" + chat.cwd.path)
                    }
                    if account.historyCursor != nil {
                        Button("Daha fazla göster") { Task { await account.refreshHistory(more:true) } }
                            .buttonStyle(.link).padding(8).disabled(account.loadingHistory)
                    }
                }.padding(.horizontal,11)
            }
        }
    }
}

struct Header: View {
    let panel: Panel
    var account: Account { panel.account }
    var body: some View {
        HStack(spacing:9) {
            if !panel.showSidebar {
                Spacer().frame(width:55)
                IconButton("sidebar.left","Kenar çubuğunu göster") { panel.showSidebar = true }
            }
            if panel.overview {
                Label("Tüm hesaplar", systemImage:"square.grid.2x2").font(.system(size:14,weight:.semibold))
                Spacer()
                Button("Panele dön") { panel.select(panel.selected) }.buttonStyle(.link)
            } else {
                if account.status == .ready {
                    ProjectMenu(panel:panel,account:account)
                    if !account.threadName.isEmpty {
                        Text("/").foregroundStyle(Color.soft)
                        Text(account.threadName).lineLimit(1).font(.system(size:13,weight:.medium)).foregroundStyle(Color.muted)
                    }
                    Spacer(minLength:5)
                    if !panel.neighbours.isEmpty {
                        Menu {
                            ForEach(panel.neighbours,id:\.0.id) { link, ref, forward in
                                Button((forward ? "Devamı" : "Önceki sohbet") + " · Hesap \(ref.slot) · " + link.date.formatted(date:.abbreviated,time:.shortened)) {
                                    Task { await panel.navigate(to:ref) }
                                }
                            }
                        } label: { Image(systemName:"link").frame(width:24,height:28) }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Bağlı sohbetler")
                    }
                    if !account.diff.isEmpty {
                        IconButton("plus.forwardslash.minus","Değişiklikleri göster") { panel.changes = true }
                    }
                    if !account.transcript.entries.isEmpty {
                        Button { panel.showingTransfer = true } label: {
                            Label("Devret",systemImage:"arrow.left.arrow.right").font(.system(size:12,weight:.medium))
                                .padding(.horizontal,9).frame(height:31)
                        }.buttonStyle(FlatButton()).disabled(!account.free).help("Sohbeti başka bir hesapta sürdür")
                    }
                    IconButton("square.and.pencil","Yeni sohbet  ⌘N") { account.newChat() }.disabled(!account.free)
                } else {
                    Text("Hesap \(account.id)").font(.system(size:14,weight:.medium)); Spacer()
                }
                Color.rule.frame(width:1,height:21).padding(.horizontal,3)
                Button { panel.settings = true } label: {
                    HStack(spacing:7) {
                        Avatar(account:account,size:28)
                        Image(systemName:"chevron.down").font(.system(size:10,weight:.semibold)).foregroundStyle(Color.soft)
                    }.padding(5)
                }.buttonStyle(FlatButton()).help("Hesap ayarları ve kullanım")
            }
        }.padding(.horizontal,20).frame(height:58)
    }
}

struct ProjectMenu: View {
    let panel: Panel
    let account: Account
    var body: some View {
        Menu {
            Button("Proje klasörü seç…") { panel.chooseProject() }
            Button("Finder’da göster") {
                if account.project.path == account.runtime.workspace(account.id).path { try? account.runtime.prepareWorkspace(account.id) }
                do {
                    try Runtime.checkProject(account.project, runtime: account.runtime)
                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath:account.project.path)
                } catch { account.notice = error.localizedDescription }
            }
            Divider()
            Button("Hesaba özel klasör") { account.selectProject(account.runtime.workspace(account.id)) }
            ForEach(account.recent, id:\.path) { folder in
                Button(folder.path.abbreviated) { account.selectProject(folder) }
            }
        } label: {
            HStack(spacing:8) {
                Image(systemName:"folder").foregroundStyle(Color.muted)
                Text(account.project.path == account.runtime.workspace(account.id).path ? "Kişisel klasör" : account.project.lastPathComponent)
                    .font(.system(size:13,weight:.semibold)).lineLimit(1).truncationMode(.middle)
                Image(systemName:"chevron.down").font(.system(size:10,weight:.semibold)).foregroundStyle(Color.muted)
            }.frame(height:30)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal:true,vertical:true)
            .frame(maxWidth:210,alignment:.leading).clipped().disabled(!account.free).help(account.project.path)
    }
}

extension String {
    var abbreviated: String { (self as NSString).abbreviatingWithTildeInPath }
}
