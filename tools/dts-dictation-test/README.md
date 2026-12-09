# Dictation clear test (focused project for Apple DTS)

A one-screen SwiftUI app that clears a TextField the moment Send or Return is pressed, the same
way Dungeon Descent's chat did in build 147. It is our suspected trigger for a SIGABRT on iOS 27.2.1
(24B156) that showed only Apple frames (UIKitCore, then abort).

Steps: run on an iPhone with iOS 27.2.1, tap the field, start dictation, speak, and press Send or
Return while dictation is still active. Repeat, also with VoiceOver on. Turn on "Safe clear" to
compare with our workaround.

We have not been able to make it crash on purpose ourselves; the crash came from one player's device.
