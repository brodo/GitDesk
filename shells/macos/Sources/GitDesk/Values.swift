// The values of the core's events, copied out of the C structs of gitdesk.h. An event is valid
// only during its callback, so everything the shell keeps of one is copied here, on the core
// thread, before it is handed to the main thread.
//
// Every `init(_:)` below is written by hand, one per C struct, and every `const void *` is cast
// by the id that says what it points to (see `ViewModel.init` and `Effect.init`).

import CGitDesk

// ---- ids ----

/// The ids of the header, as the type the functions take.
enum View {
    static let welcome = UInt32(GD_VIEW_WelcomeConfigureGit)
    static let startError = UInt32(GD_VIEW_StartErrorView)
    static let noRepositories = UInt32(GD_VIEW_NoRepositoriesView)
    static let changes = UInt32(GD_VIEW_ChangesView)
    static let addLocalRepository = UInt32(GD_VIEW_AddLocalRepositoryDialog)
    static let errorDialog = UInt32(GD_VIEW_ErrorDialog)
    static let changedFileMenu = UInt32(GD_VIEW_ChangedFileContextMenu)
}

enum Action {
    static let submit = UInt32(GD_ACTION_dialog_submit)
    static let cancel = UInt32(GD_ACTION_dialog_cancel)
    static let dismiss = UInt32(GD_ACTION_dismiss)
    static let quit = UInt32(GD_ACTION_app_quit)
    static let activated = UInt32(GD_ACTION_app_activated)
    static let retryStart = UInt32(GD_ACTION_start_retry)
    static let addLocalOpen = UInt32(GD_ACTION_repository_addLocal_open)
    static let fileSelect = UInt32(GD_ACTION_changes_file_select)
    static let fileToggleInclude = UInt32(GD_ACTION_changes_file_toggleInclude)
    static let fileContextMenu = UInt32(GD_ACTION_changes_file_contextMenu)
    static let diffExpand = UInt32(GD_ACTION_diff_expand)
    static let commitSubmit = UInt32(GD_ACTION_commit_submit)
    static let fileReveal = UInt32(GD_ACTION_file_reveal)
    static let fileOpenInEditor = UInt32(GD_ACTION_file_openInEditor)
    static let fileOpenDefault = UInt32(GD_ACTION_file_openDefault)
    static let fileCopyPath = UInt32(GD_ACTION_file_copyPath)
    static let fileCopyRelativePath = UInt32(GD_ACTION_file_copyRelativePath)
}

/// The name of an id, from a table of the header such as `gd_view_names`. Swift sees a C array
/// as a tuple, so the table is read as the pointers it is made of.
func name<Table>(in table: Table, of id: UInt32) -> String {
    withUnsafeBytes(of: table) { bytes in
        let names = bytes.bindMemory(to: UnsafePointer<CChar>?.self)
        return Int(id) < names.count ? text(names[Int(id)]) : "#\(id)"
    }
}

// ---- helpers ----

func text(_ pointer: UnsafePointer<CChar>?) -> String {
    pointer.map { String(cString: $0) } ?? ""
}

func optional(_ has: UInt8, _ pointer: UnsafePointer<CChar>?) -> String? {
    has != 0 ? text(pointer) : nil
}

/// The items of a C array; the pointer is not read when the count is 0.
func items<C, T>(_ pointer: UnsafePointer<C>?, _ count: Int, _ copy: (C) -> T) -> [T] {
    guard count != 0, let pointer else { return [] }
    return UnsafeBufferPointer(start: pointer, count: count).map(copy)
}

// ---- what every view model has ----

struct Notice {
    let op: String
    let error: String
    let cause: String

    init(_ c: gd_Notice) {
        op = text(c.op)
        error = text(c.error)
        cause = text(c.cause)
    }
}

struct InFlight {
    let id: UInt64
    let op: String
    let phase: String?
    let percent: Double?

