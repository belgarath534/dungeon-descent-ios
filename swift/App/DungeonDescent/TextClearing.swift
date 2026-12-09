import UIKit

/// iOS 27.2: clearing a text box the moment Enter or Send is pressed, while typing or dictation is still
/// being committed, can crash inside iOS's own undo bookkeeping (other apps report the same on 27.2.1).
/// So the keyboard is closed first, letting iOS finish, and the box is emptied a moment later.
@MainActor
func clearAfterEditing(_ clear: @escaping @MainActor () -> Void) {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { clear() }
}
