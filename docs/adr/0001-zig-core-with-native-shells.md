# A Zig core behind a C ABI, with a native shell per platform

All logic lives in a Zig core with headless view models, reached through a small message-passing
C ABI. Each platform gets a thin native shell: Swift with AppKit (not UIKit or Catalyst), C# with
WinUI 3, and Vala with GTK. Issues come from git-native-issuez, a Zig library without a C ABI. All
three shell languages can call C, so one Zig core is shared by everything except the views.
