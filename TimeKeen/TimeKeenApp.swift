import SwiftUI
import SwiftData
import AppIntents
import WidgetKit
import OSLog
fileprivate let modelContainer: ModelContainer = {
    return DataModel.createModelContainer()
}()

@main
struct TimeKeenApp: App {
    @Environment(\.scenePhase) var scenePhase
    @AppStorage(SharedData.Keys.clockInState.rawValue, store: SharedData.userDefaults) var clockInState = ClockInState.clockedOut
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    private let dateProvider: DateProvider
    @State private var clock: TimeClockManager
    private let watch: PhoneWatchConnectivityManager
    
    init() {
#if DEBUG
        if CommandLine.arguments.contains("enable-testing") {
            if !CommandLine.arguments.contains("keep-siri-tip-preference") {
                UserDefaults.standard.removeObject(forKey: CurrentTimeEntryView.showSiriTipKey)
            }
            if let userDefaults = SharedData.userDefaults  {
                SharedData.Keys.allCases.forEach { userDefaults.removeObject(forKey: $0.rawValue)}
            }
            
            dateProvider = FakeDateProvider()
            
            do {
                try modelContainer.mainContext.transaction {
                    if !CommandLine.arguments.contains("empty-timesheet") {
                        for timeEntry in Previewing.someTimeEntries {
                            modelContainer.mainContext.insert(timeEntry)
                        }
                    }
                }
            } catch {
                fatalError("Failed to add testing data")
            }
        } else {
            dateProvider = appDateProvider
        }
#else
        dateProvider = RealDateProvider()
#endif
        do {
            try Self.checkFirstLaunch(context: modelContainer.mainContext)
        } catch {
            fatalError("Failed to prepare model context on first launch")
        }
        if let defaults = SharedData.userDefaults {
            do {
                try DataModel.migrateLegacyBreaks(in: modelContainer, userDefaults: defaults)
            } catch {
                Logger().error("Could not migrate the paused clock. Will retry on launch. \\(error)")
            }
        }
        let clock = TimeClockManager(service: TimeClockManager.actionService(context: modelContainer.mainContext)) {
            ControlCenter.shared.reloadControls(ofKind: ClockControlValue.kind)
        }
        _clock = State(initialValue: clock)
        AppDependencyManager.shared.add(dependency: clock)
        let shortcuts = ClockShortcuts(clock: clock, context: modelContainer.mainContext,
                                       settings: SharedData.userDefaults ?? .standard, dateProvider: dateProvider)
        AppDependencyManager.shared.add(dependency: shortcuts)
        TimeKeenShortcuts.updateAppShortcutParameters()
        watch = PhoneWatchConnectivityManager(clock: clock, context: modelContainer.mainContext,
                                              dateProvider: dateProvider)
        watch.activate()
    }
    
    var body: some Scene {
        WindowGroup {
            ContentView(quickActionProvider: appDelegate.quickActionProvider)
                .modelContainer(modelContainer)
                .environment(clock)
                .dateProvider(dateProvider)
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .background:
                        updateQuickActions()
                    case .inactive:
                        break
                    case .active:
                        updateQuickActions()
                        WidgetCenter.shared.reloadTimelines(ofKind: WeeklyWidgetEntry.kind)
                        break
                    @unknown default:
                        break
                    }
                }
        }
    }
    
    static let clockInQuickAction =
    UIApplicationShortcutItem(type: WorkAction.clockIn.rawValue,
                              localizedTitle: NSLocalizedString("Clock In", comment: "Quick action title for clocking in"),
                              localizedSubtitle: NSLocalizedString("Choose start time", comment: "Quick action sub-title for clocking in"),
                              icon: UIApplicationShortcutIcon(systemImageName: "arrowshape.turn.up.backward.badge.clock.fill.rtl"))
    
    static let clockOutQuickAction =
    UIApplicationShortcutItem(type: WorkAction.clockOut.rawValue,
                              localizedTitle: NSLocalizedString("Clock Out", comment: "Quick action title for clocking out"),
                              localizedSubtitle: NSLocalizedString("Choose end time", comment: "Quick action sub-title for clocking out"),
                              icon: UIApplicationShortcutIcon(systemImageName: "arrowshape.turn.up.backward.badge.clock.fill"))
    
    func updateQuickActions() {
        UIApplication.shared.shortcutItems = switch clockInState {
        case .clockedOut: [TimeKeenApp.clockInQuickAction]
        case .clockedInWorking: [TimeKeenApp.clockOutQuickAction]
        case .clockedInTakingABreak: []
        }
    }
    
    private static func checkFirstLaunch(context: ModelContext) throws {
        guard let userDefaults = SharedData.userDefaults else {
            return
        }
        if userDefaults.hasLaunchedBefore {
            return
        }
        let descriptor = FetchDescriptor<TimeCategory>()
        let count = (try? context.fetchCount(descriptor)) ?? 0
        guard count == 0 else {
            return
        }
        let defaultCategory = TimeCategory(named: "Work")
        context.insert(defaultCategory)
        try context.save()
        userDefaults.hasLaunchedBefore = true
    }
}

class AppDelegate: NSObject, UIApplicationDelegate {
    var quickActionProvider = QuickActionProvider()
    
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let type = options.shortcutItem?.type {
            quickActionProvider.quickAction = WorkAction(rawValue: type)
        } else {
            quickActionProvider.quickAction = nil
        }
        
        connectingSceneSession.userInfo = ["quickActionProvider": quickActionProvider]
        
        let sceneConfiguration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        sceneConfiguration.delegateClass = SceneDelegate.self
        return sceneConfiguration
    }
}

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        if let quickActionProvider = windowScene.session.userInfo?["quickActionProvider"] as? QuickActionProvider {
            quickActionProvider.quickAction = WorkAction(rawValue: shortcutItem.type)
            completionHandler(quickActionProvider.quickAction != nil)
        } else {
            completionHandler(false)
        }
    }
}
