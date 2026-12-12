//! Builds GitDesk's Zig side. The UI machine library is the dependency `uim`, fetched by build.zig.zon.

const std = @import("std");
const uim_build = @import("uim");

pub fn build(b: *std.Build) void {
    // On a Mac the core is built for macOS 26, the system the shell needs (ADR 0087), and not for
    // the newer one it may be built on; `-Dtarget` names another.
    var query = b.standardTargetOptionsQueryOnly(.{});
    if (query.os_tag == null and query.os_version_min == null and b.graph.host.result.os.tag == .macos) {
        query.os_version_min = .{ .semver = .{ .major = 26, .minor = 0, .patch = 0 } };
    }
    const target = b.resolveTargetQuery(query);
    // What ships is built `-Doptimize=ReleaseSafe`: with Zig's safety checks, where a failed
    // assertion ends the process (ADR 0242).
    const optimize = b.standardOptimizeOption(.{});
    // The thread sanitizer, on the library, the machine, the app core, the journeys, the core with
    // its executors and their tests, and nightwatch, which inherits it from the core: a host runs
    // its executors and its sources on threads. The exploration runs under it in brief alone, in
    // `test-fast`.
    const sanitize_thread = b.option(bool, "sanitize-thread", "Build the core and its tests with TSan");
    // How thin the exploration's coverage is: the points fewer than this many seeds reached.
    const thin = b.option(
        usize,
        "thin",
        "Print the points fewer than this many seeds of the exploration reached, and those the hosted sessions reach",
    );

    // The file watcher of the executors. On macOS it watches with FSEvents, one stream for a
    // whole tree (docs/adr/index.md#0136).
    const nightwatch_dep = if (target.result.os.tag == .macos)
        b.dependency("nightwatch", .{ .target = target, .optimize = optimize, .macos_fsevents = true })
    else
        b.dependency("nightwatch", .{ .target = target, .optimize = optimize });
    const nightwatch = nightwatch_dep.module("nightwatch");

    // GitDesk's version, as build.zig.zon states it: the machine's texts word it, and the macOS
    // shell's Info.plist takes it
    // (docs/adr/index.md#0183).
    const version = @import("build.zig.zon").version;
    const options = b.addOptions();
    options.addOption([]const u8, "version", version);
    // The modules the machine imports beside `uim`, in the core and in the header's generator
    // alike. The release notes and the third-party notices, files at the repository's root, are
    // modules the machine embeds (`src/shipped.zig`), which About shows.
    const machine_imports: []const std.Build.Module.Import = &.{
        .{ .name = "gitdesk_options", .module = options.createModule() },
        .{ .name = "release_notes", .module = b.createModule(.{ .root_source_file = b.path("RELEASE_NOTES.md") }) },
        .{
            .name = "third_party_notices",
            .module = b.createModule(.{ .root_source_file = b.path("THIRD_PARTY_NOTICES.md") }),
        },
    };

    // The build GitDesk is made from: the commit, with `+changes` where git lists a change, which
    // the first line of a log and the head of a history the simulator keeps name
    // (docs/adr/0281-a-log-names-the-build-it-was-recorded-on.md). Git is asked at every build,
    // by a step, and not here: the configuration of a build is cached.
    const build_name_run = b.addRunArtifact(b.addExecutable(.{
        .name = "gitdesk-build-name",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/build_name.zig"),
            .target = b.graph.host,
        }),
    }));
    build_name_run.setCwd(b.path("."));
    build_name_run.has_side_effects = true;
    const build_name_file = build_name_run.captureStdOut(.{ .basename = "gitdesk_build.zig" });
    const build_name = b.createModule(.{ .root_source_file = build_name_file });

    const modules = addModules(b, target, optimize, sanitize_thread, machine_imports, build_name);
    const uim_dep = modules.uim_dep;
    const uim = modules.uim;
    const machine = modules.machine;
    const layers = modules.layers;
    const app = modules.app;
    const issuez = modules.issuez;
    const issues = modules.issues;
    const machine_file = b.path("src/machine.zig");

    // The C header of the core's ABI, for the shells. It isn't checked in.
    const header = uim_build.addMachineHeader(b, uim_dep, "gitdesk.h", machine_file, machine_imports, "gd");
    const header_step = b.step("header", "Write the C header of the core to zig-out/include");
    header_step.dependOn(&b.addInstallHeaderFile(header, "gitdesk.h").step);

    // The header as a C compiler reads it.
    const header_module = b.addTranslateC(.{
        .root_source_file = header,
        .target = target,
        .optimize = optimize,
    }).createModule();

    // `test-fast` is what a step in the making runs: the machine, the app core, its journeys, the
    // reading of Markdown, the layers, the macOS shell's layer, the executors' parsers, the
    // tokeniser of grammars and the exploration in brief, with no git. `test` runs it and the rest.
    const fast_step = b.step(
        "test-fast",
        "Run the machine, the app core, the layers, the executors' parsers, the tokeniser and a brief exploration",
    );
    const test_step = b.step("test", "Run tests");
    test_step.dependOn(fast_step);
    const machine_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("test/gitdesk_machine_test.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "uim", .module = uim },
                .{ .name = "gitdesk_machine", .module = machine },
                .{ .name = "gitdesk_h", .module = header_module },
            },
        }),
    });
    fast_step.dependOn(&b.addRunArtifact(machine_tests).step);

    fast_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = app })).step);
    fast_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = modules.markdown })).step);

    // The journeys through the app core, with no host and no executor.
    const journeys_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("test/journeys_test.zig"),
            .target = target,
            .optimize = optimize,
            .sanitize_thread = sanitize_thread,
            .imports = &.{
                .{ .name = "uim", .module = uim },
                .{ .name = "gitdesk_machine", .module = machine },
                .{ .name = "gitdesk_app", .module = app },
            },
        }),
    });
    fast_step.dependOn(&b.addRunArtifact(journeys_tests).step);

    // The simulation of the app core: the exploration of its seeds, sessions through a host on the
    // simulator's scheduler, with the fake git as the executor of an effect. Its binary holds the
    // journeys and the random sessions through a host of test/hosted_simulation_test.zig too, on
    // the host's threads or on a scheduler (docs/adr/index.md#0201), so the world and the app core
    // are compiled once for them all. `-Dthin=N` prints the points each reaches.
    // Its seeds are fixed, so that a run repeats.
    // A session or a round that ends at a violation, or at an assertion that ends the process,
    // leaves the file of its history here, which uim's `readKept` reads back and `replayHosted`
    // replays (uim's docs/architecture.md, section 5.1).
    const histories = b.graph.path(.install_prefix, "histories");
    const simulation_options = b.addOptions();
    simulation_options.addOptionPathUntracked("histories", histories);
    simulation_options.addOption(?usize, "thin", thin);
    simulation_options.addOption(bool, "daily", false);
    simulation_options.addOption(?[]const u8, "date", null);
    simulation_options.addOption(?[]const u8, "seeds", null);
    simulation_options.addOption(bool, "brief", false);
    // The filters of a test binary, which its test holds to its tests (test/test_filters.zig): a
    // filter that matches no test fails the run.
    simulation_options.addOption([]const []const u8, "filters", &.{});
    const simulation = simulation_options.createModule();
    const app_tests = addSimulationTest(b, "test/simulation_test.zig", optimize, sanitize_thread, modules, simulation);

    // The exploration in brief, in `test-fast`: two seeds and a small budget, held to the
    // invariants alone, where most violations a step brings show in seconds.
    const brief_options = b.addOptions();
    brief_options.addOption(?usize, "thin", null);
    brief_options.addOption(bool, "daily", false);
    brief_options.addOption(?[]const u8, "date", null);
    brief_options.addOption(?[]const u8, "seeds", null);
    brief_options.addOption(bool, "brief", true);
    brief_options.addOptionPathUntracked("histories", histories);
    // Each script of the simulation runs there too, and fails where it can't take a step, with the
    // tests of the file that explore nothing.
    const brief_filters: []const []const u8 = &.{
        "an exploration keeps GitDesk's invariants",
        "every script takes its steps",
        "a day names its seeds",
        "a change from outside spares the worktree",
        "a fetch told to stop is killed",
        "a read of a call another replaced",
        "a file's history ended over a branch",
        "a window reopened where its model was",
        "the columns written to .gitissuez",
    };
    brief_options.addOption([]const []const u8, "filters", brief_filters);
    const brief_tests = addSimulationTest(
        b,
        "test/simulation_test.zig",
        optimize,
        sanitize_thread,
        modules,
        brief_options.createModule(),
    );
    brief_tests.filters = brief_filters;
    fast_step.dependOn(&b.addRunArtifact(brief_tests).step);
    // The simulation alone, as a check of the world is made: run in a slot, as the suite is.
    const sim_step = b.step("test-sim", "Run the exploration and the sessions through a host alone");
    sim_step.dependOn(&b.addRunArtifact(app_tests).step);
    test_step.dependOn(sim_step);

    // The probe for a planted fault (tools/mutants.sh): no part of `zig build test`.
    const probe_messages = b.option(usize, "probe-messages", "How many messages each seed of the probe's " ++
        "exploration chooses") orelse 100_000;
    const probe_options = b.addOptions();
    probe_options.addOption(usize, "messages", probe_messages);
    const probe_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("test/mutant_probe_test.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "uim", .module = uim },
                .{ .name = "gitdesk_machine", .module = machine },
                .{ .name = "gitdesk_app", .module = app },
                .{ .name = "issuez", .module = issuez },
                .{ .name = "gitdesk_issues", .module = issues },
                .{ .name = "probe_options", .module = probe_options.createModule() },
            },
        }),
    });
    b.step("probe", "Explore, and run sessions through a host, for a planted fault").dependOn(
        &b.addRunArtifact(probe_tests).step,
    );
    // `test` compiles it, and runs it not, so that a change to what it reads that breaks it is
    // found. `test-fast` doesn't: the compile adds half again to its time.
    test_step.dependOn(&probe_tests.step);

    // The exploration with seeds of the day, built `ReleaseSafe` whatever `-Doptimize` says, as
    // the app ships (ADR 0242), where it runs five to ten times as fast as in Debug. The test
    // draws its seeds from the day its clock says, or from the day `-Ddate` names, or takes
    // those `-Dseeds` gives, prints them first, and fails on a violation alone. The day is read
    // by the test, not here: the configuration of a build is cached, and one read here would
    // keep the seeds of the day it was made. So the run is one with side effects, run each time.
    const daily_options = b.addOptions();
    daily_options.addOption(?usize, "thin", thin);
    daily_options.addOption(bool, "daily", true);
    daily_options.addOption(bool, "brief", false);
    daily_options.addOptionPathUntracked("histories", histories);
    daily_options.addOption([]const []const u8, "filters", &.{});
    daily_options.addOption(?[]const u8, "date", b.option(
        []const u8,
        "date",
        "The day test-sim-daily draws its seeds from, as 2026-11-23; today, in UTC, by default",
    ));
    daily_options.addOption(?[]const u8, "seeds", b.option(
        []const u8,
        "seeds",
        "The seeds test-sim-daily explores, as 207800,207801: a run of a day again",
    ));
    const daily_modules = addModules(b, target, .safe, null, machine_imports, build_name);
    const daily_tests = addSimulationTest(
        b,
        "test/simulation_test.zig",
        .safe,
        null,
        daily_modules,
        daily_options.createModule(),
    );
    const daily_run = b.addRunArtifact(daily_tests);
    daily_run.has_side_effects = true;
    b.step("test-sim-daily", "Run the exploration in ReleaseSafe with seeds of the day, or of -Ddate or -Dseeds")
        .dependOn(&daily_run.step);

    // What the view models cost with a long history or many changed files. It runs only when
    // asked for, in the mode `-Doptimize` names.
    const bench = b.addExecutable(.{
        .name = "view_models_bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/view_models_bench.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "uim", .module = uim },
                .{ .name = "gitdesk_app", .module = app },
            },
        }),
    });
    b.step("bench", "Measure what the view models cost with a long history or many changed files")
        .dependOn(&b.addRunArtifact(bench).step);
    // Compiled by `test`, and not run, as the probe is.
    test_step.dependOn(&bench.step);

    // The askpass helper git and ssh start to ask the person, a program of its own beside the core,
    // installed as `zig-out/bin/gitdesk-askpass`. A shell ships it and names it in the settings
    // (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md). The executors read what the two say
    // to each other from its file, as the module `gitdesk_askpass`.
    const askpass_module = b.createModule(.{
        .root_source_file = b.path("askpass/askpass.zig"),
        .target = target,
        .optimize = optimize,
    });
    const askpass = b.addExecutable(.{ .name = "gitdesk-askpass", .root_module = askpass_module });
    const install_askpass = b.addInstallArtifact(askpass, .{});
    b.getInstallStep().dependOn(&install_askpass.step);

    // The command line tool, `gitdesk`, which hands what it is asked to the app it belongs to,
    // installed as `zig-out/bin/gitdesk`; the shell ships it as a helper
    // (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md). Its reading of its
    // arguments is tested in `test-fast`.
    const cli_options = b.addOptions();
    cli_options.addOption([]const u8, "version", version);
    const cli_module = b.createModule(.{
        .root_source_file = b.path("cli/gitdesk.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "gitdesk_cli_options", .module = cli_options.createModule() }},
    });
    const cli = b.addExecutable(.{ .name = "gitdesk", .root_module = cli_module });
    const install_cli = b.addInstallArtifact(cli, .{});
    b.getInstallStep().dependOn(&install_cli.step);
    fast_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = cli_module })).step);

    // A remote over HTTP that asks for a password: what the tests' remote answers with, and a
    // program of its own the smoke test of the macOS shell serves a repository with. It is not
    // installed.
    const http_remote_module = b.createModule(.{
        .root_source_file = b.path("tools/http_remote.zig"),
        .target = target,
        .optimize = optimize,
    });
    const http_remote = b.addExecutable(.{ .name = "http-remote", .root_module = http_remote_module });

    // The sample repositories whose tasks people who don't know GitDesk work in it:
    // `zig build sample-repos -- <dir> [<sample>]` builds them, `zig build sample-check -- <dir>
    // [<sample>]` checks the tasks.
    const sample_repos = b.addExecutable(.{ .name = "gitdesk-sample-repos", .root_module = b.createModule(.{
        .root_source_file = b.path("tools/sample_repos/main.zig"),
        .target = target,
        .optimize = optimize,
    }) });
    const build_samples = b.addRunArtifact(sample_repos);
    build_samples.addArg("build");
    build_samples.addPassthruArgs();
    b.step("sample-repos", "Build the five sample repositories and their tasks anew in the folder after --")
        .dependOn(&build_samples.step);
    const check_samples = b.addRunArtifact(sample_repos);
    check_samples.addArg("check");
    check_samples.addPassthruArgs();
    b.step("sample-check", "Say which tasks of the sample repositories in the folder after -- hold")
        .dependOn(&check_samples.step);

    // The command of a driven session of the macOS shell, which `zig build drive` starts:
    // installed as zig-out/bin/gitdesk-drive.
    const drive_client = b.addExecutable(.{ .name = "gitdesk-drive", .root_module = b.createModule(.{
        .root_source_file = b.path("tools/drive.zig"),
        .target = target,
        .optimize = optimize,
    }) });
    const install_drive_client = b.addInstallArtifact(drive_client, .{});
    b.getInstallStep().dependOn(&install_drive_client.step);

    // The tokeniser of a diff's colours, with Oniguruma's C, which the executors alone import. Its
    // tests run on grammars of their own, and need no grammar the build fetches.
    const syntax = addSyntax(b, target, optimize, sanitize_thread, machine);
    fast_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = syntax })).step);
    // The grammars the app ships, converted and packed by `tools/grammars.zig`, and the table of
    // the languages of files, as the module `gitdesk_grammars` the executors embed; the notices
    // of the grammars in `THIRD_PARTY_NOTICES.md`; and the test of the tokeniser against
    // vscode-textmate on them.
    const grammars = addGrammars(b, target, optimize, machine_imports, build_name, syntax, fast_step);

    // The core as the shells link it: the machine, the app core, the executors and the C ABI.
    const core = b.createModule(.{
        .root_source_file = b.path("src/core.zig"),
        .target = target,
        .optimize = optimize,
        .sanitize_thread = sanitize_thread,
        .pic = true,
        .imports = &.{
            .{ .name = "uim", .module = uim },
            .{ .name = "gitdesk_machine", .module = machine },
            .{ .name = "gitdesk_app", .module = app },
            .{ .name = "nightwatch", .module = nightwatch },
            .{ .name = "issuez", .module = issuez },
            .{ .name = "gitdesk_issues", .module = issues },
            .{ .name = "gitdesk_askpass", .module = askpass_module },
            .{ .name = "gitdesk_build", .module = build_name },
            .{ .name = "gitdesk_syntax", .module = syntax },
            .{ .name = "gitdesk_grammars", .module = grammars },
        },
    });
    // The installed static library, with the header: what the macOS shell links and reads.
    var install_static: *std.Build.Step = undefined;
    for ([_]std.lang.LinkMode{ .static, .dynamic }) |linkage| {
        const lib = b.addLibrary(.{ .name = "gitdesk", .linkage = linkage, .root_module = core });
        // A shell is linked by another compiler, which brings no compiler-rt of Zig's.
        lib.bundle_compiler_rt = true;
        lib.installHeader(header, "gitdesk.h");
        // Without the safety checks a failed assertion is undefined behaviour: no shell links
        // such a core.
        if (optimize == .fast or optimize == .small) lib.step.dependOn(&b.addFail(
            "the core a shell links is built with safety checks: -Doptimize=ReleaseSafe (ADR 0242)",
        ).step);
        const install = b.addInstallArtifact(lib, .{});
        b.getInstallStep().dependOn(&install.step);
        if (linkage == .static) install_static = &install.step;
    }
    // The core's own tests, the parsers of git's output beside the executors among them: they
    // need no git, so a step runs them.
    fast_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = core })).step);

    // What a read of the status costs against real git with a long history loaded, in a
    // repository it makes or the one its argument names. It runs only when asked for.
    const status_bench = b.addExecutable(.{
        .name = "status_bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("bench/status_bench.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "gitdesk_core", .module = core }},
        }),
    });
    const run_status_bench = b.addRunArtifact(status_bench);
    run_status_bench.addPassthruArgs();
    b.step("bench-status", "Measure what a read of the status costs with a long history loaded")
        .dependOn(&run_status_bench.step);
    test_step.dependOn(&status_bench.step);

    // The macOS shell, a Swift package that links the static library and reads the header, and
    // carries the askpass helper: what it needs of the core is installed, and no more. Its
    // commands run in the repository's folder, from whichever folder `zig build` is run in.
    if (target.result.os.tag == .macos) {
        // The shell is built as the core is: for debugging, or as it ships.
        const configuration = if (optimize == .debug) "debug" else "release";
        const build_shell = b.addSystemCommand(&.{ "shells/macos/build.sh", version, configuration });
        build_shell.setCwd(b.path("."));
        // Where the core is installed, `zig-out` or the prefix `-p` names: the static library,
        // the folder of the header, the askpass helper and the command line tool, by their absolute
        // paths.
        const absolute: std.Build.Step.Run.PathArgOptions = .{ .make_absolute = true };
        build_shell.addFileArg2(b.graph.path(.install_lib, "libgitdesk.a"), absolute);
        build_shell.addDirectoryArg2(b.graph.path(.install_include, ""), absolute);
        build_shell.addFileArg2(b.graph.path(.install_bin, "gitdesk-askpass"), absolute);
        build_shell.addFileArg2(b.graph.path(.install_bin, "gitdesk"), absolute);
        // Git LFS, which the app carries (docs/adr/0301-git-lfs-is-shipped-with-the-app.md).
        if (gitLfs(b)) |program| build_shell.addFileArg2(program, absolute);
        build_shell.step.dependOn(install_static);
        build_shell.step.dependOn(&install_askpass.step);
        build_shell.step.dependOn(&install_cli.step);
        b.step("shell", "Build the macOS shell on the core, as shells/macos/.build/GitDesk.app")
            .dependOn(&build_shell.step);
        const run_shell = b.addSystemCommand(&.{"shells/macos/.build/GitDesk.app/Contents/MacOS/GitDesk"});
        run_shell.setCwd(b.path("."));
        run_shell.step.dependOn(&build_shell.step);
        b.step("run", "Build the core and the macOS shell, and run GitDesk").dependOn(&run_shell.step);
        // The app as it ships, put in the user's ~/Applications in place of the one there. On a
        // build of another optimization the step runs itself again with `-Doptimize=ReleaseSafe`.
        // The one there is removed whole first, so that no file of an older bundle stays; `ditto`
        // makes ~/Applications where it is missing.
        const install_app = b.step(
            "install-app",
            "Build GitDesk as it ships, and install it as ~/Applications/GitDesk.app",
        );
        if (optimize != .safe) {
            const again = b.addSystemCommand(&.{ b.graph.zig_exe, "build", "install-app", "-Doptimize=ReleaseSafe" });
            again.has_side_effects = true;
            install_app.dependOn(&again.step);
        } else if (b.graph.environ_map.get("HOME")) |home| {
            const installed = b.pathJoin(&.{ home, "Applications", "GitDesk.app" });
            const remove = b.addSystemCommand(&.{ "rm", "-rf", installed });
            remove.has_side_effects = true;
            remove.step.dependOn(&build_shell.step);
            const copy = b.addSystemCommand(&.{ "ditto", "shells/macos/.build/GitDesk.app", installed });
            copy.has_side_effects = true;
            copy.step.dependOn(&remove.step);
            install_app.dependOn(&copy.step);
        } else install_app.dependOn(&b.addFail("install-app needs HOME, where ~/Applications is").step);
        // Not a part of `test`: the app draws on a screen. The script serves the remote that asks
        // for a password with the program it is handed, and runs the parts named after `--`, or
        // all of them: `zig build smoke -- history`. It runs them in the session of a second
        // user, by the runner `smoke-runner` stages, so that the app takes no focus here; on this
        // display where `-Dsmoke-display` asks for it, as the job of CI does, whose runner has no
        // second user. A build option and not an argument of the script's: the slot's script,
        // which wakes the display for such a run alone, finds it among the arguments of
        // `zig build`, and `zig build --help` names it.
        const smoke_display = b.option(
            bool,
            "smoke-display",
            "Run the smoke test on this display, not in the session of the user -Dsmoke-user names",
        ) orelse false;
        const smoke_user = b.option(
            []const u8,
            "smoke-user",
            "The user whose session runs the smoke test (default: gitdesk-smoke)",
        ) orelse "gitdesk-smoke";
        // The runner's folder, named after its user, which the user installing it and this user
        // both reach.
        const runner_dir = b.pathJoin(&.{ "/Users/Shared/GitDesk", smoke_user });
        // The programs the script runs, side by side, where it finds the others beside the remote.
        const programs = b.addWriteFiles();
        const remote = programs.addCopyFile(http_remote.getEmittedBin(), "http-remote");
        _ = programs.addCopyFile(drive_client.getEmittedBin(), "gitdesk-drive");
        _ = programs.addCopyFile(sample_repos.getEmittedBin(), "gitdesk-sample-repos");
        const smoke = b.addSystemCommand(&.{"shells/macos/smoke.sh"});
        smoke.setCwd(b.path("."));
        if (!smoke_display) smoke.addArgs(&.{ "--runner", runner_dir });
        smoke.addFileArg(remote);
        smoke.addPassthruArgs();
        smoke.step.dependOn(&build_shell.step);
        smoke.has_side_effects = true;
        b.step(
            "smoke",
            "Build the macOS shell and run its smoke test in a second user's session, or on this display",
        ).dependOn(&smoke.step);
        // A driven session (shells/macos/smoke.sh, at its top): `zig build drive -- kettle <dir>`
        // starts the app on the sample repository kettle in the second user's session, where
        // zig-out/bin/gitdesk-drive gives it commands until `end`; it runs until then. It is run
        // in the smoke slot, which it holds for as long as it runs.
        const drive = b.addSystemCommand(&.{"shells/macos/smoke.sh"});
        drive.setCwd(b.path("."));
        if (!smoke_display) drive.addArgs(&.{ "--runner", runner_dir });
        drive.addFileArg(remote);
        drive.addArg("--drive");
        drive.addPassthruArgs();
        drive.step.dependOn(&build_shell.step);
        drive.step.dependOn(&install_drive_client.step);
        drive.has_side_effects = true;
        b.step(
            "drive",
            "Start a driven session of the macOS shell on a sample repository: -- <sample> <absolute dir>",
        ).dependOn(&drive.step);
        addSmokeRunner(b, runner_dir, smoke_user);
    }

    // GitDesk's layers, read from its source, the askpass helper's and the library's, whose `.zig`
    // files are copied beside the test and read as source, and checked by type on the module of the machine. The
    // test reads the copy's folders too, by the path `sources` gives it.
    const layers_dir = b.addWriteFiles();
    _ = layers_dir.addCopyDirectory(b.path("src"), "src", .{ .include_extensions = &.{".zig"} });
    _ = layers_dir.addCopyDirectory(uim_dep.path("src"), "uim", .{ .include_extensions = &.{".zig"} });
    _ = layers_dir.addCopyDirectory(b.path("askpass"), "askpass", .{ .include_extensions = &.{".zig"} });
    // The root files of the other modules GitDesk's layers import, so that what they re-export is
    // followed: the build's options, the build it is made from, the grammars it ships, the rules
    // of the layers, and the file watcher.
    _ = layers_dir.addCopyFile(options.getOutput(), "modules/gitdesk_options.zig");
    _ = layers_dir.addCopyFile(build_name_file, "modules/gitdesk_build.zig");
    _ = layers_dir.addCopyFile(grammars.root_source_file.?, "modules/gitdesk_grammars.zig");
    _ = layers_dir.addCopyFile(b.path("tools/layers.zig"), "modules/gitdesk_layers.zig");
    _ = layers_dir.addCopyDirectory(b.path("third_party/nightwatch/src"), "nightwatch", .{
        .include_extensions = &.{".zig"},
    });
    // The files of git-native-issuez's module `issuez`, and none of its programs': its root's and
    // those of the folders it imports.
    const issuez_src = modules.issuez_dep.path("src");
    for ([_][]const u8{ "root.zig", "sort.zig", "userdir.zig" }) |name| {
        _ = layers_dir.addCopyFile(issuez_src.path(b, name), b.fmt("issuez/{s}", .{name}));
    }
    for ([_][]const u8{ "auth", "backend", "engine", "format", "import", "mirror", "model" }) |folder| {
        _ = layers_dir.addCopyDirectory(issuez_src.path(b, folder), b.fmt("issuez/{s}", .{folder}), .{
            .include_extensions = &.{".zig"},
        });
    }
    const layers_paths = b.addOptions();
    layers_paths.addOptionPathDirectory("sources", layers_dir.getDirectory());
    const layers_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = layers_dir.addCopyFile(b.path("test/layers_test.zig"), "layers_test.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "gitdesk_machine", .module = machine },
                .{ .name = "gitdesk_layers", .module = layers },
                .{ .name = "layers_paths", .module = layers_paths.createModule() },
            },
        }),
    });
    fast_step.dependOn(&b.addRunArtifact(layers_tests).step);

    // The macOS shell's layer, read from a copy of its `.swift` files by the path `sources` gives
    // the test: its wording, the text it builds and its IO (ADR 0229).
    const swift_dir = b.addWriteFiles();
    _ = swift_dir.addCopyDirectory(b.path("shells/macos/Sources/GitDesk"), "GitDesk", .{
        .include_extensions = &.{".swift"},
    });
    const swift_paths = b.addOptions();
    swift_paths.addOptionPathDirectory("sources", swift_dir.getDirectory().path(b, "GitDesk"));
    const swift_layer_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("test/swift_layer_test.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "swift_paths", .module = swift_paths.createModule() }},
        }),
    });
    fast_step.dependOn(&b.addRunArtifact(swift_layer_tests).step);

    // Which views the macOS shell draws and which actions it sends: a report that fails nothing.
    // Its counting is tested in `test-fast`.
    const shell_report = b.addExecutable(.{
        .name = "shell-report",
        .root_module = b.createModule(.{
            .root_source_file = b.path("test/shell_report_main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "gitdesk_machine", .module = machine }},
        }),
    });
    const shell_report_run = b.addRunArtifact(shell_report);
    shell_report_run.addDirectoryArg2(b.path("shells/macos/Sources/GitDesk"), .{});
    b.step("shell-report", "Print the views the macOS shell doesn't draw and the actions it doesn't send")
        .dependOn(&shell_report_run.step);
    fast_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("test/shell_report.zig"),
        .target = target,
        .optimize = optimize,
    }) })).step);

    // The replay of a session a shell recorded, on the app core: `zig build replay -- <log file>`.
    const replay = b.createModule(.{
        .root_source_file = b.path("tools/replay.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "uim", .module = uim },
            .{ .name = "gitdesk_app", .module = app },
            .{ .name = "gitdesk_build", .module = build_name },
        },
    });
    const run_replay = b.addRunArtifact(b.addExecutable(.{ .name = "gitdesk-replay", .root_module = replay }));
    run_replay.addPassthruArgs();
    b.step("replay", "Replay the log of a recorded session on the app core").dependOn(&run_replay.step);

    // The executors against real git in temporary repositories, through a host and through
    // the exported C functions, and a recorded session replayed. The askpass helper is the one
    // built here.
    const askpass_paths = b.addOptions();
    askpass_paths.addOptionPath("askpass", askpass.getEmittedBin());
    // The tests of a step that changed an executor, alone: `zig build test-git -Dtest-filter=…`.
    // A filter that matches no test fails the run (test/test_filters.zig).
    const git_filters = b.option([]const []const u8, "test-filter", "Run only the tests against git whose " ++
        "names hold one of these") orelse &.{};
    const git_filter_options = b.addOptions();
    git_filter_options.addOption([]const []const u8, "filters", git_filters);
    const core_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("test/core_test.zig"),
            .target = target,
            .optimize = optimize,
            .sanitize_thread = sanitize_thread,
            .imports = &.{
                .{ .name = "uim", .module = uim },
                .{ .name = "gitdesk_machine", .module = machine },
                .{ .name = "gitdesk_app", .module = app },
                .{ .name = "gitdesk_core", .module = core },
                .{ .name = "issuez", .module = issuez },
                .{ .name = "gitdesk_issues", .module = issues },
                .{ .name = "gitdesk_h", .module = header_module },
                .{ .name = "gitdesk_replay", .module = replay },
                .{ .name = "askpass_paths", .module = askpass_paths.createModule() },
                .{ .name = "http_remote", .module = http_remote_module },
                .{ .name = "filter_options", .module = git_filter_options.createModule() },
            },
        }),
        .filters = git_filters,
    });
    const run_core_tests = b.addRunArtifact(core_tests);
    test_step.dependOn(&run_core_tests.step);
    b.step("test-git", "Run the tests against git and the fake git, without the simulation")
        .dependOn(&run_core_tests.step);
}

