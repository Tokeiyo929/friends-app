import SwiftUI

struct ResumeView: View {
    @Environment(API.self) private var api
    @Environment(Routes.self) private var route
    @State private var data = Resource<[Entry]>()

    var body: some View {
        @Bindable var route = route
        List {
            if let entries = data.value {
                ForEach(Kind.allCases, id: \.self) { kind in
                    Section {
                        ForEach(entries.filter { $0.kind == kind }) { entry in
                            Button { route.editor = entry } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(entry.range).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                                    Text(entry.title).font(.headline)
                                    if !entry.subtitle.isEmpty { Text(entry.subtitle).font(.subheadline) }
                                    if !entry.detail.isEmpty {
                                        Text(entry.detail).font(.callout).foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle()).padding(.vertical, 6)
                            }
                            .buttonStyle(.plain).accessibilityHint("编辑经历")
                        }
                        Button("添加\(kind.label)", systemImage: "plus") {
                            route.editor = Entry(id: 0, kind: kind)
                        }
                    } header: {
                        Label(kind.label, systemImage: kind == .edu ? "graduationcap" : "briefcase")
                            .font(.headline).foregroundStyle(.primary)
                    }
                }
                .disabled(data.loading)
            }
        }
        .navigationTitle("个人履历")
        .loading(data) {
            if let entries = data.value, route.editor != nil { return entries }
            return try await api.resume()
        }
        .background {
            if data.value?.isEmpty == false { Color.clear.ready("resume") }
        }
        .sheet(item: $route.editor) { item in
            EntryEditor(entry: item) { result in
                var rows = data.value ?? []
                rows.removeAll { $0.id == (result?.id ?? item.id) }
                if let result { rows.append(result) }
                data.value = rows.sorted(by: Entry.newestFirst)
                route.editor = nil
            }
        }
    }
}

private struct EntryEditor: View {
    @Environment(API.self) private var api
    @Environment(\.dismiss) private var dismiss
    @State var entry: Entry
    let completed: (Entry?) -> Void
    @State private var saving = false
    @State private var failure: String?
    @State private var confirm = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("类型", selection: $entry.kind) {
                        ForEach(Kind.allCases, id: \.self) { Text($0.label).tag($0) }
                    }.pickerStyle(.segmented)
                    TextField(entry.kind == .edu ? "学校名称" : "公司名称", text: $entry.title, axis: .vertical)
                    TextField(entry.kind == .edu ? "专业、学位" : "职位", text: $entry.subtitle, axis: .vertical)
                }
                Section {
                    DateFields(title: "开始时间", value: $entry.startDate)
                    Toggle("至今", isOn: Binding(
                        get: { entry.endDate == nil },
                        set: { entry.endDate = $0 ? nil : entry.startDate }
                    ))
                    if let end = Binding($entry.endDate) {
                        DateFields(title: "结束时间", value: end)
                    }
                } footer: {
                    Text("只填年份即可，月份和日期可选。")
                }
                Section("详情") {
                    TextField("经历描述", text: $entry.detail, axis: .vertical).lineLimit(3...12)
                }
                if entry.id != 0 {
                    Button("删除这条经历", role: .destructive) { confirm = true }
                        .confirmationDialog("删除「\(entry.title)」？", isPresented: $confirm, titleVisibility: .visible) {
                            Button("删除", role: .destructive) { submit(delete: true) }
                        }
                }
            }
            .disabled(saving)
            .safeAreaInset(edge: .top) {
                if let failure { Text(failure).foregroundStyle(.red).padding(8) }
            }
            .navigationTitle(entry.id == 0 ? "添加经历" : "编辑经历")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() }
                    else { Button("保存") { submit(delete: false) } }
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .ready(entry.id == 0 ? "add" : "edit")
    }

    private func submit(delete: Bool) {
        guard !saving else { return }
        if !delete, let issue = entry.problem {
            failure = issue
            return
        }
        saving = true
        failure = nil
        Task {
            defer { saving = false }
            do {
                if delete {
                    try await api.delete(entry.id)
                    completed(nil)
                } else {
                    let saved = try await api.save(entry)
                    completed(saved)
                }
            } catch { failure = error.localizedDescription }
        }
    }
}

private struct DateFields: View {
    let title: String
    @Binding var value: String
    private var parts: [String] { value.components(separatedBy: "-") }

    var body: some View {
        VStack(alignment: .leading) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            HStack {
                TextField("年份", text: Binding(
                    get: { parts[0] },
                    set: { value = ([String($0.filter(\.isNumber).prefix(4))] + parts.dropFirst()).joined(separator: "-") }
                ))
                .accessibilityLabel(title + "年份").keyboardType(.numberPad)
                picker("月", index: 1, max: 12)
                picker("日", index: 2, max: 31).disabled(parts.count < 2)
            }
        }
    }

    private func picker(_ unit: String, index: Int, max: Int) -> some View {
        let selection = Binding<Int>(
            get: { parts.count > index ? Int(parts[index]) ?? 0 : 0 },
            set: { number in
                var fields = Array(parts.prefix(index))
                if number > 0 {
                    fields.append(String(format: "%02d", number))
                    fields.append(contentsOf: parts.dropFirst(index + 1))
                }
                value = fields.joined(separator: "-")
            })
        return Picker(title + unit, selection: selection) {
            Text("不填\(unit)").tag(0)
            ForEach(1...max, id: \.self) { Text("\($0)\(unit)").tag($0) }
        }
        .labelsHidden().pickerStyle(.menu).buttonStyle(.borderless)
    }
}
