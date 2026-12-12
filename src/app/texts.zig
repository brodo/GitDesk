//! The app's words with values in them, which the app core formats and a view
//! model carries: a shell shows them as they are and substitutes nothing.
//! The words that never change are the machine's `texts` (src/texts.zig).
//!
//! The words are written by area, a file each in `texts/`; this file names
//! those the rest of the app core reads, by their area.

const words = @import("texts/words.zig");
const changes = @import("texts/changes.zig");
const withheld = @import("texts/withheld.zig");
const conflicts = @import("texts/conflicts.zig");
const confirmations = @import("texts/confirmations.zig");
const questions = @import("texts/questions.zig");
const form_dialogs = @import("texts/form_dialogs.zig");
const repositories = @import("texts/repositories.zig");
const history = @import("texts/history.zig");
const issues = @import("texts/issues.zig");
const times = @import("texts/times.zig");
const remote = @import("texts/remote.zig");
const calls = @import("texts/calls.zig");
const app_windows = @import("texts/app_windows.zig");
const outside = @import("texts/outside.zig");
const files = @import("texts/files.zig");
const completion = @import("texts/completion.zig");

pub const completionHelp = completion.completionHelp;
pub const closing_detail = completion.closing_detail;

pub const fileCount = files.fileCount;
pub const blameCommit = files.blameCommit;
pub const blameHelp = files.blameHelp;
pub const filesAt = files.filesAt;

pub const commitName = words.commitName;
pub const shortSha = words.shortSha;

pub const commitButton = changes.commitButton;
pub const branchLabel = changes.branchLabel;
pub const lastCommit = changes.lastCommit;
pub const amendingCommit = changes.amendingCommit;
pub const ignoreExtension = changes.ignoreExtension;
pub const lfsFile = changes.lfsFile;
pub const lfsExtension = changes.lfsExtension;
pub const discardLines = changes.discardLines;
pub const changedFiles = changes.changedFiles;
pub const shownFiles = changes.shownFiles;
pub const filterHidesAll = changes.filterHidesAll;
pub const filterOption = changes.filterOption;
pub const commitOption = changes.commitOption;
pub const commitOptionsOn = changes.commitOptionsOn;

pub const fetchWithheld = withheld.fetchWithheld;
pub const pullWithheld = withheld.pullWithheld;
pub const pushWithheld = withheld.pushWithheld;
pub const remoteActionWithheld = withheld.remoteActionWithheld;
pub const stashWithheld = withheld.stashWithheld;
pub const patchFilesWithheld = withheld.patchFilesWithheld;
pub const stashCheckedWithheld = withheld.stashCheckedWithheld;
pub const createBranchWithheld = withheld.createBranchWithheld;
pub const closeIssueWithheld = withheld.closeIssueWithheld;
pub const syncIssuesWithheld = withheld.syncIssuesWithheld;
pub const editColumnsWithheld = withheld.editColumnsWithheld;
pub const reopenIssueWithheld = withheld.reopenIssueWithheld;
pub const renameBranchWithheld = withheld.renameBranchWithheld;
pub const deleteBranchWithheld = withheld.deleteBranchWithheld;
pub const restackWithheld = withheld.restackWithheld;
pub const mergeWithheld = withheld.mergeWithheld;
pub const commitWithheld = withheld.commitWithheld;
pub const continueWithheld = withheld.continueWithheld;
pub const mergeComparedWithheld = withheld.mergeComparedWithheld;
pub const compareWithheld = withheld.compareWithheld;
pub const selectedCommitsWithheld = withheld.selectedCommitsWithheld;
pub const entryWithheld = withheld.entryWithheld;

pub const banner = conflicts.banner;
pub const patchNotApplied = conflicts.patchNotApplied;
pub const conflictsDialog = conflicts.conflictsDialog;

