//! kettle: a TypeScript library of kitchen timers, whose issues are kept in the repository by
//! `git issue`: bugs and features in two milestones, a parent with a sub-issue, a closed one.

const std = @import("std");
const main = @import("main.zig");
const Repo = main.Repo;
const Person = main.Person;

pub const sample: main.Sample = .{
    .name = "kettle",
    .tasks = @embedFile("tasks/kettle.md"),
    .build = build,
    .checks = .{
        .{ .label = "the issue of the README's typo is closed", .holds = typoClosed },
        .{ .label = "the issue of the empty schedule is in progress", .holds = crashInProgress },
        .{ .label = "an open issue of the drift, labelled bug, in milestone 1.1", .holds = driftReported },
        .{ .label = "the Windows build is a sub-issue of Release 2.0", .holds = windowsUnderRelease },
        .{ .label = "the countdown is fixed, and its issue closed by the fix's commit", .holds = countdownFixed },
    },
};

const typo_title = "Typo in the README: 'recieve'";
const countdown_title = "Countdown ends one second early";
const crash_title = "Crash when a schedule is empty";
const release_title = "Release 2.0";
const windows_title = "The Windows build fails on paths with spaces";

fn build(r: *Repo) !void {
    _ = try r.git(&.{ "init", "--quiet" });
    try r.commitFiles(Person.aiko, 0, "Start kettle, timers for the kitchen", &.{
        .{ .path = "package.json", .data = package_json },
        .{ .path = "tsconfig.json", .data = tsconfig },
        .{ .path = "README.md", .data = readme_typo },
        .{ .path = "src/index.ts", .data = index_first },
        .{ .path = "src/countdown.ts", .data = countdown },
    });
    try r.commitFiles(Person.aiko, 3 * 60, "Run several timers from a schedule", &.{
        .{ .path = "src/schedule.ts", .data = schedule },
        .{ .path = "src/index.ts", .data = index_schedule },
    });

    const v1_1 = try r.createMilestone(Person.aiko, "1.1", "Fixes for the first people who use kettle");
    const v2_0 = try r.createMilestone(Person.aiko, "2.0", "Pause and resume, and builds on every platform");
    const publish = try r.createIssue(Person.aiko, .{
        .title = "Publish to npm",
        .label = "release",
        .description = &.{"Publish 1.0 to npm as `kettle-timers`, the name `kettle` being taken."},
    });
    _ = try r.git(&.{ "issue", "state", publish, "--close", "--message", "Published as kettle-timers 1.0.0" });
    const typo = try r.createIssue(Person.tomas, .{
        .title = typo_title,
        .label = "docs",
        .description = &.{"The README says the callback will \"recieve\" the timer's name."},
    });
    _ = try r.createIssue(Person.priya, .{
        .title = countdown_title,
        .label = "bug",
        .milestone = v1_1,
        .description = &.{
            "A countdown of 10 seconds shows 0 and rings when a second is still left: " ++
                "`remaining()` rounds the milliseconds left down to whole seconds.",
            "To see it: `new Countdown(10).start()`, and watch the seconds it reports.",
        },
    });
    _ = try r.createIssue(Person.lukas, .{
        .title = crash_title,
        .label = "bug",
        .milestone = v1_1,
        .description = &.{"`new Schedule([]).start()` throws `TypeError: Cannot read properties of undefined`."},
    });
    const release = try r.createIssue(Person.aiko, .{
        .title = release_title,
        .label = "release",
        .milestone = v2_0,
        .description = &.{
            "What 2.0 is to hold: pausing and resuming a countdown, and builds that pass on " ++
                "Linux, macOS and Windows.",
        },
    });
    _ = try r.createIssue(Person.priya, .{
        .title = "Pause and resume a countdown",
        .label = "feature",
        .parent = release,
        .description = &.{"A countdown can be paused and resumed, keeping the time that is left."},
    });
    _ = try r.createIssue(Person.tomas, .{
        .title = windows_title,
        .label = "build",
        .description = &.{
            "`npm run build` fails on Windows where the project's folder has a space in its name: " ++
                "the script passes the path to tsc without quotes.",
        },
    });

    try r.commitFiles(Person.tomas, 2 * 24 * 60, "Spell receive right in the README", &.{
        .{ .path = "README.md", .data = readme },
    });
    try r.as(Person.tomas, 5);
    _ = try r.git(&.{ "issue", "comment", typo, "--message", "I fixed this in the README on main, I think." });
}

fn issue(r: *Repo, title: []const u8) !std.json.ObjectMap {
    return try r.issue(title) orelse error.IssueMissing;
}

fn typoClosed(r: *Repo) !bool {
    return std.mem.eql(u8, main.field(try issue(r, typo_title), "state").?, "closed");
}

fn crashInProgress(r: *Repo) !bool {
    const crash = try issue(r, crash_title);
    return std.mem.eql(u8, main.field(crash, "workflow") orelse return false, "in-progress");
}

fn driftReported(r: *Repo) !bool {
    for (try r.issues()) |item| {
        const object = item.object;
        if (std.ascii.findIgnoreCase(main.field(object, "title").?, "drift") == null) continue;
        if (!std.mem.eql(u8, main.field(object, "state").?, "open")) continue;
        if (!std.mem.eql(u8, main.field(object, "milestone") orelse continue, "1.1")) continue;
        for (object.get("labels").?.array.items) |label| {
            if (std.mem.eql(u8, label.string, "bug")) return true;
        }
    }
    return false;
}

