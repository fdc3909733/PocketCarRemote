import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            ControlView()
                .tabItem { Label("控车", systemImage: "car.fill") }
            ParkingListView()
                .tabItem { Label("停车", systemImage: "parkingsign.circle") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
    }
}

// MARK: - 控车主页

struct ControlView: View {
    @EnvironmentObject private var relay: RelayClient
    @State private var pending: CarCommand?

    private let columns = [GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    statusCard

                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(CarCommand.allCases) { cmd in
                            commandButton(cmd)
                        }
                    }

                    HStack {
                        Image(systemName: "info.circle")
                        Text(relay.statusText)
                            .font(.footnote)
                        Spacer()
                        if relay.busy { ProgressView() }
                    }
                    .foregroundStyle(.secondary)

                    if !relay.log.isEmpty {
                        logCard
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("口袋遥控")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        Task { await relay.refreshStatus() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(relay.busy)
                }
            }
            .task { await relay.refreshStatus() }
            .alert(item: $pending) { cmd in
                Alert(title: Text(cmd.title),
                      message: Text(cmd.confirmText),
                      primaryButton: .default(Text("确认")) {
                          Task { await relay.send(cmd) }
                      },
                      secondaryButton: .cancel(Text("取消")))
            }
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "car.side.fill")
                    .font(.title2)
                Text("我的车")
                    .font(.headline)
                Spacer()
                Text(relay.snapshot?.locked == true ? "已锁" : (relay.snapshot?.locked == false ? "未锁" : "—"))
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color(.secondarySystemBackground), in: Capsule())
            }

            Divider()

            HStack(spacing: 24) {
                metric(title: "电量", value: relay.snapshot?.battery.map { "\($0)%" } ?? "—")
                metric(title: "续航", value: relay.snapshot?.rangeKm.map { "\($0) km" } ?? "—")
                metric(title: "车内", value: relay.snapshot?.cabinTemp.map { String(format: "%.1f°C", $0) } ?? "—")
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func metric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.body.weight(.medium)).monospacedDigit()
        }
    }

    private func commandButton(_ cmd: CarCommand) -> some View {
        Button {
            if cmd.needsConfirm { pending = cmd } else { Task { await relay.send(cmd) } }
        } label: {
            VStack(spacing: 10) {
                Image(systemName: cmd.symbol)
                    .font(.system(size: 28, weight: .medium))
                Text(cmd.title).font(.headline)
            }
            .frame(maxWidth: .infinity, minHeight: 108)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
        .disabled(relay.busy)
    }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("最近动作").font(.footnote).foregroundStyle(.secondary)
            ForEach(Array(relay.log.prefix(8).enumerated()), id: \.offset) { _, line in
                Text(line).font(.caption2).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - 停车

struct ParkingListView: View {
    @EnvironmentObject private var parking: ParkingStore
    @State private var editing: ParkingCard?

    var body: some View {
        NavigationStack {
            Group {
                if parking.cards.isEmpty {
                    ContentUnavailableViewCompat(title: "还没有记录",
                                                  message: "点右上角 + 记一次车位",
                                                  symbol: "parkingsign")
                } else {
                    List {
                        ForEach(parking.cards) { card in
                            Button {
                                editing = card
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(card.display).font(.headline)
                                    Text("\(card.time()) · 已停 \(card.elapsed())")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                        }
                        .onDelete { indexSet in
                            indexSet.map { parking.cards[$0] }.forEach(parking.remove)
                        }
                    }
                }
            }
            .navigationTitle("停车卡片")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        var card = ParkingCard()
                        card.parkedAt = Int64(Date().timeIntervalSince1970 * 1000)
                        editing = card
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(item: $editing) { card in
                ParkingEditView(card: card) { saved in
                    parking.upsert(saved)
                }
            }
        }
    }
}

struct ParkingEditView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ParkingCard
    private let onSave: (ParkingCard) -> Void

    init(card: ParkingCard, onSave: @escaping (ParkingCard) -> Void) {
        _draft = State(initialValue: card)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("楼层 / 区域 / 车位号") {
                    limitedField("楼层", text: $draft.floor, max: ParkingCard.maxFloor)
                    limitedField("区域", text: $draft.zone, max: ParkingCard.maxZone)
                    limitedField("车位号", text: $draft.number, max: ParkingCard.maxNumber)
                }
                Section("备注") {
                    limitedField("例如 靠近电梯口", text: $draft.note, max: ParkingCard.maxNote)
                }
                Section {
                    DatePicker("停车时间",
                               selection: Binding(
                                   get: { Date(timeIntervalSince1970: TimeInterval(draft.parkedAt) / 1000) },
                                   set: { draft.parkedAt = Int64($0.timeIntervalSince1970 * 1000) }),
                               displayedComponents: [.date, .hourAndMinute])
                }
            }
            .navigationTitle("记录车位")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(draft)
                        dismiss()
                    }
                    .disabled(draft.isEmpty)
                }
            }
        }
    }

    private func limitedField(_ label: String, text: Binding<String>, max: Int) -> some View {
        HStack {
            TextField(label, text: Binding(
                get: { text.wrappedValue },
                set: { text.wrappedValue = ParkingCard.clamp($0, max: max) }
            ))
            Spacer()
            Text("\(text.wrappedValue.utf16.count)/\(max)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }
}

/// iOS 17 之前没有 ContentUnavailableView，做个兼容壳。
struct ContentUnavailableViewCompat: View {
    let title: String
    let message: String
    let symbol: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 44)).foregroundStyle(.tertiary)
            Text(title).font(.headline)
            Text(message).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 设置

struct SettingsView: View {
    @EnvironmentObject private var relay: RelayClient
    @State private var draftURL: String = ""
    @State private var saved = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("例如 192.168.1.10:8787 或 https://car.example.com", text: $draftURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Button {
                        relay.baseURL = draftURL
                        saved = true
                        Task { await relay.refreshStatus() }
                    } label: {
                        Label("保存并测试连接", systemImage: "checkmark.circle")
                    }
                } header: {
                    Text("中转服务地址")
                } footer: {
                    Text("填家里那台常开安卓机所在的中转服务地址。iOS 端只负责发指令，真正的控车仍由安卓上的口袋车控执行。")
                }

                Section("当前状态") {
                    LabeledContent("已配置", value: relay.configured ? "是" : "否")
                    LabeledContent("状态", value: relay.statusText)
                }

                Section("怎么用") {
                    Text("1. 旧安卓机插电常开，装好口袋车控并授权 Shizuku。")
                    Text("2. 在中转服务里跑一个小脚本，轮询收到 lock/unlock/climate/find 后触发对应磁贴。")
                    Text("3. 这台 iPhone 填上中转地址，就能一键控车。")
                }
                .font(.footnote)
            }
            .navigationTitle("设置")
            .onAppear { draftURL = relay.baseURL }
        }
    }
}