pub const Asked = confirmations.Asked;
pub const confirmation = confirmations.confirmation;
pub const stash_overwritten = confirmations.stash_overwritten;
pub const delete_remote_branch = confirmations.delete_remote_branch;
pub const leaveOrBring = confirmations.leaveOrBring;
pub const dont_show_again = confirmations.dont_show_again;
pub const move_to_trash = confirmations.move_to_trash;
pub const trashName = confirmations.trashName;
pub const inTheWay = confirmations.inTheWay;
pub const Refused = confirmations.Refused;

pub const signIn = questions.signIn;
pub const sign_in = questions.sign_in;
pub const sign_in_token = questions.sign_in_token;
pub const passphrase_title = questions.passphrase_title;
pub const passphraseMessage = questions.passphraseMessage;
pub const unlock = questions.unlock;
pub const git_asks = questions.git_asks;
pub const answer_ok = questions.answer_ok;
pub const gitQuestion = questions.gitQuestion;
pub const waiting_for_answer = questions.waiting_for_answer;

pub const formDialog = form_dialogs.formDialog;
pub const squashCommits = form_dialogs.squashCommits;
pub const renameBranch = form_dialogs.renameBranch;
pub const newBranchBase = form_dialogs.newBranchBase;
pub const edit_git_flow = form_dialogs.edit_git_flow;
pub const save_git_flow = form_dialogs.save_git_flow;
pub const git_flow_kept = form_dialogs.git_flow_kept;
pub const startGitFlow = form_dialogs.startGitFlow;
pub const gitFlowStarts = form_dialogs.gitFlowStarts;
pub const finishGitFlow = form_dialogs.finishGitFlow;
pub const finishGitFlowBranch = form_dialogs.finishGitFlowBranch;
pub const finishGitFlowItem = form_dialogs.finishGitFlowItem;
pub const gitFlowFinishes = form_dialogs.gitFlowFinishes;
pub const renameKeepsRemote = form_dialogs.renameKeepsRemote;
pub const renameRemote = form_dialogs.renameRemote;
pub const remoteUrlOf = form_dialogs.remoteUrlOf;
pub const tagAt = form_dialogs.tagAt;
pub const editMessageOf = form_dialogs.editMessageOf;
pub const no_remote = form_dialogs.no_remote;
pub const noRemoteToPublish = form_dialogs.noRemoteToPublish;
pub const save_and_publish = form_dialogs.save_and_publish;
pub const edit_alias = form_dialogs.edit_alias;
pub const save_alias = form_dialogs.save_alias;
pub const mergeInto = form_dialogs.mergeInto;
pub const rebaseTitle = form_dialogs.rebaseTitle;
pub const start_rebase = form_dialogs.start_rebase;
pub const cherry_pick_title = form_dialogs.cherry_pick_title;
pub const cherry_pick_button = form_dialogs.cherry_pick_button;
pub const mergeStatus = form_dialogs.mergeStatus;
pub const rebaseStatus = form_dialogs.rebaseStatus;
pub const upToDate = form_dialogs.upToDate;
pub const cherryPickStatus = form_dialogs.cherryPickStatus;
pub const review_branches = form_dialogs.review_branches;
pub const reviewMessage = form_dialogs.reviewMessage;
pub const reviewEmpty = form_dialogs.reviewEmpty;
pub const deleteBranches = form_dialogs.deleteBranches;
pub const reviewUnmerged = form_dialogs.reviewUnmerged;

pub const missingTitle = repositories.missingTitle;
pub const lastSeenAt = repositories.lastSeenAt;
pub const updateFrom = repositories.updateFrom;
pub const checkOut = repositories.checkOut;
pub const inNewWindow = repositories.inNewWindow;
pub const inWorktree = repositories.inWorktree;
pub const trackedBy = repositories.trackedBy;
pub const checkedOut = repositories.checkedOut;
pub const areaBadge = repositories.areaBadge;

