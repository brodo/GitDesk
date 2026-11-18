// The main views beside the changes view: the onboarding, the blank slate, the view of a
// start that failed, reordering commits, and a placeholder for a view this shell doesn't draw.

import AppKit
import CGitDesk

/// Centers `inner` in a view of its own.
private func centered(_ inner: NSView, width: CGFloat) -> NSView {
    let view = NSView()
    inner.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(inner)
    NSLayoutConstraint.activate([
        inner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        inner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        inner.widthAnchor.constraint(equalToConstant: width),
    ])
    return view
}

/// The top of a view of its own: a large symbol over the title and what it explains, centred.
private func intro(symbol name: String, title: String, explanation: String?) -> NSView {
    let image = symbol(name, size: 44, weight: .light, color: .secondaryLabelColor)
    let heading = label(title, size: 22)
    heading.font = .systemFont(ofSize: 22, weight: .bold)
    heading.alignment = .center
    var parts: [NSView] = [image, heading]
    if let explanation {
        let text = label(explanation)
        text.textColor = .secondaryLabelColor
        text.alignment = .center
        text.preferredMaxLayoutWidth = 400
        parts.append(text)
    }
    let stack = column(parts, spacing: 8)
    stack.alignment = .centerX
    stack.setCustomSpacing(16, after: image)
    return stack
}

/// The label over a field of a form.
private func fieldLabel(_ text: String) -> NSTextField {
    let title = label(text)
    title.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
    return title
}

/// `WelcomeConfigureGit`: the name and the email of the git author.
final class WelcomeScreen: Screen {
    let view: NSView
    private let core: Core
    private let name: FormField
    private let email: FormField
    private let nameError = errorLabel(identifier: "welcome.name.error")
    private let emailError = errorLabel(identifier: "welcome.email.error")
    private let finish: ActionButton
    private let quit: ActionButton

    init(core: Core) {
        self.core = core
        let form = GD_FORM_WelcomeConfigureGit
        name = FormField(placeholder: GD_TEXT_name, identifier: "welcome.name") {
            core.edit(form, $0, gd_edit_WelcomeConfigureGit_name)
        }
        email = FormField(placeholder: GD_TEXT_email, identifier: "welcome.email") {
            core.edit(form, $0, gd_edit_WelcomeConfigureGit_email)
        }
        finish = ActionButton(GD_TEXT_finish, identifier: "welcome.finish") { core.send(gd_send_dialog_submit) }
        finish.keyEquivalent = "\r"
        quit = ActionButton(GD_TEXT_quit, identifier: "welcome.quit") { core.send(gd_send_app_quit) }
        // Each field with its label and its error, apart from the next whether the error shows or not.
        let fields = column([
            column([fieldLabel(GD_TEXT_name), name.field, nameError], spacing: 6),
            column([fieldLabel(GD_TEXT_email), email.field, emailError], spacing: 6),
        ], spacing: 16)
        for field in [name.field, email.field] {
            field.controlSize = .large
            field.width(400)
        }
        for button in [quit, finish] {
            button.controlSize = .large
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 88).isActive = true
        }
        let buttons = row([NSView(), quit, finish])
        let stack = column([
            intro(symbol: "person.crop.circle.badge.checkmark", title: GD_TEXT_welcome_title,
                  explanation: GD_TEXT_welcome_explanation),
            fields, buttons,
        ], spacing: 28)
        stack.alignment = .centerX
        buttons.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        view = centered(stack, width: 400)
    }

    func render(_ shown: Shown) {
        if let form = shown.form, let fields = gd_form_WelcomeConfigureGit(shown.event.c)?.pointee {
            let current = core.includesEdits(form)
            name.show(optional(fields.has_name, fields.name) ?? "", current: current)
            email.show(optional(fields.has_email, fields.email) ?? "", current: current)
            nameError.stringValue = text(gd_WelcomeConfigureGit_error(shown.c.form, GD_WelcomeConfigureGit_name))
            emailError.stringValue = text(gd_WelcomeConfigureGit_error(shown.c.form, GD_WelcomeConfigureGit_email))
            nameError.isHidden = nameError.stringValue.isEmpty
            emailError.isHidden = emailError.stringValue.isEmpty
        }
        finish.isEnabled = shown.can(GD_ACTION_dialog_submit)
        quit.isEnabled = shown.can(GD_ACTION_app_quit)
    }
}

/// `NoRepositoriesView`: the blank slate. Creating a repository, cloning one and adding one from
/// the disk, and under them the settings, the about dialog and quitting, each enabled while
/// offered. The settings are named as the platform names them (ADR 0098).
final class NoRepositoriesScreen: Screen {
    let view: NSView
    private let buttons: [ActionButton]