/// The library, git-native-issuez's `issuez`, GitDesk's machine, what turns the issues of the one
/// into the types of the other, its layers and its app core, for
/// `target`, built `optimize`, and the build they are made from.
const Modules = struct {
    target: std.Build.ResolvedTarget,
    uim_dep: *std.Build.Dependency,
    uim: *std.Build.Module,
    issuez_dep: *std.Build.Dependency,
    issuez: *std.Build.Module,
    issues: *std.Build.Module,
    machine: *std.Build.Module,
    layers: *std.Build.Module,
    markdown: *std.Build.Module,
    app: *std.Build.Module,
    build_name: *std.Build.Module,
};

/// The program `git-lfs` the macOS app carries: the releases of Git LFS for arm64 and for x86_64,
/// each checked to be signed by GitHub, made one program by `lipo`, which keeps the signature of
/// each. Null while the releases are not fetched yet: `zig build` fetches them and runs the build
/// again.
fn gitLfs(b: *std.Build) ?std.Build.LazyPath {
    const releases = [_]?*std.Build.Dependency{
        b.lazyDependency("git_lfs_darwin_arm64", .{}),
        b.lazyDependency("git_lfs_darwin_amd64", .{}),
    };
    const lipo = b.addSystemCommand(&.{ "lipo", "-create", "-output" });
    const program = lipo.addOutputFileArg("git-lfs");
    for (releases) |release| {
        // Zig strips the archive's one top folder, `git-lfs-<version>/`.
        const thin = (release orelse return null).path("git-lfs");
        // GitHub's Developer ID, its team VEKTX9H2N7, as the releases are signed.
        const check = b.addSystemCommand(&.{
            "codesign",
            "--verify",
            "--strict",
            "-R=anchor apple generic and certificate leaf[subject.OU] = VEKTX9H2N7",
        });
        check.addFileArg(thin);
        lipo.step.dependOn(&check.step);
        lipo.addFileArg(thin);
    }
    return program;
}