    init(_ c: gd_InFlight) {
        id = c.id
        op = text(c.op)
        phase = c.has_progress != 0 ? optional(c.progress.has_phase, c.progress.phase) : nil
        percent = c.has_progress != 0 && c.progress.has_percent != 0 ? c.progress.percent : nil
    }
}

// ---- forms ----

/// A form of text fields: its values and the error of each field, by the name of the field.
struct Form {
    var valid = false
    var values: [String: String] = [:]
    var errors: [String: String] = [:]

    init(_ c: gd_IdentityForm) {
        valid = c.valid != 0
        values = Form.fields(c.values)
        errors = Form.fields(c.errors)
    }

    init(_ c: gd_PathForm) {
        valid = c.valid != 0
        values = Form.fields(c.values)
        errors = Form.fields(c.errors)
    }

    init(_ c: gd_CommitMessageForm) {
        valid = c.valid != 0
        values = Form.fields(c.values)
        errors = Form.fields(c.errors)
    }

    private static func fields(_ c: gd_IdentityFields) -> [String: String] {
        var out: [String: String] = [:]
        out["name"] = optional(c.has_name, c.name)
        out["email"] = optional(c.has_email, c.email)
        return out
    }

    private static func fields(_ c: gd_PathFields) -> [String: String] {
        var out: [String: String] = [:]
        out["path"] = optional(c.has_path, c.path)
        return out
    }

    private static func fields(_ c: gd_CommitMessageFields) -> [String: String] {
        var out: [String: String] = [:]
        out["summary"] = optional(c.has_summary, c.summary)
        out["description"] = optional(c.has_description, c.description)
        return out
    }
}

// ---- the changes view ----

struct FileChange {
    let path: String
    let kind: UInt32
    let included: Bool
    let selected: Bool

    init(_ c: gd_FileChange) {
        path = text(c.path)
        kind = c.kind
        included = c.included != 0
        selected = c.selected != 0
    }
}

struct DiffRow {
    let kind: UInt32
    let hunk: UInt32
    let oldLine: UInt32?
    let newLine: UInt32?
    let text: String
    let noNewline: Bool

    init(_ c: gd_DiffRow) {
        kind = c.kind
        hunk = c.hunk
        oldLine = c.has_oldLine != 0 ? c.oldLine : nil
        newLine = c.has_newLine != 0 ? c.newLine : nil
        text = GitDesk.text(c.text)
        noNewline = c.noNewline != 0
    }
}

struct Diff {
    let path: String?
    let canExpand: Bool
    let content: UInt32
    /// How many rows the diff has, and the first of them; `Core.diffRows` reads the others.
    let total: Int
    let rows: [DiffRow]

    init(_ c: gd_DiffView) {
        path = optional(c.has_path, c.path)
        canExpand = c.canExpand != 0
        content = c.content
        total = Int(c.lines.total)
        rows = items(c.lines.items, c.lines.items_len, DiffRow.init)
    }
}

struct ChangesModel {
    let activity: [InFlight]
    let notice: Notice?
    let branch: String?
    let files: [FileChange]
    let diff: Diff?
    let commitButton: String?
    let lastCommit: String?
    let form: Form?

    init(_ c: gd_ChangesModel) {
        activity = c.has_activity != 0 ? items(c.activity, c.activity_len, InFlight.init) : []
        notice = c.has_notice != 0 ? Notice(c.notice) : nil
        branch = optional(c.has_branch, c.branch)
        files = c.has_files != 0 ? items(c.files, c.files_len, FileChange.init) : []
        diff = c.has_diff != 0 ? Diff(c.diff) : nil
        commitButton = optional(c.has_commitButton, c.commitButton)
        lastCommit = optional(c.has_lastCommit, c.lastCommit)
        form = c.has_form != 0 ? Form(c.form) : nil
    }
}

// ---- events ----

/// The view model of the view shown, for the views this shell draws.
enum ViewModel {
    case form(Form?, Notice?)
    case changes(ChangesModel)
    case plain(Notice?)
    /// A view this shell doesn't draw: its view model is not read.
    case unread