    init(core: Core) {
        let add = ActionButton(GD_TEXT_add_local_repository_ellipsis, identifier: "blank.addLocal") {
            core.send(gd_send_repository_addLocal_open)
        }
        add.stands = GD_ACTION_repository_addLocal_open
        add.tintProminence = .primary
        let create = ActionButton(GD_TEXT_new_repository_ellipsis, identifier: "blank.create") {
            core.send(gd_send_repository_create_open)
        }
        create.stands = GD_ACTION_repository_create_open
        let clone = ActionButton(GD_TEXT_clone_repository_ellipsis, identifier: "blank.clone") {
            core.send(gd_send_repository_clone_open)
        }
        clone.stands = GD_ACTION_repository_clone_open
        for button in [create, clone, add] { button.controlSize = .large }
        let settings = ActionButton("Settings…", identifier: "blank.settings") {
            core.send(gd_send_app_settings_open)
        }
        settings.stands = GD_ACTION_app_settings_open
        let about = ActionButton(GD_TEXT_about_title, identifier: "blank.about") { core.send(gd_send_app_about_open) }
        about.stands = GD_ACTION_app_about_open
        let quit = ActionButton(GD_TEXT_quit, identifier: "blank.quit") { core.send(gd_send_app_quit) }
        quit.stands = GD_ACTION_app_quit
        for button in [settings, about, quit] {
            button.bezelStyle = .accessoryBarAction
            button.controlSize = .small
        }
        buttons = [add, create, clone, settings, about, quit]
        let stack = column([
            intro(symbol: "folder.badge.plus", title: GD_TEXT_no_repositories_title,
                  explanation: GD_TEXT_no_repositories_explanation),
            row([create, clone, add]),
            row([settings, about, quit], spacing: 4),
        ], spacing: 24)
        stack.alignment = .centerX
        view = centered(stack, width: 520)
    }

    func render(_ shown: Shown) {
        for button in buttons { button.enable(shown) }
    }
}

/// `StartErrorView`: the app's state could not be loaded.
final class StartErrorScreen: Screen {
    let view: NSView
    private let cause = label()
    private let retry: ActionButton
    private let quit: ActionButton

    init(core: Core) {
        retry = ActionButton(GD_TEXT_try_again, identifier: "start.retry") { core.send(gd_send_start_retry) }
        quit = ActionButton(GD_TEXT_quit, identifier: "start.quit") { core.send(gd_send_app_quit) }
        cause.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        cause.textColor = .secondaryLabelColor
        cause.isSelectable = true
        cause.alignment = .center
        for button in [quit, retry] { button.controlSize = .large }
        retry.tintProminence = .primary
        let stack = column([
            intro(symbol: "exclamationmark.triangle", title: GD_TEXT_start_failed_title, explanation: nil),
            cause, row([quit, retry]),
        ], spacing: 20)
        stack.alignment = .centerX
        cause.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        view = centered(stack, width: 400)
    }

    func render(_ shown: Shown) {
        cause.stringValue = shown.error?.cause ?? ""
        retry.isEnabled = shown.can(GD_ACTION_start_retry)
        quit.isEnabled = shown.can(GD_ACTION_app_quit)
    }
}

/// `ReorderMode`: its notice, and the button that leaves the mode for the history. Its model holds
/// no commits, so nothing here is dragged.
final class ReorderScreen: Screen {
    let view: NSView
    private let notice = label()
    private let back: ActionButton

    init(core: Core) {
        back = ActionButton(GD_TEXT_cancel_reordering, identifier: "reorder.cancel") {
            core.send(gd_send_reorder_cancel)
        }
        back.stands = GD_ACTION_reorder_cancel
        back.controlSize = .large
        back.keyEquivalent = "\u{1b}"
        notice.textColor = .systemRed
        notice.alignment = .center
        notice.preferredMaxLayoutWidth = 400
        notice.setAccessibilityIdentifier("reorder.notice")
        let title = intro(symbol: "arrow.up.arrow.down", title: GD_TEXT_reorder_commit, explanation: nil)
        title.setAccessibilityIdentifier("reorder.title")
        let stack = column([title, notice, back], spacing: 20)
        stack.alignment = .centerX
        view = centered(stack, width: 400)
    }

    func render(_ shown: Shown) {
        let model = gd_shown_ReorderMode(shown.event.c)?.pointee
        notice.stringValue = model.flatMap { optional($0.has_notice, $0.notice) }.map { text($0.text) } ?? ""
        notice.isHidden = notice.stringValue.isEmpty
        back.enable(shown)
    }
}

/// A main view this shell doesn't draw.
final class UnbuiltScreen: Screen {
    let view: NSView

    init(view id: gd_view_id) {
        view = centered(label("\(text(gd_view_name(id))) is not built yet.", size: 16), width: 420)
    }

    func render(_: Shown) {}
}