/// The step `smoke-runner`: stages the runner of the smoke test, `tools/smoke-runner.sh`, and its
/// LaunchAgent in `dir`, with the folders the host hands it jobs in, of the group staff, which both
/// users are in; and prints the command `user` runs once in its Terminal to install it.
fn addSmokeRunner(b: *std.Build, dir: []const u8, user: []const u8) void {
    const plist = b.addWriteFiles().add("runner.plist", b.fmt(
        \\<?xml version="1.0" encoding="UTF-8"?>
        \\<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        \\<plist version="1.0">
        \\<dict>
        \\    <key>Label</key>
        \\    <string>org.gitdesk.smoke-runner</string>
        \\    <key>ProgramArguments</key>
        \\    <array>
        \\        <string>{0s}/smoke-runner.sh</string>
        \\    </array>
        \\    <key>QueueDirectories</key>
        \\    <array>
        \\        <string>{0s}/queue</string>
        \\    </array>
        \\    <key>LimitLoadToSessionType</key>
        \\    <string>Aqua</string>
        \\    <key>ProcessType</key>
        \\    <string>Interactive</string>
        \\    <key>ThrottleInterval</key>
        \\    <integer>2</integer>
        \\    <key>StandardOutPath</key>
        \\    <string>{0s}/runner.log</string>
        \\    <key>StandardErrorPath</key>
        \\    <string>{0s}/runner.log</string>
        \\</dict>
        \\</plist>
        \\
    , .{dir}));
    const folders = b.addSystemCommand(&.{ "install", "-d", "-m", "775", "-g", "staff", dir });
    folders.addArgs(&.{ b.pathJoin(&.{ dir, "queue" }), b.pathJoin(&.{ dir, "jobs" }) });
    folders.has_side_effects = true;
    const runner = b.addSystemCommand(&.{ "install", "-m", "755" });
    runner.addFileArg(b.path("tools/smoke-runner.sh"));
    runner.addArg(b.pathJoin(&.{ dir, "smoke-runner.sh" }));
    runner.has_side_effects = true;
    runner.step.dependOn(&folders.step);
    const agent = b.addSystemCommand(&.{ "install", "-m", "644" });
    agent.addFileArg(plist);
    agent.addArg(b.pathJoin(&.{ dir, "runner.plist" }));
    agent.has_side_effects = true;
    agent.step.dependOn(&runner.step);
    const say = b.addSystemCommand(&.{
        "echo",
        b.fmt(
            \\The runner of the smoke test is staged in {0s}. Install it once, and again where
            \\`zig build smoke` says it is not the one staged last: log in as {1s} by fast user
            \\switching, run in its Terminal
            \\
            \\    {0s}/smoke-runner.sh install
            \\
            \\and switch back. {1s} stays logged in for `zig build smoke`.
        , .{ dir, user }),
    });
    say.has_side_effects = true;
    say.step.dependOn(&agent.step);
    b.step(
        "smoke-runner",
        "Stage the runner of the smoke test for the user -Dsmoke-user names, and say how to install it",
    ).dependOn(&say.step);
}

