import SwiftUI

struct PhoneRow: Identifiable, Equatable {
    let id = UUID()
    var value: String
}

struct PersonFields: View {
    @Binding var birthday: Birthday
    @Binding var phoneRows: [PhoneRow]
    let phoneProblem: String?
    @FocusState private var focusedPhone: UUID?

    var body: some View {
        birthdaySection
        phonesSection
    }

    private var birthdaySection: some View {
        Section {
            HStack {
                TextField("年份（选填）", text: $birthday.year)
                    .keyboardType(.numberPad).accessibilityLabel("出生年份，选填")
                    .onChange(of: birthday.year) {
                        birthday.year = String(birthday.year.filter { $0.isASCII && $0.isNumber }.prefix(4))
                    }
                dateMenu("月", value: $birthday.month, maximum: 12)
                dateMenu("日", value: $birthday.day, maximum: 31)
                if !birthday.isEmpty {
                    Button("清空生日", systemImage: "xmark.circle.fill") { birthday = Birthday() }
                        .labelStyle(.iconOnly).foregroundStyle(.secondary).buttonStyle(.borderless)
                }
            }
        } header: {
            Text("生日")
        } footer: {
            if let message = birthday.problem { Text(message).foregroundStyle(.red) }
        }
    }

    private func dateMenu(_ unit: String, value: Binding<Int>, maximum: Int) -> some View {
        Picker("生日" + unit, selection: value) {
            Text(unit).tag(0)
            ForEach(1...maximum, id: \.self) { n in Text("\(n)\(unit)").tag(n) }
        }
        .labelsHidden().pickerStyle(.menu).buttonStyle(.borderless).fixedSize()
    }

    private var phonesSection: some View {
        Section {
            ForEach($phoneRows) { $row in
                let id = row.id
                HStack {
                    TextField("电话号码", text: $row.value)
                        .keyboardType(.phonePad).focused($focusedPhone, equals: id)
                    Button("移除号码", systemImage: "minus.circle.fill") {
                        phoneRows.removeAll { $0.id == id }
                    }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.red)
                }
            }
            Button("添加号码", systemImage: "plus.circle.fill") {
                let row = PhoneRow(value: "")
                phoneRows.append(row)
                focusedPhone = row.id
            }
        } header: {
            Text("电话")
        } footer: {
            if let phoneProblem { Text(phoneProblem).foregroundStyle(.red) }
            else if phoneRows.count > 1 { Text("联系人列表默认显示第一个号码。") }
        }
    }
}