    /// `view` says what `pointer` points to: the header names the struct beside each GD_VIEW_.
    init(view: UInt32, _ pointer: UnsafeRawPointer?) {
        guard let pointer else { self = .unread; return }
        switch view {
        case View.welcome:
            let c = pointer.load(as: gd_IdentityModel.self)
            self = .form(c.has_form != 0 ? Form(c.form) : nil, c.has_notice != 0 ? Notice(c.notice) : nil)
        case View.addLocalRepository:
            let c = pointer.load(as: gd_PathModel.self)
            self = .form(c.has_form != 0 ? Form(c.form) : nil, c.has_notice != 0 ? Notice(c.notice) : nil)
        case View.changes:
            self = .changes(ChangesModel(pointer.load(as: gd_ChangesModel.self)))
        case View.startError, View.noRepositories, View.errorDialog, View.changedFileMenu:
            let c = pointer.load(as: gd_ViewModel.self)
            self = .plain(c.has_notice != 0 ? Notice(c.notice) : nil)
        default:
            self = .unread
        }
    }
}

struct Shown {
    let revision: UInt64
    let view: UInt32
    let kind: UInt32
    /// The open views, the top one last.
    let stack: [UInt32]
    /// The error that led to this view: its name and its cause.
    let error: (name: String, cause: String)?
    let model: ViewModel
    let actions: Set<UInt32>
    /// The blocking operation the machine waits for.
    let busy: UInt32?

    init(_ c: gd_shown) {
        revision = c.revision
        view = c.view_id
        kind = c.kind
        stack = items(c.stack, c.stack_len) { $0 }
        error = c.error.map { (name(in: gd_error_names, of: $0.pointee.error_id), text($0.pointee.cause)) }
        model = ViewModel(view: c.view_id, c.view_model)
        actions = Set(items(c.actions, c.actions_len) { $0 })
        busy = c.has_busy != 0 ? c.busy : nil
    }

    func can(_ action: UInt32) -> Bool {
        actions.contains(action)
    }
}

/// A shell effect: what the core asks the platform to do.
enum Effect {
    case open(target: UInt32, path: String?)
    case copy(String)
    /// An operation this shell doesn't run: its payload is not read.
    case other

    /// `op` says what `payload` points to: the header names the struct beside each GD_OP_.
    init(op: UInt32, _ payload: UnsafeRawPointer?) {
        switch (op, payload) {
        case (UInt32(GD_OP_Op_OpenExternal), let payload?):
            let c = payload.load(as: gd_OpenRequest.self)
            self = .open(target: c.target, path: optional(c.has_path, c.path))
        case (UInt32(GD_OP_Op_CopyToClipboard), let payload?):
            self = .copy(text(payload.load(as: gd_ClipboardText.self).text))
        default:
            self = .other
        }
    }
}

enum Event {
    case shown(Shown)
    /// A message was refused: which function, why (a GD_REJECTED_ constant) and the detail.
    case rejected(message: UInt32, reason: UInt32, detail: String)
    case failed(cause: String)
    case finished
    case effect(request: UInt64, op: UInt32, Effect)

    /// Null for an event without the struct its type names.
    init?(_ c: gd_event) {
        switch c.type {
        case UInt32(GD_EVENT_SHOWN):
            guard let shown = c.shown else { return nil }
            self = .shown(Shown(shown.pointee))
        case UInt32(GD_EVENT_REJECTED):
            guard let rejected = c.rejected?.pointee else { return nil }
            self = .rejected(message: rejected.message, reason: rejected.reason, detail: text(rejected.detail))
        case UInt32(GD_EVENT_FAILED):
            self = .failed(cause: text(c.failed?.pointee.cause))
        case UInt32(GD_EVENT_FINISHED):
            self = .finished
        default:
            return nil
        }
    }
}