pub const loading = history.loading;
pub const issueCount = issues.issueCount;
pub const noneShown = issues.noneShown;
pub const nonePickable = issues.nonePickable;
pub const notPushed = issues.notPushed;
pub const unmerged = issues.unmerged;
pub const progress = issues.progress;
pub const forgeIds = issues.forgeIds;
pub const assignee = issues.assignee;
pub const description_changed = issues.description_changed;
pub const newState = issues.newState;
pub const removedStates = issues.removedStates;
pub const commitCount = history.commitCount;
pub const signatureLine = history.signatureLine;
pub const commitsFound = history.commitsFound;
pub const reflogCount = history.reflogCount;
pub const reflogByline = history.reflogByline;
pub const reflogMoved = history.reflogMoved;
pub const fileHistory = history.fileHistory;
pub const authorFilter = history.authorFilter;
pub const showCommitsBy = history.showCommitsBy;
pub const commitsBy = history.commitsBy;
pub const behindParent = history.behindParent;
pub const descriptionToggle = history.descriptionToggle;
pub const compareTitle = history.compareTitle;
pub const compareTab = history.compareTab;
pub const compareBadge = history.compareBadge;
pub const compareEmpty = history.compareEmpty;
pub const compareMerge = history.compareMerge;
pub const foreseen = history.foreseen;
pub const unrelated_histories = history.unrelated_histories;
pub const the_compared_branch = history.the_compared_branch;
pub const strategyDescription = history.strategyDescription;
pub const deleteTags = history.deleteTags;
pub const exportTag = history.exportTag;
pub const savedName = history.savedName;
pub const reorderCommits = history.reorderCommits;
pub const moving = history.moving;

pub const date = times.date;
pub const byline = times.byline;
pub const when = times.when;
pub const lastFetched = times.lastFetched;
pub const tipCommitted = times.tipCommitted;
pub const yearOf = times.yearOf;
pub const initials = times.initials;

pub const remoteButton = remote.remoteButton;
pub const remoteHelp = remote.remoteHelp;
pub const remoteBadge = remote.remoteBadge;
pub const remoteMenu = remote.remoteMenu;
pub const fetchRemote = remote.fetchRemote;

pub const no_repository = calls.no_repository;
pub const commit_conflicted = calls.commit_conflicted;
pub const rewrites_merge = calls.rewrites_merge;
pub const statusUnread = calls.statusUnread;
pub const gitTooOld = calls.gitTooOld;
pub const notice = calls.notice;
pub const issuesNotSynced = calls.issuesNotSynced;
pub const issueNotClosed = calls.issueNotClosed;
pub const appErrorTitle = calls.appErrorTitle;
pub const errorTitle = calls.errorTitle;
pub const byPlatform = calls.byPlatform;
pub const shellFailure = calls.shellFailure;
pub const lasts = calls.lasts;
pub const Lasting = calls.Lasting;
pub const lastingFailure = calls.lastingFailure;
pub const askedOf = calls.askedOf;
pub const doing = calls.doing;

pub const request_unread = outside.request_unread;
pub const folder_not_absolute = outside.folder_not_absolute;
pub const no_command_line_tool = outside.no_command_line_tool;
pub const nothing_arrives = outside.nothing_arrives;
pub const noBranch = outside.noBranch;
pub const noCommit = outside.noCommit;
pub const noBranchHolds = outside.noBranchHolds;
pub const notInHistory = outside.notInHistory;
pub const toolTitle = outside.toolTitle;
pub const toolMessage = outside.toolMessage;

pub const about_name = app_windows.about_name;
pub const about_version = app_windows.about_version;
pub const default_program = app_windows.default_program;
pub const no_tool = app_windows.no_tool;
pub const program_not_found = app_windows.program_not_found;
pub const keyMark = app_windows.keyMark;
pub const keyName = app_windows.keyName;

test {
    _ = words;
    _ = changes;
    _ = withheld;
    _ = conflicts;
    _ = confirmations;
    _ = questions;
    _ = form_dialogs;
    _ = repositories;
    _ = history;
    _ = issues;
    _ = times;
    _ = remote;
    _ = calls;
    _ = app_windows;
    _ = outside;
    _ = files;
    _ = completion;
}
