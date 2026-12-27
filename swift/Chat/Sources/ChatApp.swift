import SwiftUI
import FirebaseCore
import FirebaseAuth
import GoogleSignIn
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ app: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        #if DEBUG
        ScreenshotMode.setUp()
        #endif
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ app: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        Task { @MainActor in Push.shared.gotToken(token) }
    }

    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        GIDSignIn.sharedInstance.handle(url)
    }

    // Tapping a notification opens its conversation.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let kind = info["kind"] as? String, let room = info["room"] as? String else { return }
        let mid = info["mid"] as? String
        await MainActor.run {
            Router.shared.focus = mid
            Router.shared.open = (kind, room)
        }
    }

    // While the app is open the message is already on screen, so no banner
    // or sound on top of it (the push server skips most of these anyway).
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [] }
}

@main
struct DungeonDescentChatApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var account = Account()
    @StateObject private var chat = ChatService()
    @StateObject private var push = Push.shared
    @Environment(\.scenePhase) private var scenePhase
    // 1.2: Settings → Display, on top of the iPhone's own text settings.
    @AppStorage("chat.boldText") private var boldText = false
    @AppStorage("chat.textSize") private var textSize = 0
    @AppStorage("chat.highContrast") private var highContrast = false

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(account)
                .environmentObject(chat)
                .environmentObject(push)
                .onAppear { account.start() }
                .onChange(of: account.user?.uid, initial: true) { _, uid in
                    chat.start(uid: uid)
                    if uid != nil { Task { await push.load() } }
                }
                .onChange(of: scenePhase) { _, phase in chat.presence(active: phase == .active) }
                .preferredColorScheme(.dark)
                .tint(highContrast ? Color.yellow : Color(red: 0.96, green: 0.78, blue: 0.31))
                .environment(\.legibilityWeight, boldText ? .bold : nil)
                .modifier(TextSizeChoice(step: textSize))
                .modifier(HighContrastChoice(on: highContrast))
        }
    }
}

/// Sign in → username → the rules → notifications → the chat.
struct RootView: View {
    @EnvironmentObject var account: Account
    @EnvironmentObject var chat: ChatService
    @EnvironmentObject var push: Push

    var body: some View {
        Group {
            if account.user == nil {
                SignInView()
            } else if !chat.memberLoaded || !push.loaded {
                ProgressView("Loading")
            } else if chat.member == nil {
                UsernameView()
            } else if chat.member?.agreed != true {
                RulesView()
            } else if !push.chosen {
                NotificationSetupView(firstTime: true)
            } else {
                MainView()
            }
        }
        .animation(.default, value: chat.member)
    }
}


/// 1.2: Bigger text from Settings (0: follow the iPhone; 1-3: larger).
struct TextSizeChoice: ViewModifier {
    let step: Int
    func body(content: Content) -> some View {
        switch step {
        case 1: content.dynamicTypeSize(.xLarge ... .accessibility5)
        case 2: content.dynamicTypeSize(.xxxLarge ... .accessibility5)
        case 3: content.dynamicTypeSize(.accessibility2 ... .accessibility5)
        default: content
        }
    }
}

/// 1.2: High contrast from Settings: plain black behind brighter text.
struct HighContrastChoice: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on {
            content.foregroundStyle(.white).background(Color.black.ignoresSafeArea())
                .scrollContentBackground(.hidden)
        } else {
            content
        }
    }
}
