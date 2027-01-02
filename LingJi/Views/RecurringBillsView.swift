import SwiftUI
import SwiftData

struct RecurringBillsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \RecurringRule.createdAt, order: .reverse) private var rules: [RecurringRule]
    @Query(sort: \Account.createdAt) private var accounts: [Account]

    @State private var showingEditor = false
    @State private var editingRule: RecurringRule? = nil
    @State private var toastText = ""

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            ScrollView {
                VStack(spacing: 14) {
                    if rules.isEmpty {
                        emptyState
                    } else {
                        ForEach(rules) { rule in
                            ruleCard(rule)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("周期记账")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("完成") {
                    dismiss()
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editingRule = nil
                    showingEditor = true
                } label: {
                    Label("新增", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showingEditor) {
            RecurringRuleEditorSheet(
                existing: editingRule,
                accounts: accounts
            )
        }
        .onAppear {
            let count = RecurringBillService.processDueRules(context: context)
            if count > 0 {
                toastText = "已自动入账 \(count) 笔周期账单"
            }
        }
        .overlay(alignment: .bottom) {
            if !toastText.isEmpty {
                Text(toastText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.78), in: Capsule())
                    .padding(.bottom, 24)
                    .transition(.opacity)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                            withAnimation { toastText = "" }
                        }
                    }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "repeat.circle")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(.secondary)
            Text("暂无周期记账")
                .font(.headline)
                .foregroundStyle(.primary)
            Text("设置房租、宽带、会员等固定收支，到期自动入账。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button {
                editingRule = nil
                showingEditor = true
            } label: {
                Text("添加周期记账")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .liquidGlassActionButton(in: Capsule(), tint: .accentColor)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, 20)
        .liquidGlassCard(cornerRadius: 22)
    }

    private func ruleCard(_ rule: RecurringRule) -> some View {
        let meta = CategoryMeta.meta(for: rule.category, direction: rule.direction)
        let sign = rule.direction == .income ? "+" : "-"
        let amountColor: Color = rule.direction == .income ? .green : .primary

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(hex: meta.colorHex).opacity(rule.isEnabled ? 0.16 : 0.08))
                    Image(systemName: meta.sfSymbol)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(rule.isEnabled ? Color(hex: meta.colorHex) : .secondary)
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 3) {
                    Text(rule.name.isEmpty ? rule.category : rule.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(rule.isEnabled ? .primary : .secondary)
                        .lineLimit(1)
                    Text(CategoryMeta.displayPath(for: rule.category, direction: rule.direction))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                Text("\(sign)¥\(String(format: "%.2f", rule.amount))")
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(rule.isEnabled ? amountColor : .secondary)
            }

            Divider().opacity(0.35)

            HStack(spacing: 8) {
                Label(rule.summarySchedule, systemImage: "repeat")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)

                Text("·")
                    .foregroundStyle(.tertiary)

                if rule.isCompleted {
                    Text("已结束 \(rule.executedCount)/\(rule.maxOccurrences)次")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                } else {
                    Text(rule.isEnabled ? "下次 \(rule.nextDueText)" : "已暂停")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(rule.isEnabled ? Color.accentColor : .secondary)
                        .lineLimit(1)

                    if rule.maxOccurrences > 0 {
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text("\(rule.executedCount)/\(rule.maxOccurrences)次")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if !rule.accountNameSnapshot.isEmpty && !rule.isCompleted {
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(rule.accountNameSnapshot)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if rule.isCompleted {
                    Text("已结束")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                } else {
                    Toggle("", isOn: Binding(
                        get: { rule.isEnabled },
                        set: { enabled in
                            rule.isEnabled = enabled
                            if enabled && rule.nextDueDate < Date() {
                                rule.nextDueDate = RecurringBillService.computeFirstDueDate(
                                    frequency: rule.frequency,
                                    dayOfMonth: rule.dayOfMonth,
                                    weekday: rule.weekday,
                                    intervalDays: rule.intervalDays,
                                    hour: rule.hour,
                                    minute: rule.minute,
                                    startDate: Date()
                                )
                            }
                            try? context.save()
                            RecurringBillService.rescheduleReminders(for: rules)
                        }
                    ))
                    .labelsHidden()
                    .scaleEffect(0.85)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .liquidGlassCard(cornerRadius: 20)
        .onTapGesture {
            editingRule = rule
            showingEditor = true
        }
        .contextMenu {
            Button {
                RecurringBillService.executeNow(rule, context: context)
                toastText = "已立即记一笔「\(rule.name)」"
            } label: {
                Label("立即记一笔", systemImage: "plus.circle")
            }
            Button {
                editingRule = rule
                showingEditor = true
            } label: {
                Label("编辑", systemImage: "pencil")
            }
            Button(role: .destructive) {
                context.delete(rule)
                try? context.save()
                RecurringBillService.rescheduleReminders(for: rules.filter { $0.id != rule.id })
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }
}

private struct RecurringRuleEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    let existing: RecurringRule?
    let accounts: [Account]

    @State private var name: String = ""
    @State private var direction: BillDirection = .expense
    @State private var amountText: String = ""
    @State private var category: String = "住房"
    @State private var selectedAccountId: UUID? = nil
    @State private var note: String = ""
    @State private var frequency: RecurringFrequency = .monthly
    @State private var dayOfMonth: Int = 5
    @State private var weekday: Int = 2
    @State private var intervalDays: Int = 7
    @State private var timeDate: Date = {
        var c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        c.hour = 9
        c.minute = 0
        return Calendar.current.date(from: c) ?? Date()
    }()
    @State private var startDate: Date = Date()
    @State private var hasOccurrenceLimit: Bool = false
    @State private var maxOccurrences: Int = 12
    @State private var executedCount: Int = 0
    @State private var isEnabled: Bool = true
    @State private var showingDeleteConfirm = false

    private var previewNextDue: Date {
        let tc = Calendar.current.dateComponents([.hour, .minute], from: timeDate)
        return RecurringBillService.computeFirstDueDate(
            frequency: frequency,
            dayOfMonth: dayOfMonth,
            weekday: weekday,
            intervalDays: intervalDays,
            hour: tc.hour ?? 9,
            minute: tc.minute ?? 0,
            startDate: startDate
        )
    }

    private var previewNextDueText: String {
        let df = DateFormatter()
        df.dateFormat = "yyyy年M月d日 HH:mm"
        return df.string(from: previewNextDue)
    }

    private var categoryChoices: [String] {
        var list: [String] = []
        for g in CategoryMeta.groups(for: direction) {
            list.append(g.primary.name)
            for sub in g.children {
                list.append(sub.name)
            }
        }
        if !list.contains(category) {
            list.insert(category, at: 0)
        }
        return list
    }

    private var canSave: Bool {
        let amt = Double(amountText.trimmingCharacters(in: .whitespaces)) ?? 0
        return amt > 0 && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if RecordingMode.current == .both {
                        Picker("类型", selection: $direction) {
                            Text("支出").tag(BillDirection.expense)
                            Text("收入").tag(BillDirection.income)
                        }
                        .pickerStyle(.segmented)
                    }

                    TextField("名称（如 房租 / 宽带 / 工资）", text: $name)

                    HStack {
                        Text("金额")
                        Spacer()
                        Text("¥")
                            .foregroundStyle(.secondary)
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.headline.monospacedDigit())
                    }
                }

                Section("重复周期") {
                    Picker("频率", selection: $frequency) {
                        ForEach(RecurringFrequency.allCases) { f in
                            Text(f.displayName).tag(f)
                        }
                    }

                    switch frequency {
                    case .monthly:
                        Picker("每月几号", selection: $dayOfMonth) {
                            ForEach(1...31, id: \.self) { d in
                                Text("\(d) 号").tag(d)
                            }
                        }
                        if dayOfMonth >= 29 {
                            Text("遇到天数不足的小月（如 2 月）会自动按当月最后一天记账。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                    case .weekly:
                        Picker("每周几", selection: $weekday) {
                            Text("周一").tag(2)
                            Text("周二").tag(3)
                            Text("周三").tag(4)
                            Text("周四").tag(5)
                            Text("周五").tag(6)
                            Text("周六").tag(7)
                            Text("周日").tag(1)
                        }

                    case .daily:
                        EmptyView()

                    case .intervalDays:
                        Stepper("每隔 \(intervalDays) 天", value: $intervalDays, in: 1...365)
                    }

                    DatePicker("开始日期", selection: $startDate, displayedComponents: .date)
                    DatePicker("记账时间", selection: $timeDate, displayedComponents: .hourAndMinute)

                    Toggle("按次数自动结束", isOn: $hasOccurrenceLimit)

                    if hasOccurrenceLimit {
                        HStack {
                            Text("总执行次数")
                            Spacer()
                            TextField("12", value: $maxOccurrences, format: .number)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 56)
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                            Text("次")
                                .foregroundStyle(.secondary)
                            Stepper("", value: $maxOccurrences, in: 1...999)
                                .labelsHidden()
                        }

                        if existing != nil {
                            HStack {
                                Text("已执行进度")
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(executedCount) / \(max(1, maxOccurrences)) 次")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(executedCount >= max(1, maxOccurrences) ? .orange : .secondary)
                                if executedCount > 0 {
                                    Button("重置") {
                                        executedCount = 0
                                        isEnabled = true
                                    }
                                    .font(.caption.weight(.medium))
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }
                        }
                    }

                    HStack {
                        Text("下次自动入账")
                            .foregroundStyle(.secondary)
                        Spacer()
                        if hasOccurrenceLimit && executedCount >= max(1, maxOccurrences) {
                            Text("已达上限（自动结束）")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.orange)
                        } else {
                            Text(previewNextDueText)
                                .font(.subheadline.weight(.medium).monospacedDigit())
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }

                Section("归属信息") {
                    Picker("分类", selection: $category) {
                        ForEach(categoryChoices, id: \.self) { cat in
                            Text(CategoryMeta.displayPath(for: cat, direction: direction)).tag(cat)
                        }
                    }

                    if RecordingMode.current == .both || !accounts.isEmpty {
                        Picker("账户", selection: $selectedAccountId) {
                            Text("不指定账户").tag(UUID?.none)
                            ForEach(accounts) { acc in
                                Text(acc.name).tag(UUID?.some(acc.id))
                            }
                        }
                    }

                    TextField("备注（可选）", text: $note)
                    Toggle("启用此规则", isOn: $isEnabled)
                }

                if let existing {
                    Section {
                        Button {
                            RecurringBillService.executeNow(existing, context: context)
                            dismiss()
                        } label: {
                            Label("立即记一笔", systemImage: "plus.circle.fill")
                        }

                        Button(role: .destructive) {
                            showingDeleteConfirm = true
                        } label: {
                            Label("删除此周期记账", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(existing == nil ? "新增周期记账" : "编辑周期记账")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(!canSave)
                }
            }
            .onAppear { loadExisting() }
            .onChange(of: direction) { _, newDir in
                let valid = CategoryMeta.groups(for: newDir)
                if let first = valid.first?.children.first?.name ?? valid.first?.primary.name,
                   !categoryChoices.contains(category) {
                    category = first
                }
            }
            .confirmationDialog("删除这条周期记账？", isPresented: $showingDeleteConfirm, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    if let existing {
                        context.delete(existing)
                        try? context.save()
                        let all = (try? context.fetch(FetchDescriptor<RecurringRule>())) ?? []
                        RecurringBillService.rescheduleReminders(for: all)
                    }
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("已自动记入的历史账单不会被删除。")
            }
        }
    }

    private func loadExisting() {
        guard let existing else {
            let groups = CategoryMeta.groups(for: direction)
            if let house = groups.first(where: { $0.primary.name == "住房" })?.children.first?.name
                ?? groups.first(where: { $0.primary.name == "住房" })?.primary.name {
                category = house
            } else if let first = groups.first?.children.first?.name ?? groups.first?.primary.name {
                category = first
            }
            return
        }
        name = existing.name
        direction = existing.direction
        amountText = existing.amount > 0 ? String(format: "%.2f", existing.amount).replacingOccurrences(of: ".00", with: "") : ""
        category = existing.category
        selectedAccountId = existing.accountId
        note = existing.note
        frequency = existing.frequency
        dayOfMonth = existing.dayOfMonth
        weekday = existing.weekday
        intervalDays = existing.intervalDays
        startDate = existing.startDate
        hasOccurrenceLimit = existing.maxOccurrences > 0
        maxOccurrences = existing.maxOccurrences > 0 ? existing.maxOccurrences : 12
        executedCount = existing.executedCount
        isEnabled = existing.isEnabled
        var c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        c.hour = existing.hour
        c.minute = existing.minute
        if let d = Calendar.current.date(from: c) {
            timeDate = d
        }
    }

    private func save() {
        let amt = Double(amountText.trimmingCharacters(in: .whitespaces)) ?? 0
        guard amt > 0 else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        let tc = Calendar.current.dateComponents([.hour, .minute], from: timeDate)
        let h = tc.hour ?? 9
        let m = tc.minute ?? 0
        let acc = selectedAccountId.flatMap { id in accounts.first(where: { $0.id == id }) }
        let nextDue = RecurringBillService.computeFirstDueDate(
            frequency: frequency,
            dayOfMonth: dayOfMonth,
            weekday: weekday,
            intervalDays: intervalDays,
            hour: h,
            minute: m,
            startDate: startDate
        )

        let finalMax = hasOccurrenceLimit ? max(1, min(999, maxOccurrences)) : 0
        let finalEnabled = (finalMax > 0 && executedCount >= finalMax) ? false : isEnabled

        if let existing {
            existing.name = trimmedName
            existing.direction = direction
            existing.amount = amt
            existing.category = category
            existing.accountId = acc?.id
            existing.accountNameSnapshot = acc?.name ?? ""
            existing.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
            existing.frequency = frequency
            existing.dayOfMonth = dayOfMonth
            existing.weekday = weekday
            existing.intervalDays = intervalDays
            existing.hour = h
            existing.minute = m
            existing.startDate = startDate
            existing.nextDueDate = nextDue
            existing.maxOccurrences = finalMax
            existing.executedCount = executedCount
            existing.isEnabled = finalEnabled
        } else {
            let rule = RecurringRule(
                name: trimmedName,
                direction: direction,
                amount: amt,
                category: category,
                accountId: acc?.id,
                accountNameSnapshot: acc?.name ?? "",
                note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                frequency: frequency,
                intervalDays: intervalDays,
                dayOfMonth: dayOfMonth,
                weekday: weekday,
                hour: h,
                minute: m,
                startDate: startDate,
                nextDueDate: nextDue,
                maxOccurrences: finalMax,
                executedCount: 0,
                isEnabled: finalEnabled
            )
            context.insert(rule)
        }

        try? context.save()
        RecurringBillService.processDueRules(context: context)
        dismiss()
    }
}
