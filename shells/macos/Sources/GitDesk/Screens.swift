// The main views beside the changes view: the onboarding, the blank slate, the view of a
// start that failed, and a placeholder for a view this shell doesn't draw yet.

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
        let stack = column([
            label(GD_TEXT_welcome_title, size: 24, bold: true),
            label(GD_TEXT_welcome_explanation),
            label(GD_TEXT_name, bold: true), name.field, nameError,
            label(GD_TEXT_email, bold: true), email.field, emailError,
            row([quit, finish]),
        ])
        for field in [name.field, email.field] { field.width(420) }
        view = centered(stack, width: 420)
    }

    func render(_ shown: Shown) {
        if let form = shown.form, let fields = gd_form_WelcomeConfigureGit(shown.event.c)?.pointee {
            let current = core.includesEdits(form)
            name.show(optional(fields.has_name, fields.name) ?? "", current: current)
            email.show(optional(fields.has_email, fields.email) ?? "", current: current)
            nameError.stringValue = text(gd_WelcomeConfigureGit_error(shown.c.form, GD_WelcomeConfigureGit_name))
            emailError.stringValue = text(gd_WelcomeConfigureGit_error(shown.c.form, GD_WelcomeConfigureGit_email))
        }
        finish.isEnabled = shown.can(GD_ACTION_dialog_submit)
        quit.isEnabled = shown.can(GD_ACTION_app_quit)
    }
}

/// `NoRepositoriesView`: the blank slate.
final class NoRepositoriesScreen: Screen {
    let view: NSView
    private let add: ActionButton

    init(core: Core) {
        add = ActionButton(GD_TEXT_add_local_repository_ellipsis, identifier: "blank.addLocal") {
            core.send(gd_send_repository_addLocal_open)
        }
        view = centered(column([
            label(GD_TEXT_no_repositories_title, size: 24, bold: true),
            label(GD_TEXT_no_repositories_explanation),
            add,
        ]), width: 420)
    }

    func render(_ shown: Shown) {
        add.isEnabled = shown.can(GD_ACTION_repository_addLocal_open)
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
        view = centered(column([label(GD_TEXT_start_failed_title, size: 24, bold: true), cause, row([quit, retry])]),
                        width: 420)
    }

    func render(_ shown: Shown) {
        cause.stringValue = shown.error?.cause ?? ""
        retry.isEnabled = shown.can(GD_ACTION_start_retry)
        quit.isEnabled = shown.can(GD_ACTION_app_quit)
    }
}

/// A main view this shell doesn't draw yet.
final class UnbuiltScreen: Screen {
    let view: NSView

    init(view id: gd_view_id) {
        view = centered(label("\(text(gd_view_name(id))) is not built yet.", size: 16), width: 420)
    }

    func render(_: Shown) {}
}
