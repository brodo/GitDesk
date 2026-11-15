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
    private let name: FormField
    private let email: FormField
    private let nameError = errorLabel(identifier: "welcome.name.error")
    private let emailError = errorLabel(identifier: "welcome.email.error")
    private let finish: ActionButton
    private let quit: ActionButton

    init(core: Core) {
        let form = Int(GD_FORM_WelcomeConfigureGit)
        name = FormField(placeholder: "Name", identifier: "welcome.name") { core.edit(form: form, field: "name", $0) }
        email = FormField(placeholder: "Email", identifier: "welcome.email") {
            core.edit(form: form, field: "email", $0)
        }
        finish = ActionButton("Finish", identifier: "welcome.finish") { core.send(Action.submit) }
        finish.keyEquivalent = "\r"
        quit = ActionButton("Quit", identifier: "welcome.quit") { core.send(Action.quit) }
        let stack = column([
            label("Welcome to GitDesk", size: 24, bold: true),
            label("Git puts a name and an email address on every commit you make."),
            label("Name", bold: true), name.field, nameError,
            label("Email", bold: true), email.field, emailError,
            row([quit, finish]),
        ])
        for field in [name.field, email.field] { field.width(420) }
        view = centered(stack, width: 420)
    }

    func render(_ shown: Shown) {
        if case .form(let form?, _) = shown.model {
            name.show(form.values["name"] ?? "")
            email.show(form.values["email"] ?? "")
            nameError.stringValue = form.errors["name"] ?? ""
            emailError.stringValue = form.errors["email"] ?? ""
        }
        finish.isEnabled = shown.can(Action.submit)
        quit.isEnabled = shown.can(Action.quit)
    }
}

/// `NoRepositoriesView`: the blank slate.
final class NoRepositoriesScreen: Screen {
    let view: NSView
    private let add: ActionButton

    init(core: Core) {
        add = ActionButton("Add Local Repository…", identifier: "blank.addLocal") { core.send(Action.addLocalOpen) }
        view = centered(column([
            label("No repositories", size: 24, bold: true),
            label("Add a repository from your disk to see its changes and commit them."),
            add,
        ]), width: 420)
    }

    func render(_ shown: Shown) {
        add.isEnabled = shown.can(Action.addLocalOpen)
    }
}

/// `StartErrorView`: the app's state could not be loaded.
final class StartErrorScreen: Screen {
    let view: NSView
    private let cause = label()
    private let retry: ActionButton
    private let quit: ActionButton

    init(core: Core) {
        retry = ActionButton("Try Again", identifier: "start.retry") { core.send(Action.retryStart) }
        quit = ActionButton("Quit", identifier: "start.quit") { core.send(Action.quit) }
        view = centered(column([label("GitDesk couldn't start", size: 24, bold: true), cause, row([quit, retry])]),
                        width: 420)
    }

    func render(_ shown: Shown) {
        cause.stringValue = shown.error?.cause ?? ""
        retry.isEnabled = shown.can(Action.retryStart)
        quit.isEnabled = shown.can(Action.quit)
    }
}

/// A main view this shell doesn't draw yet.
final class UnbuiltScreen: Screen {
    let view: NSView

    init(view id: UInt32) {
        view = centered(label("\(name(in: gd_view_names, of: id)) is not built yet.", size: 16), width: 420)
    }

    func render(_: Shown) {}
}