fn windowsUnderRelease(r: *Repo) !bool {
    const release = main.field(try issue(r, release_title), "id").?;
    const parent = main.field(try issue(r, windows_title), "parent") orelse return false;
    return std.mem.eql(u8, parent, release);
}

fn countdownFixed(r: *Repo) !bool {
    const bug = try issue(r, countdown_title);
    if (!std.mem.eql(u8, main.field(bug, "state").?, "closed")) return false;
    const fixed_by = main.field(bug.get("fields").?.object, "Fixed-By") orelse return false;
    const fix = try r.commitOf(fixed_by) orelse return false;
    if (!try r.isAncestor(fix, "HEAD")) return false;
    var touched = false;
    for (try r.changedIn(fix)) |path| {
        if (std.mem.eql(u8, path, "src/countdown.ts")) touched = true;
    }
    const code = try r.fileAt("HEAD", "src/countdown.ts");
    return touched and !main.contains(code, "Math.floor(") and main.contains(code, "Math.ceil(");
}

const package_json =
    \\{
    \\  "name": "kettle-timers",
    \\  "version": "1.0.0",
    \\  "description": "Kitchen timers: countdowns and schedules of them",
    \\  "main": "dist/index.js",
    \\  "types": "dist/index.d.ts",
    \\  "scripts": {
    \\    "build": "tsc -p tsconfig.json",
    \\    "test": "node --test dist/"
    \\  },
    \\  "license": "MIT",
    \\  "devDependencies": {
    \\    "typescript": "^5.6.0"
    \\  }
    \\}
    \\
;

const tsconfig =
    \\{
    \\  "compilerOptions": {
    \\    "target": "ES2022",
    \\    "module": "NodeNext",
    \\    "declaration": true,
    \\    "outDir": "dist",
    \\    "strict": true
    \\  },
    \\  "include": ["src"]
    \\}
    \\
;

const readme_typo =
    \\# kettle
    \\
    \\Timers for the kitchen: a countdown for the eggs, and a schedule of them for a whole meal.
    \\
    \\```ts
    \\import { Countdown } from "kettle-timers";
    \\
    \\const eggs = new Countdown(6 * 60, "eggs");
    \\eggs.onTick((seconds) => console.log(seconds));
    \\eggs.onDone((name) => console.log(`${name} are done`));
    \\eggs.start();
    \\```
    \\
    \\The callback of `onDone` will recieve the timer's name.
    \\
;

const readme =
    \\# kettle
    \\
    \\Timers for the kitchen: a countdown for the eggs, and a schedule of them for a whole meal.
    \\
    \\```ts
    \\import { Countdown } from "kettle-timers";
    \\
    \\const eggs = new Countdown(6 * 60, "eggs");
    \\eggs.onTick((seconds) => console.log(seconds));
    \\eggs.onDone((name) => console.log(`${name} are done`));
    \\eggs.start();
    \\```
    \\
    \\The callback of `onDone` will receive the timer's name.
    \\
;

const index_first =
    \\export { Countdown } from "./countdown.js";
    \\
;

const index_schedule =
    \\export { Countdown } from "./countdown.js";
    \\export { Schedule } from "./schedule.js";
    \\
;

const countdown =
    \\type TickListener = (secondsLeft: number) => void;
    \\type DoneListener = (name: string) => void;
    \\
    \\/** A timer that counts down whole seconds and says when it is done. */
    \\export class Countdown {
    \\  private end = 0;
    \\  private interval: ReturnType<typeof setInterval> | undefined;
    \\  private tickListeners: TickListener[] = [];
    \\  private doneListeners: DoneListener[] = [];
    \\
    \\  constructor(
    \\    readonly seconds: number,
    \\    readonly name = "timer",
    \\  ) {}
    \\
    \\  onTick(listener: TickListener): void {
    \\    this.tickListeners.push(listener);
    \\  }
    \\
    \\  onDone(listener: DoneListener): void {
    \\    this.doneListeners.push(listener);
    \\  }
    \\
    \\  start(): void {
    \\    this.end = Date.now() + this.seconds * 1000;
    \\    this.interval = setInterval(() => this.tick(), 250);
    \\  }
    \\
    \\  stop(): void {
    \\    clearInterval(this.interval);
    \\    this.interval = undefined;
    \\  }
    \\
    \\  /** The whole seconds left. */
    \\  remaining(): number {
    \\    return Math.max(0, Math.floor((this.end - Date.now()) / 1000));
    \\  }
    \\
    \\  private tick(): void {
    \\    const left = this.remaining();
    \\    for (const listener of this.tickListeners) listener(left);
    \\    if (left === 0) {
    \\      this.stop();
    \\      for (const listener of this.doneListeners) listener(this.name);
    \\    }
    \\  }
    \\}
    \\
;

const schedule =
    \\import { Countdown } from "./countdown.js";
    \\
    \\/** Countdowns that run one after the other, such as the steps of a recipe. */
    \\export class Schedule {
    \\  private current = 0;
    \\
    \\  constructor(private readonly steps: Countdown[]) {}
    \\
    \\  start(): void {
    \\    this.run(this.steps[this.current]);
    \\  }
    \\
    \\  private run(step: Countdown): void {
    \\    step.onDone(() => {
    \\      this.current += 1;
    \\      if (this.current < this.steps.length) this.run(this.steps[this.current]);
    \\    });
    \\    step.start();
    \\  }
    \\}
    \\
;
