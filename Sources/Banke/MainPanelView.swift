import SwiftUI
import AppKit
import BankeCore

enum PanelTab { case pending, done }

@MainActor
final class PanelState: ObservableObject {
    @Published var tab: PanelTab = .pending
    @Published var editingID: UUID?
    @Published var draft: String = ""
    @Published var soundEnabled: Bool = Prefs.soundEnabled
    @Published var launchAtLogin: Bool = LaunchAtLogin.isEnabled
    @Published var launchError: String?
    @Published var focusTrigger: Int = 0
    @Published var hint: String?
    /// 正在播放「划掉」动画的待办。
    @Published var completingIDs: Set<UUID> = []
}

enum CompletionFeedback {
    /// 完成时的清脆提示音 + 轻微触觉；遵循「提示音」开关。
    static func play() {
        if Prefs.soundEnabled {
            let sound = NSSound(named: "Glass") ?? NSSound(named: "Pop") ?? NSSound(named: "Tink")
            sound?.volume = 0.8
            sound?.play()
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }
}

struct MainPanelView: View {
    @ObservedObject var store: TodoStore
    @ObservedObject var state: PanelState
    var onTestReminder: () -> Void
    var onQuit: () -> Void

    @FocusState private var editFocused: Bool

    var body: some View {
        ZStack {
            VisualEffectBackground(material: .popover)
            VStack(spacing: 0) {
                header
                inputRow
                list
                footer
            }
        }
        .frame(width: 372, height: 480)
        .clipShape(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75)
        )
        .onAppear {
            state.launchAtLogin = LaunchAtLogin.isEnabled
            state.soundEnabled = Prefs.soundEnabled
            state.focusTrigger += 1
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("半刻")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Theme.ink)
                if store.overdueCount > 0 {
                    Text("\(store.overdueCount) 条已到点")
                        .font(.system(size: 10.5))
                        .foregroundColor(Theme.clay)
                } else {
                    Text("待办备忘")
                        .font(.system(size: 10.5))
                        .foregroundColor(Theme.secondary)
                }
            }
            Spacer()
            segment
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var segment: some View {
        HStack(spacing: 2) {
            segmentItem("待办", store.pendingCount, .pending)
            segmentItem("已完成", store.completed.count, .done)
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.segmentTrack))
    }

    private func segmentItem(_ title: String, _ count: Int, _ tab: PanelTab) -> some View {
        let selected = state.tab == tab
        return Button {
            state.tab = tab
            state.editingID = nil
        } label: {
            HStack(spacing: 4) {
                Text(title)
                Text("\(count)")
                    .foregroundColor(selected ? Theme.secondary : Theme.tertiary)
                    .monospacedDigit()
            }
            .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
            .foregroundColor(selected ? Theme.ink : Theme.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .fill(selected ? Theme.segmentThumb : Color.clear)
                    .shadow(color: selected ? Color.black.opacity(0.10) : .clear, radius: 1.5, y: 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var inputRow: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle")
                    .font(.system(size: 14))
                    .foregroundColor(Theme.tertiary)
                ReturnTextField(
                    text: $state.draft,
                    placeholder: "记一件事，回车添加",
                    focusTrigger: state.focusTrigger,
                    onReturn: { addDraft(frequency: nil) })
                    .frame(height: 20)
                PullAddButtonRepresentable(
                    draftIsEmpty: { state.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty },
                    onCommit: { freq in addDraft(frequency: freq) },
                    onEmptyRelease: {
                        state.hint = "先写下要做的事，再添加"
                        state.focusTrigger += 1
                    })
                    .frame(width: 62, height: 26)
            }
            .padding(.leading, 10)
            .padding(.trailing, 5)
            .padding(.vertical, 5)
            .glassCard(radius: Theme.cardRadius, fill: Theme.fieldFill)

            HStack(spacing: 4) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 8.5))
                Text(state.hint ?? "点击添加，或按住「添加」往外拖拉设定提醒")
                    .font(.system(size: 10.5))
            }
            .foregroundColor(state.hint == nil ? Theme.tertiary : Theme.clay)
            .padding(.leading, 4)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private func addDraft(frequency: ReminderFrequency?) {
        let f = frequency ?? .defaultFrequency
        if store.add(state.draft, frequency: f) != nil {
            state.draft = ""
            state.tab = .pending
            state.hint = nil
        } else {
            state.hint = "先写下要做的事，再添加"
        }
        state.focusTrigger += 1
    }

    private var list: some View {
        let rows: [TodoItem] = state.tab == .pending
            ? store.pending
            : store.completed + store.items.filter { state.completingIDs.contains($0.id) && $0.isDone }
        return ScrollView {
            LazyVStack(spacing: 6) {
                if rows.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: state.tab == .pending ? "checklist" : "checkmark.circle")
                            .font(.system(size: 22, weight: .light))
                            .foregroundColor(Theme.tertiary)
                        Text(state.tab == .pending ? "还没有待办" : "还没有已完成的事项")
                            .font(.system(size: 12))
                            .foregroundColor(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 56)
                }
                ForEach(rows) { item in
                    TodoRowView(item: item, store: store, state: state, editFocused: $editFocused)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
        }
        .frame(maxHeight: .infinity)
    }

    private var footer: some View {
        VStack(spacing: 6) {
            Rectangle().fill(Theme.separator).frame(height: 0.5)
            if let err = store.lastError ?? state.launchError {
                Text(err)
                    .font(.system(size: 10))
                    .foregroundColor(Theme.clay)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                if state.tab == .done && !store.completed.isEmpty {
                    Button("清理已完成") { store.clearCompleted() }
                        .buttonStyle(GlassButtonStyle(kind: .quiet))
                }
                Button {
                    onTestReminder()
                } label: {
                    Label("测试提醒", systemImage: "bell.badge")
                }
                .buttonStyle(GlassButtonStyle())
                .help("从状态栏图标下方弹出一张提醒卡片")
                Spacer()
                Toggle("提示音", isOn: Binding(
                    get: { state.soundEnabled },
                    set: { state.soundEnabled = $0; Prefs.soundEnabled = $0 }))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .foregroundColor(Theme.secondary)
                Toggle("开机自启", isOn: Binding(
                    get: { state.launchAtLogin },
                    set: { on in
                        do {
                            try LaunchAtLogin.set(on)
                            state.launchError = nil
                        } catch {
                            state.launchError = "开机自启设置失败：\(error.localizedDescription)"
                        }
                        state.launchAtLogin = LaunchAtLogin.isEnabled
                    }))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .foregroundColor(Theme.secondary)
                Button("退出", action: onQuit)
                    .buttonStyle(GlassButtonStyle(kind: .quiet))
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }
}

struct TodoRowView: View {
    let item: TodoItem
    @ObservedObject var store: TodoStore
    @ObservedObject var state: PanelState
    var editFocused: FocusState<Bool>.Binding

    @State private var editText = ""
    @State private var hovering = false
    @State private var showCustom = false
    @State private var customText = ""
    @State private var strikeProgress: CGFloat = 0
    @State private var fadingOut = false

    private var isEditing: Bool { state.editingID == item.id }
    private var overdue: Bool { item.isDue(at: store.now) }

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Button {
                handleCheck()
            } label: {
                ZStack {
                    Circle()
                        .strokeBorder(shownDone ? Theme.forest : Theme.secondary.opacity(0.55), lineWidth: 1.2)
                        .background(Circle().fill(shownDone ? Theme.forest : Color.clear))
                    if shownDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
                .frame(width: 16, height: 16)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.top, 1)
            .help(item.isDone ? "恢复为未完成" : "标记完成")

            VStack(alignment: .leading, spacing: 4) {
                if isEditing {
                    TextField("修改内容", text: $editText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundColor(Theme.ink)
                        .focused(editFocused)
                        .onSubmit(commitEdit)
                        .onExitCommand { state.editingID = nil }
                } else {
                    HStack(spacing: 4) {
                        if item.isPinned && !item.isDone {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                                .foregroundColor(Theme.accent)
                        }
                        Text(item.title)
                            .font(.system(size: 13))
                            .foregroundColor(shownDone ? Theme.secondary : Theme.ink)
                            .strikethrough(item.isDone && !completing, color: Theme.secondary)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .overlay(alignment: .leading) {
                                if completing {
                                    GeometryReader { geo in
                                        Rectangle()
                                            .fill(Theme.forest.opacity(0.85))
                                            .frame(width: geo.size.width * strikeProgress, height: 1.3)
                                            .position(x: geo.size.width * strikeProgress / 2, y: geo.size.height / 2)
                                    }
                                    .allowsHitTesting(false)
                                }
                            }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2, perform: beginEdit)
                }

                if !item.isDone {
                    metaLine(showCaption: true, compact: true)
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 1) {
                if isEditing {
                    iconButton("checkmark", "保存", commitEdit)
                } else {
                    if !item.isDone {
                        iconButton(item.isPinned ? "pin.slash" : "pin", item.isPinned ? "取消置顶" : "置顶") {
                            store.togglePin(item.id)
                        }
                    }
                    iconButton("pencil", "编辑", beginEdit)
                }
                iconButton("trash", "删除") { store.delete(item.id) }
            }
            .opacity(hovering || isEditing ? 1 : 0.25)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(hovering ? Theme.cardFillHover : Theme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [Theme.highlight, overdue ? Theme.clay.opacity(0.45) : Theme.hairline], startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .opacity(fadingOut ? 0 : (completing ? 0.72 : 1))
        .scaleEffect(fadingOut ? 0.97 : 1, anchor: .top)
        .allowsHitTesting(!completing)
        .onHover { hovering = $0 }
    }

    private var completing: Bool { state.completingIDs.contains(item.id) }
    private var shownDone: Bool { item.isDone || completing }

    private func handleCheck() {
        if item.isDone {
            store.toggleDone(item.id)
            return
        }
        guard !completing else { return }
        CompletionFeedback.play()
        strikeProgress = 0
        fadingOut = false
        withAnimation(.easeOut(duration: 0.18)) { state.completingIDs.insert(item.id) }
        withAnimation(.easeOut(duration: 0.30)) { strikeProgress = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
            withAnimation(.easeInOut(duration: 0.12)) { fadingOut = true }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.54) {
            withAnimation(.easeInOut(duration: 0.2)) {
                store.setDone(item.id, true)
                state.completingIDs.remove(item.id)
            }
            strikeProgress = 0
            fadingOut = false
        }
    }


    private func metaLine(showCaption: Bool, compact: Bool) -> some View {
        HStack(spacing: compact ? 5 : 8) {
            frequencyMenu
            if showCaption {
                Text(compact ? item.reminderCaption(now: store.now).replacingOccurrences(of: "后提醒", with: "后") : item.reminderCaption(now: store.now))
                    .font(.system(size: 10.5))
                    .foregroundColor(overdue ? Theme.clay : Theme.secondary)
                    .lineLimit(1)
            }
            if !overdue, let next = item.nextReminderAt, !item.frequency.isOff {
                Text(ReminderTimeFormat.triggerText(for: next, now: store.now))
                    .font(.system(size: 10))
                    .foregroundColor(Theme.tertiary)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var frequencyMenu: some View {
        Menu {
            ForEach(ReminderFrequency.presets, id: \.self) { f in
                Button {
                    store.setFrequency(item.id, f)
                } label: {
                    if f == item.frequency {
                        Label(f.label, systemImage: "checkmark")
                    } else {
                        Text(f.label)
                    }
                }
            }
            Divider()
            Button("自定义分钟…") {
                customText = item.frequency.minutes.map(String.init) ?? "30"
                showCustom = true
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: item.frequency.isOff ? "bell.slash" : "bell")
                    .font(.system(size: 9))
                Text(item.frequency.shortLabel)
                    .font(.system(size: 10.5, weight: .medium))
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .semibold))
            }
            .foregroundColor(item.frequency.isOff ? Theme.secondary : Theme.accent)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Theme.accent.opacity(item.frequency.isOff ? 0.06 : 0.10)))
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("调整这条待办的提醒频率")
        .popover(isPresented: $showCustom, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text("自定义提醒间隔（分钟）")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.ink)
                HStack(spacing: 6) {
                    TextField("分钟", text: $customText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 70)
                        .onSubmit(applyCustom)
                    Button("确定", action: applyCustom)
                        .buttonStyle(GlassButtonStyle(kind: .primary))
                }
                Text("例如 20 = 每 20 分钟，180 = 每 3 小时")
                    .font(.system(size: 10))
                    .foregroundColor(Theme.secondary)
            }
            .padding(12)
        }
    }

    private func applyCustom() {
        if let m = Int(customText.trimmingCharacters(in: .whitespaces)), m > 0, m <= 60 * 24 * 365 {
            store.setFrequency(item.id, ReminderFrequency(minutes: m))
        }
        showCustom = false
    }

    private func iconButton(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundColor(Theme.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func beginEdit() {
        editText = item.title
        state.editingID = item.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { editFocused.wrappedValue = true }
    }

    private func commitEdit() {
        store.rename(item.id, editText)
        state.editingID = nil
    }
}