fn addModules(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    sanitize_thread: ?bool,
    machine_imports: []const std.Build.Module.Import,
    build_name: *std.Build.Module,
) Modules {
    const uim_dep = b.dependency("uim", .{
        .target = target,
        .optimize = optimize,
        .@"sanitize-thread" = sanitize_thread orelse false,
    });
    const uim = uim_dep.module("uim");

    // The issues a repository keeps, which the executors read and the fake git keeps in memory.
    const issuez_dep = b.dependency("git_native_issuez", .{ .target = target, .optimize = optimize });
    const issuez = issuez_dep.module("issuez");

    // GitDesk's machine, written in Zig.
    const machine = b.createModule(.{
        .root_source_file = b.path("src/machine.zig"),
        .target = target,
        .optimize = optimize,
        .sanitize_thread = sanitize_thread,
        .imports = &.{.{ .name = "uim", .module = uim }},
    });
    for (machine_imports) |import| machine.addImport(import.name, import.module);

    // Between the library's issues and the machine's types, which the executors and the fake git
    // read issues with.
    const issues = b.createModule(.{
        .root_source_file = b.path("src/issues.zig"),
        .target = target,
        .optimize = optimize,
        .sanitize_thread = sanitize_thread,
        .imports = &.{
            .{ .name = "issuez", .module = issuez },
            .{ .name = "gitdesk_machine", .module = machine },
        },
    });

    // GitDesk's layers and their rules, which the layers test and the app core's check by type read.
    const layers = b.createModule(.{
        .root_source_file = b.path("tools/layers.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "uim", .module = uim }},
    });

    // Markdown read into a document of the machine's types, which the app core alone imports
    // (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md).
    const markdown = b.createModule(.{
        .root_source_file = b.path("src/markdown/markdown.zig"),
        .target = target,
        .optimize = optimize,
        .sanitize_thread = sanitize_thread,
        .imports = &.{.{ .name = "gitdesk_machine", .module = machine }},
    });

    // GitDesk's app core: the pure part of the core the runtime runs the machine against. Only its
    // test reaches `gitdesk_layers`, from the check of its files by type
    // (docs/adr/index.md#0197).
    const app = b.createModule(.{
        .root_source_file = b.path("src/app.zig"),
        .target = target,
        .optimize = optimize,
        .sanitize_thread = sanitize_thread,
        .imports = &.{
            .{ .name = "uim", .module = uim },
            .{ .name = "gitdesk_machine", .module = machine },
            .{ .name = "gitdesk_markdown", .module = markdown },
            .{ .name = "gitdesk_layers", .module = layers },
        },
    });
    return .{
        .target = target,
        .uim_dep = uim_dep,
        .uim = uim,
        .issuez_dep = issuez_dep,
        .issuez = issuez,
        .issues = issues,
        .machine = machine,
        .layers = layers,
        .markdown = markdown,
        .app = app,
        .build_name = build_name,
    };
}

/// The C of Oniguruma the tokeniser runs, without its other encodings than UTF-8 and ASCII and
/// without its POSIX and GNU interfaces.
const oniguruma_sources = [_][]const u8{
    "regparse.c",          "regcomp.c",           "regexec.c",           "regenc.c",
    "regerror.c",          "regext.c",            "regsyntax.c",         "regtrav.c",
    "regversion.c",        "st.c",                "unicode.c",           "unicode_unfold_key.c",
    "unicode_fold1_key.c", "unicode_fold2_key.c", "unicode_fold3_key.c", "ascii.c",
    "utf8.c",
};

/// The tokeniser of a diff's colours, `src/syntax/`, as the module `gitdesk_syntax`, with
/// Oniguruma 6.9.10 compiled into it from the C of its release, which links libc
/// (docs/adr/0288-the-diff-is-coloured-by-its-language.md).
fn addSyntax(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    sanitize_thread: ?bool,
    machine: *std.Build.Module,
) *std.Build.Module {
    // The release's archive holds its folder.
    const src = b.dependency("oniguruma", .{}).path("src");
    const t = target.result;
    const posix = t.os.tag != .windows;
    // What `configure` would find, from the target.
    const config = b.addConfigHeader(.{
        .style = .{ .cmake = src.path(b, "config.h.cmake.in") },
        .include_path = "config.h",
    }, .{
        .CRAY_STACKSEG_END = null,
        .C_ALLOCA = null,
        .HAVE_ALLOCA = 1,
        .HAVE_ALLOCA_H = if (posix) @as(?i64, 1) else null,
        .HAVE_STDINT_H = 1,
        .HAVE_SYS_TIMES_H = if (posix) @as(?i64, 1) else null,
        .HAVE_SYS_TIME_H = if (posix) @as(?i64, 1) else null,
        .HAVE_SYS_TYPES_H = 1,
        .HAVE_UNISTD_H = if (posix) @as(?i64, 1) else null,
        .HAVE_INTTYPES_H = 1,
        .PACKAGE = null,
        .PACKAGE_VERSION = null,
        .SIZEOF_INT = @as(i64, t.cTypeByteSize(.int).?),
        .SIZEOF_LONG = @as(i64, t.cTypeByteSize(.long).?),
        .SIZEOF_LONG_LONG = @as(i64, t.cTypeByteSize(.longlong).?),
        .SIZEOF_VOIDP = @as(i64, t.ptrBitWidth() / 8),
        .USE_CRNL_AS_LINE_TERMINATOR = null,
        .VERSION = null,
    });
    const module = b.createModule(.{
        .root_source_file = b.path("src/syntax/syntax.zig"),
        .target = target,
        .optimize = optimize,
        .sanitize_thread = sanitize_thread,
        .link_libc = true,
        .imports = &.{.{ .name = "gitdesk_machine", .module = machine }},
    });
    module.addConfigHeader(config);
    module.addIncludePath(src);
    module.addCSourceFiles(.{
        .root = src,
        .files = &oniguruma_sources,
        // As its own build compiles it: without Zig's checks of undefined behaviour in C, which
        // would end the app at a fault of the library's where its search would fail.
        .flags = &.{ "-std=c99", "-DONIG_STATIC", "-fno-sanitize=undefined" },
    });
    return module;
}

/// The files the tokeniser is compared with vscode-textmate on, in `test/syntax/`, each with the
/// scope name of its grammar: languages of code, of text, code inside another language, which
/// includes the other's grammar by its scope name (a block of code in Markdown, the script and
/// the style of a page of HTML), and the grammars of YAML and TOML that are not tm-grammars'.
const syntax_samples = [_]struct { []const u8, []const u8 }{
    .{ "sample.ts", "source.ts" },
    .{ "sample.cpp", "source.cpp" },
    .{ "sample.md", "text.html.markdown" },
    .{ "sample.html", "text.html.basic" },
    .{ "sample.yaml", "source.yaml" },
    .{ "sample.toml", "source.toml" },
};

/// The grammars the app ships, as `tools/grammars.zig` converts and packs them, the module
/// `gitdesk_grammars` (docs/adr/0288-the-diff-is-coloured-by-its-language.md, decision 4). And
/// beside it: `zig build notices`, which writes their notices into `THIRD_PARTY_NOTICES.md`,
/// whose check `test-fast` runs; `test-syntax`, the tokeniser on them, compared with the tokens
/// of vscode-textmate in `test/syntax/`, which `test-fast` runs too; and
/// `zig build syntax-reference -Dvscode-textmate`, which writes those tokens with node.
fn addGrammars(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    machine_imports: []const std.Build.Module.Import,
    build_name: *std.Build.Module,
    syntax: *std.Build.Module,
    fast_step: *std.Build.Step,
) *std.Build.Module {
    // The program runs where the build does, on a tokeniser built for it, which checks the
    // grammars' regexes on Oniguruma.
    const host = b.graph.host;
    const host_machine = addModules(b, host, .fast, null, machine_imports, build_name).machine;
    const tool = b.addExecutable(.{
        .name = "gitdesk-grammars",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/grammars.zig"),
            .target = host,
            .optimize = .fast,
            .imports = &.{.{ .name = "gitdesk_syntax", .module = addSyntax(b, host, .fast, null, host_machine) }},
        }),
    });
    const packages = [_]std.Build.LazyPath{
        b.dependency("tm_grammars", .{}).path(""),
        b.dependency("yaml_grammar", .{}).path(""),
        b.dependency("taplo", .{}).path(""),
        b.dependency("linguist", .{}).path(""),
    };

    const convert = b.addRunArtifact(tool);
    convert.addArg("grammars");
    for (packages) |p| convert.addDirectoryArg(p);
    const out = convert.addOutputDirectoryArg("grammars");
    const grammars = b.createModule(.{
        .root_source_file = out.path(b, "grammars.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "gitdesk_syntax", .module = syntax }},
    });

    const notices = b.path("THIRD_PARTY_NOTICES.md");
    // The licenses of Git LFS, whose notices follow those of the grammars.
    const lfs_licenses = b.path("third_party/git-lfs/licenses");
    const write_notices = b.addRunArtifact(tool);
    write_notices.addArg("notices");
    for (packages) |p| write_notices.addDirectoryArg(p);
    write_notices.addDirectoryArg(lfs_licenses);
    write_notices.addFileArg(notices);
    const written = write_notices.addOutputFileArg("THIRD_PARTY_NOTICES.md");
    const update_notices = b.addUpdateSourceFiles();
    update_notices.addCopyFileToSource(written, "THIRD_PARTY_NOTICES.md");
    b.step("notices", "Write the notices of the grammars and of Git LFS the app ships into THIRD_PARTY_NOTICES.md")
        .dependOn(&update_notices.step);
    const check_notices = b.addRunArtifact(tool);
    check_notices.addArg("notices");
    for (packages) |p| check_notices.addDirectoryArg(p);
    check_notices.addDirectoryArg(lfs_licenses);
    check_notices.addFileArg(notices);
    check_notices.addArg("--check");
    fast_step.dependOn(&check_notices.step);

    const samples = b.addOptions();
    var names: [syntax_samples.len][]const u8 = undefined;
    for (syntax_samples, &names) |s, *name| name.* = s[0];
    samples.addOption([]const []const u8, "samples", &names);
    const syntax_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("test/syntax_test.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "gitdesk_syntax", .module = syntax },
                .{ .name = "gitdesk_grammars", .module = grammars },
                .{ .name = "syntax_samples", .module = samples.createModule() },
            },
        }),
    });
    const syntax_step = b.step("test-syntax", "Compare the tokeniser on the grammars shipped with vscode-textmate");
    syntax_step.dependOn(&b.addRunArtifact(syntax_tests).step);
    fast_step.dependOn(syntax_step);

    // Only this build fetches vscode-textmate and vscode-oniguruma.
    const reference_step = b.step(
        "syntax-reference",
        "With -Dvscode-textmate: write test/syntax/'s tokens by vscode-textmate, in node",
    );
    const fetch_reference = b.option(
        bool,
        "vscode-textmate",
        "Fetch vscode-textmate and vscode-oniguruma, which syntax-reference runs",
    ) orelse false;
    if (!fetch_reference) {
        reference_step.dependOn(&b.addFail("syntax-reference fetches vscode-textmate with -Dvscode-textmate").step);
        return grammars;
    }
    const textmate = b.lazyDependency("vscode_textmate", .{}) orelse return grammars;
    const oniguruma = b.lazyDependency("vscode_oniguruma", .{}) orelse return grammars;
    const list = b.addRunArtifact(tool);
    list.addArg("list");
    for (packages) |p| list.addDirectoryArg(p);
    const node = b.addSystemCommand(&.{"node"});
    node.addFileArg(b.path("tools/syntax_reference.js"));
    node.addFileArg(textmate.path("release/main.js"));
    node.addDirectoryArg(oniguruma.path("release"));
    node.addFileArg(list.captureStdOut(.{ .basename = "grammars.txt" }));
    const tokens = node.addOutputDirectoryArg("tokens");
    const update_tokens = b.addUpdateSourceFiles();
    for (syntax_samples) |s| {
        node.addFileArg(b.path(b.fmt("test/syntax/{s}", .{s[0]})));
        node.addArg(s[1]);
        update_tokens.addCopyFileToSource(
            tokens.path(b, b.fmt("{s}.tokens", .{s[0]})),
            b.fmt("test/syntax/{s}.tokens", .{s[0]}),
        );
    }
    reference_step.dependOn(&update_tokens.step);
    return grammars;
}

/// The test of the simulation in the file `path`, built `optimize` on `modules`, which reads
/// `simulation_options`.
fn addSimulationTest(
    b: *std.Build,
    path: []const u8,
    optimize: std.lang.Optimize,
    sanitize_thread: ?bool,
    modules: Modules,
    simulation_options: *std.Build.Module,
) *std.Build.Step.Compile {
    return b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path(path),
            .target = modules.target,
            .optimize = optimize,
            .sanitize_thread = sanitize_thread,
            .imports = &.{
                .{ .name = "uim", .module = modules.uim },
                .{ .name = "gitdesk_machine", .module = modules.machine },
                .{ .name = "gitdesk_app", .module = modules.app },
                .{ .name = "gitdesk_build", .module = modules.build_name },
                .{ .name = "issuez", .module = modules.issuez },
                .{ .name = "gitdesk_issues", .module = modules.issues },
                .{ .name = "simulation_options", .module = simulation_options },
            },
        }),
    });
}
