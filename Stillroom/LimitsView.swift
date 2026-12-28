import AppKit
import SwiftUI

extension Desk {
    var limits: LimitSettings {
        get { library.limits ?? LimitSettings() }
        set { library.limits = newValue }
    }
    var eligible:[(id:String, name:String)] {
        var ids = Set(limits.rules.map(\.id))
        var result:[(id:String,name:String)] = []
        for app in apps {
            if let id = Bundle(url:app.url)?.bundleIdentifier, LimitSettings.allowed(id), ids.insert(id).inserted {
                result.append((id,app.name))
            }
        }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let id = app.bundleIdentifier, LimitSettings.allowed(id), ids.insert(id).inserted {
                result.append((id,app.localizedName ?? id))
            }
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    func modifyLimits(_ change:(inout LimitSettings)->Void) {
        var data = limits
        change(&data)
        limits = data
        save()
        if !data.enabled { blockedID = nil }
    }
    func ruleBinding(_ id:String) -> Binding<AppRule> {
        Binding(get:{ self.limits.rules.first { $0.id == id } ?? AppRule(id:id,name:"") },set:{ rule in
            self.modifyLimits { if let i = $0.rules.firstIndex(where:{ $0.id == id }) { $0.rules[i] = rule } }
        })
    }
    func allowFive(_ id:String) {
        modifyLimits { settings in
            if let index = settings.rules.firstIndex(where:{ $0.id == id }) {
                settings.rules[index].passUntil = Date().addingTimeInterval(300)
            }
        }
        blockedID = nil
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier:id).first {
            app.unhide(); app.activate(options:[])
        }
    }
    func enforceLimits(count:Bool) {
        guard limits.enabled, let app = NSWorkspace.shared.frontmostApplication,
              app.activationPolicy == .regular, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let id = app.bundleIdentifier, LimitSettings.allowed(id),
              let i = limits.rules.firstIndex(where:{$0.id == id}) else { return }
        let time = Date()
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:.init(rawValue:UInt32.max) ?? .null)
        var data = limits
        let reason = data.rules[i].tick(at:time,focusing:clock.running,active:count && idle < 120)
        if data != limits {
            limits = data
            if data.rules[i].seconds % 15 == 0 || reason != nil { save() }
        }
        guard let reason, !app.isHidden, app.isActive, time.timeIntervalSince(lastBlock) > 0.7 else { return }
        lastBlock = time
        let hidden = app.hide()
        blockMessage = hidden ? reason : "macOS declined to hide this app."
        blockedID = id
        if let window = NSApp.windows.first(where:{ $0.title == "Stillroom" && !($0 is NSPanel) }) {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps:true)
        }
    }
}
struct RuleView: View {
    @EnvironmentObject var d:Desk
    @Binding var rule: AppRule
    var body: some View {
        Section {
            HStack {
                Text(rule.name).font(.headline)
                Spacer()
                Button("Remove",role:.destructive) {
                    let id = rule.id
                    d.modifyLimits { $0.rules.removeAll { $0.id == id } }
                }
            }
            Toggle("Pause during focus sessions",isOn:$rule.focus)
            Toggle("Daily time limit",isOn:$rule.daily)
            if rule.daily {
                Stepper("\(rule.minutes) minutes per day",value:$rule.minutes,in:1...720)
                ProgressView(value:Double(min(rule.seconds,rule.minutes*60)),total:Double(rule.minutes*60))
                HStack {
                    Text("\(rule.used(at:d.now)/60) min \(rule.used(at:d.now)%60) sec today").foregroundStyle(.secondary)
                    Spacer(); Button("Reset time") { rule.seconds = 0 }
                }
            }
            Toggle("Scheduled pause",isOn:$rule.scheduled)
            if rule.scheduled {
                Stepper("From \(rule.from):00",value:$rule.from,in:0...23)
                Stepper("Until \(rule.until):00",value:$rule.until,in:0...23)
                if rule.from == rule.until { Text("Matching hours pause the app all day.") }
            }
            if let end = rule.passUntil, end > d.now {
                Button("End five-minute pass") { rule.passUntil = nil }
            } else if d.limits.enabled, let why = rule.reason(at:d.now,focusing:d.clock.running) {
                HStack { Text(why); Spacer(); Button("Allow 5 min") { d.allowFive(rule.id) } }
            }
        }
    }
}
struct AppLimitsView: View {
    @EnvironmentObject var d:Desk
    @State private var choices:[(id:String,name:String)] = []
    var body: some View {
        Section("App limits") {
            Toggle("Pause selected apps",isOn:Binding(get:{ d.limits.enabled },set:{ value in d.modifyLimits { $0.enabled = value } }))
            Text("Choose apps to hide during focus sessions, scheduled breaks or after a daily limit. They keep running and your work stays open.").font(.callout).foregroundStyle(.secondary)
            HStack {
                Menu("Add application") {
                    ForEach(choices.filter { choice in !d.limits.rules.contains { $0.id == choice.id } },id:\.id) { item in
                        Button(item.name) { d.modifyLimits { $0.rules.append(AppRule(id:item.id,name:item.name)) } }
                    }
                }
                Button("Refresh") { d.apps = LocalApp.scan(); choices = d.eligible }.onAppear { choices = d.eligible }
            }
        }
        ForEach(d.limits.rules) { rule in RuleView(rule:d.ruleBinding(rule.id)) }
    }
}
struct LimitBanner: View {
    @EnvironmentObject var d:Desk
    var body: some View {
        if let id = d.blockedID, let rule = d.limits.rules.first(where:{ $0.id == id }) {
            HStack {
                Image(systemName:"pause.circle")
                Text(rule.name).bold()
                Text(d.blockMessage)
                Spacer()
                Button("Allow 5 min") { d.allowFive(id) }
                Button("Limits") { d.panel = "App Limits"; d.section = .settings; d.blockedID = nil }
                Button("Dismiss") { d.blockedID = nil }
            }.padding(12).background(d.theme.accent.opacity(0.12))
        }
    }
}
