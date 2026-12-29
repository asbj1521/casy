import BackgroundTasks
import CasyAPI
import CasyCore
import EventKit
import Foundation
import Security

/// Sending the phone's calendars while the app isn't open (#63): iOS wakes
/// the app now and then (Background App Refresh) and this reads the calendars
/// and sends them, without the web page and so without the person's login.
/// It sends with the phone's own device token, which can only update this
/// phone's busy times (see supabase/functions/calendar-phone).
///
/// iOS decides when, if at all: often a few times a day for an app in use,
/// rarely for one seldom opened, never after it is force-quit, in Low Power
/// Mode, or with Background App Refresh switched off. Best effort, on top of
/// the sends whenever the app is opened.
///
/// The server also wakes it, with a notification nobody sees, when somebody
/// plans with the phone's owner and its calendars aren't fresh (#309, `woken`).
enum PhoneCalendarBackground {
    static let taskId = "app.casy.phone-calendar-refresh"
    private static let configKey = "casy.phoneCalendar.background"
    private static let keychainService = "app.casy.phone-calendar"

    struct Config: Codable {
        let url: String
        let apiKey: String
        let deviceId: String
        let label: String
    }

    // MARK: What it sends with

    static var isConfigured: Bool { loadConfig() != nil && loadToken() != nil }

    static func save(config: Config, token: String) -> Bool {
        guard let data = try? JSONEncoder().encode(config), saveToken(token) else { return false }
        UserDefaults.standard.set(data, forKey: configKey)
        return true
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: configKey)
        SecItemDelete(tokenQuery() as CFDictionary)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskId)
    }

    private static func loadConfig() -> Config? {
        guard let data = UserDefaults.standard.data(forKey: configKey) else { return nil }
        return try? JSONDecoder().decode(Config.self, from: data)
    }

    private static func tokenQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: "device-token",
        ]
    }

    /// Readable once the phone has been unlocked after starting, so a refresh
    /// while it is locked still works; never leaves this phone (no backups).
    private static func saveToken(_ token: String) -> Bool {
        SecItemDelete(tokenQuery() as CFDictionary)
        var add = tokenQuery()
        add[kSecValueData as String] = Data(token.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    private static func loadToken() -> String? {
        var query = tokenQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
            let data = item as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: The task

    /// Called once at launch (AppDelegate): iOS requires the handler be known
    /// before the app finishes launching.
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskId, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(task)
        }
    }

    /// Ask iOS for the next wake-up, an hour from now at the earliest. Called
    /// when the app goes to the background and after each refresh.
    static func schedule() {
        guard isConfigured else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        // Fails in the simulator and with refresh switched off; nothing to do then.
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(_ task: BGAppRefreshTask) {
        schedule()
        let work = Task {
            guard await send() else { return false }
            await WaitingNumber.calendarChanged()
            return true
        }
        task.expirationHandler = { work.cancel() }
        // iOS's handle may be told it is done from any thread.
        nonisolated(unsafe) let refresh = task
        Task { refresh.setTaskCompleted(success: await work.value) }
    }

    /// Woken by the server: sent within the half minute iOS gives, or given up. The widget
    /// follows in what is left of it (#345).
    static func woken() async -> Bool {
        let work = Task { await send(woken: true) }
        let limit = Task {
            try? await Task.sleep(for: .seconds(20))
            work.cancel()
        }
        let sent = await work.value
        limit.cancel()
        if sent { await WaitingNumber.calendarChanged() }
        return sent
    }

    /// Read and send, then carry out the calendar work the server has for
    /// this phone (agreed events to add, change or take out, #105); true if
    /// the server took the calendars.
    static func send(woken: Bool = false) async -> Bool {
        guard let config = loadConfig(), let token = loadToken(),
            PhoneCalendarReader.accessState() == "granted"
        else { return false }

        let window = phoneWindow(Int64(Date().timeIntervalSince1970 * 1000))
        let store = EKEventStore()
        let read = PhoneCalendarReader.read(
            store: store, from: Double(window.from), to: Double(window.to), takes: LabelsWork.takes())
        // No calendars at all is more likely a hiccup than the truth: send nothing.
        guard !read.calendars.isEmpty, let calendars = JSONValue(phoneBusy(read, window))?.anyObject else { return false }

        let pushed = await post(
            config, token,
            [
                "deviceId": config.deviceId,
                "label": config.label,
                "woken": woken,
                "calendars": calendars,
            ])
        guard let pushed else { return false }
        // The connection was removed (or the token replaced): stop for good.
        if pushed["gone"] as? Bool == true {
            clear()
            return true
        }

        if Task.isCancelled { return true }
        if let work = await post(config, token, ["action": "writes", "deviceId": config.deviceId]),
            work["gone"] as? Bool != true
        {
            let tasks = work["tasks"] as? [[String: Any]] ?? []
            let check = work["check"] as? [[String: Any]] ?? []
            if !tasks.isEmpty || !check.isEmpty {
                let reports = PhoneCalendarWriter.apply(store: store, tasks: tasks, check: check)
                if !reports.isEmpty {
                    _ = await post(
                        config, token,
                        ["action": "written", "deviceId": config.deviceId, "reports": reports])
                }
            }
        }
        return true
    }

    /// One call to calendar-phone with the device token; its answer, or nil if it failed.
    private static func post(_ config: Config, _ token: String, _ body: [String: Any]) async
        -> [String: Any]?
    {
        guard let url = URL(string: config.url + "/functions/v1/calendar-phone"),
            let data = try? JSONSerialization.data(withJSONObject: body)
        else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(config.apiKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue(token, forHTTPHeaderField: "x-device-token")
        request.httpBody = data
        do {
            let (answer, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return (try? JSONSerialization.jsonObject(with: answer)) as? [String: Any] ?? [:]
        } catch {
            return nil
        }
    }
}
