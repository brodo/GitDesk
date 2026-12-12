//! trailmap: the website of a walking club, with branches that diverged from main, one that is
//! merged, one that is stale, and one whose merge into main conflicts.

const std = @import("std");
const main = @import("main.zig");
const Repo = main.Repo;
const Person = main.Person;

pub const sample: main.Sample = .{
    .name = "trailmap",
    .tasks = @embedFile("tasks/trailmap.md"),
    .build = build,
    .checks = .{
        .{ .label = "fix/about-typo is deleted, its commit still in main", .holds = typoBranchGone },
        .{ .label = "main holds the search box of feature/search", .holds = searchMerged },
        .{ .label = "experiment/old-layout is renamed archive/old-layout", .holds = layoutRenamed },
        .{ .label = "main holds dark mode, both colour schemes kept, the merge done", .holds = darkMerged },
        .{ .label = "release/1.1 holds the footer fix and nothing else of dark mode", .holds = footerPicked },
    },
};

const typo_subject = "Spell Wednesday right on the about page";
const search_subject = "Filter the walks as you type";
const layout_subject = "Try a two-column layout";
const tiles_subject = "Darken the map tiles at night";
const footer_subject = "Fix the footer's link to the contact page";
const october_subject = "Correct the date of the October walk";

fn build(r: *Repo) !void {
    _ = try r.git(&.{ "init", "--quiet" });
    try r.commitFiles(Person.mara, 0, "Start the club's website", &.{
        .{ .path = "README.md", .data = readme },
        .{ .path = "index.html", .data = index_first },
        .{ .path = "about.html", .data = about_typo },
        .{ .path = "css/style.css", .data = style_first },
    });
    _ = try r.git(&.{ "branch", "experiment/old-layout" });
    try r.commitFiles(Person.priya, 2 * 24 * 60, "List the walks of the autumn", &.{
        .{ .path = "walks.html", .data = walks_first },
        .{ .path = "data/walks.json", .data = walks_json },
    });
    for ([_][]const u8{ "release/1.1", "feature/dark-mode", "feature/search", "fix/about-typo" }) |branch| {
        _ = try r.git(&.{ "branch", branch });
    }

    _ = try r.git(&.{ "switch", "--quiet", "experiment/old-layout" });
    try r.commitFiles(Person.lukas, 60, layout_subject, &.{
        .{ .path = "css/style.css", .data = style_two_columns },
    });

    _ = try r.git(&.{ "switch", "--quiet", "release/1.1" });
    try r.commitFiles(Person.priya, 24 * 60, october_subject, &.{
        .{ .path = "data/walks.json", .data = walks_json_october },
    });

    _ = try r.git(&.{ "switch", "--quiet", "fix/about-typo" });
    try r.commitFiles(Person.tomas, 3 * 60, typo_subject, &.{
        .{ .path = "about.html", .data = about_fixed },
    });

    _ = try r.git(&.{ "switch", "--quiet", "feature/dark-mode" });
    try r.commitFiles(Person.aiko, 5 * 60, "Add a dark colour scheme", &.{
        .{ .path = "index.html", .data = index_dark },
        .{ .path = "css/style.css", .data = style_dark },
    });
    try r.commitFiles(Person.aiko, 40, footer_subject, &.{
        .{ .path = "index.html", .data = index_dark_footer },
    });
    try r.commitFiles(Person.aiko, 24 * 60, tiles_subject, &.{
        .{ .path = "css/style.css", .data = style_dark_tiles },
    });

    _ = try r.git(&.{ "switch", "--quiet", "feature/search" });
    try r.commitFiles(Person.lukas, 2 * 60, search_subject, &.{
        .{ .path = "walks.html", .data = walks_search },
        .{ .path = "js/search.js", .data = search_js },
        .{ .path = "css/search.css", .data = search_css },
    });

    _ = try r.git(&.{ "switch", "--quiet", "main" });
    try r.commitFiles(Person.mara, 3 * 60, "Use the club's new colours", &.{
        .{ .path = "css/style.css", .data = style_new_colours },
    });
    try r.as(Person.mara, 25);
    _ = try r.git(&.{ "merge", "--quiet", "--no-ff", "--no-edit", "fix/about-typo" });
}

fn typoBranchGone(r: *Repo) !bool {
    if (try r.commitOf("refs/heads/fix/about-typo") != null) return false;
    return try r.findCommit("main", typo_subject) != null;
}

fn searchMerged(r: *Repo) !bool {
    if (try r.findCommit("main", search_subject) == null) return false;
    return try r.fileAt("main", "js/search.js") != null;
}

fn layoutRenamed(r: *Repo) !bool {
    if (try r.commitOf("refs/heads/experiment/old-layout") != null) return false;
    _ = try r.commitOf("refs/heads/archive/old-layout") orelse return false;
    return std.mem.eql(u8, try r.subject("refs/heads/archive/old-layout"), layout_subject);
}

fn darkMerged(r: *Repo) !bool {
    if (try r.commitOf("MERGE_HEAD") != null) return false;
    if (try r.findCommit("main", tiles_subject) == null) return false;
    const style = try r.fileAt("main", "css/style.css") orelse return false;
    for ([_][]const u8{ "<<<<<<<", "=======", ">>>>>>>" }) |marker| {
        if (main.contains(style, marker)) return false;
    }
    return main.contains(style, "color-scheme: light dark;") and
        main.contains(style, "--accent: #2f6b4f;") and
        main.contains(style, "--background: #fbfaf6;") and
        main.contains(style, "@media (prefers-color-scheme: dark)") and
        main.contains(style, "--background: #121a16;");
}

fn footerPicked(r: *Repo) !bool {
    const release = "refs/heads/release/1.1";
    if (try r.findCommit(release, footer_subject) == null) return false;
    if (try r.findCommit(release, october_subject) == null) return false;
    if (try r.findCommit(release, "Add a dark colour scheme") != null) return false;
    if (main.contains(try r.fileAt(release, "css/style.css"), "prefers-color-scheme")) return false;
    return main.contains(try r.fileAt(release, "index.html"), "href=\"contact.html\"");
}

const readme =
    \\# Hillside Walkers website
    \\
    \\The website of the Hillside Walkers of Lindenau: who we are, where we walk, and how to
    \\join us. It is plain HTML and CSS, with no build step: open `index.html` in a browser.
    \\
    \\The walks are listed in `data/walks.json`; `walks.html` reads them.
    \\
;

const index_first =
    \\<!DOCTYPE html>
    \\<html lang="en">
    \\<head>
    \\  <meta charset="utf-8">
    \\  <title>Hillside Walkers of Lindenau</title>
    \\  <link rel="stylesheet" href="css/style.css">
    \\</head>
    \\<body>
    \\  <header>
    \\    <h1>Hillside Walkers</h1>
    \\    <nav><a href="index.html">Home</a> <a href="walks.html">Walks</a> <a href="about.html">About us</a></nav>
    \\  </header>
    \\  <main>
    \\    <p>We walk the hills around Lindenau every other Sunday, all year round. Walks are
    \\    between 8 and 20 kilometres, and everyone is welcome to join one before becoming a
    \\    member.</p>
    \\    <p>The next walk starts at the old railway station at 9:30.</p>
    \\  </main>
    \\  <footer>
    \\    <p>Hillside Walkers of Lindenau &middot; <a href="contakt.html">Contact</a></p>
    \\  </footer>
    \\</body>
    \\</html>
    \\
;

const index_dark =
    \\<!DOCTYPE html>
    \\<html lang="en">
    \\<head>
    \\  <meta charset="utf-8">
    \\  <meta name="color-scheme" content="light dark">
    \\  <title>Hillside Walkers of Lindenau</title>
    \\  <link rel="stylesheet" href="css/style.css">
    \\</head>
    \\<body>
    \\  <header>
    \\    <h1>Hillside Walkers</h1>
    \\    <nav><a href="index.html">Home</a> <a href="walks.html">Walks</a> <a href="about.html">About us</a></nav>
    \\  </header>
    \\  <main>
    \\    <p>We walk the hills around Lindenau every other Sunday, all year round. Walks are
    \\    between 8 and 20 kilometres, and everyone is welcome to join one before becoming a
    \\    member.</p>
    \\    <p>The next walk starts at the old railway station at 9:30.</p>
    \\  </main>
    \\  <footer>
    \\    <p>Hillside Walkers of Lindenau &middot; <a href="contakt.html">Contact</a></p>
    \\  </footer>
    \\</body>
    \\</html>
    \\
;

const index_dark_footer =
    \\<!DOCTYPE html>
    \\<html lang="en">
    \\<head>
    \\  <meta charset="utf-8">
    \\  <meta name="color-scheme" content="light dark">
    \\  <title>Hillside Walkers of Lindenau</title>
    \\  <link rel="stylesheet" href="css/style.css">
    \\</head>
    \\<body>
    \\  <header>
    \\    <h1>Hillside Walkers</h1>
    \\    <nav><a href="index.html">Home</a> <a href="walks.html">Walks</a> <a href="about.html">About us</a></nav>
    \\  </header>
    \\  <main>
    \\    <p>We walk the hills around Lindenau every other Sunday, all year round. Walks are
    \\    between 8 and 20 kilometres, and everyone is welcome to join one before becoming a
    \\    member.</p>
    \\    <p>The next walk starts at the old railway station at 9:30.</p>
    \\  </main>
    \\  <footer>
    \\    <p>Hillside Walkers of Lindenau &middot; <a href="contact.html">Contact</a></p>
    \\  </footer>
    \\</body>
    \\</html>
    \\
;

const about_typo =
    \\<!DOCTYPE html>
    \\<html lang="en">
    \\<head>
    \\  <meta charset="utf-8">
    \\  <title>About the Hillside Walkers</title>
    \\  <link rel="stylesheet" href="css/style.css">
    \\</head>
    \\<body>
    \\  <h1>About us</h1>
    \\  <p>The club was founded in 1987 by six friends who wanted company on their walks. Today
    \\  we are some sixty members, from students to grandparents.</p>
    \\  <p>We meet on the first Wendesday of the month at the Linden Inn to plan the walks.</p>
    \\  <p>Membership is 24 euros a year, and free for anyone under eighteen.</p>
    \\</body>
    \\</html>
    \\
;

const about_fixed =
    \\<!DOCTYPE html>
    \\<html lang="en">
    \\<head>
    \\  <meta charset="utf-8">
    \\  <title>About the Hillside Walkers</title>
    \\  <link rel="stylesheet" href="css/style.css">
    \\</head>
    \\<body>
    \\  <h1>About us</h1>
    \\  <p>The club was founded in 1987 by six friends who wanted company on their walks. Today
    \\  we are some sixty members, from students to grandparents.</p>
    \\  <p>We meet on the first Wednesday of the month at the Linden Inn to plan the walks.</p>
    \\  <p>Membership is 24 euros a year, and free for anyone under eighteen.</p>
    \\</body>
    \\</html>
    \\
;

const style_first =
    \\:root {
    \\  --background: #ffffff;
    \\  --text: #222222;
    \\  --accent: #1d5c8c;
    \\  --muted: #6b7280;
    \\}
    \\
    \\body {
    \\  margin: 0 auto;
    \\  max-width: 46rem;
    \\  padding: 1rem;
    \\  font-family: Georgia, serif;
    \\  line-height: 1.5;
    \\  background: var(--background);
    \\  color: var(--text);
    \\}
    \\
    \\a {
    \\  color: var(--accent);
    \\}
    \\
    \\nav a {
    \\  margin-right: 1rem;
    \\}
    \\
    \\footer {
    \\  margin-top: 3rem;
    \\  color: var(--muted);
    \\  font-size: 0.9rem;
    \\}
    \\
;

const style_two_columns =
    \\:root {
    \\  --background: #ffffff;
    \\  --text: #222222;
    \\  --accent: #1d5c8c;
    \\  --muted: #6b7280;
    \\}
    \\
    \\body {
    \\  display: grid;
    \\  grid-template-columns: 12rem 1fr;
    \\  gap: 2rem;
    \\  margin: 0 auto;
    \\  max-width: 60rem;
    \\  padding: 1rem;
    \\  font-family: Georgia, serif;
    \\  line-height: 1.5;
    \\  background: var(--background);
    \\  color: var(--text);
    \\}
    \\
    \\a {
    \\  color: var(--accent);
    \\}
    \\
    \\nav a {
    \\  display: block;
    \\  margin-bottom: 0.5rem;
    \\}
    \\
    \\footer {
    \\  grid-column: 1 / -1;
    \\  margin-top: 3rem;
    \\  color: var(--muted);
    \\  font-size: 0.9rem;
    \\}
    \\
;

const style_new_colours =
    \\:root {
    \\  --background: #fbfaf6;
    \\  --text: #222222;
    \\  --accent: #2f6b4f;
    \\  --muted: #6b7280;
    \\}
    \\
    \\body {
    \\  margin: 0 auto;
    \\  max-width: 46rem;
    \\  padding: 1rem;
    \\  font-family: Georgia, serif;
    \\  line-height: 1.5;
    \\  background: var(--background);
    \\  color: var(--text);
    \\}
    \\
    \\a {
    \\  color: var(--accent);
    \\}
    \\
    \\nav a {
    \\  margin-right: 1rem;
    \\}
    \\
    \\footer {
    \\  margin-top: 3rem;
    \\  color: var(--muted);
    \\  font-size: 0.9rem;
    \\}
    \\
;

const style_dark =
    \\:root {
    \\  color-scheme: light dark;
    \\  --background: #ffffff;
    \\  --text: #222222;
    \\  --accent: #1d5c8c;
    \\  --muted: #6b7280;
    \\}
    \\
    \\@media (prefers-color-scheme: dark) {
    \\  :root {
    \\    --background: #121a16;
    \\    --text: #e6e6e1;
    \\    --accent: #7fb89a;
    \\    --muted: #9ca3af;
    \\  }
    \\}
    \\
    \\body {
    \\  margin: 0 auto;
    \\  max-width: 46rem;
    \\  padding: 1rem;
    \\  font-family: Georgia, serif;
    \\  line-height: 1.5;
    \\  background: var(--background);
    \\  color: var(--text);
    \\}
    \\
    \\a {
    \\  color: var(--accent);
    \\}
    \\
    \\nav a {
    \\  margin-right: 1rem;
    \\}
    \\
    \\footer {
    \\  margin-top: 3rem;
    \\  color: var(--muted);
    \\  font-size: 0.9rem;
    \\}
    \\
;

const style_dark_tiles =
    \\:root {
    \\  color-scheme: light dark;
    \\  --background: #ffffff;
    \\  --text: #222222;
    \\  --accent: #1d5c8c;
    \\  --muted: #6b7280;
    \\}
    \\
    \\@media (prefers-color-scheme: dark) {
    \\  :root {
    \\    --background: #121a16;
    \\    --text: #e6e6e1;
    \\    --accent: #7fb89a;
    \\    --muted: #9ca3af;
    \\  }
    \\}
    \\
    \\body {
    \\  margin: 0 auto;
    \\  max-width: 46rem;
    \\  padding: 1rem;
    \\  font-family: Georgia, serif;
    \\  line-height: 1.5;
    \\  background: var(--background);
    \\  color: var(--text);
    \\}
    \\
    \\a {
    \\  color: var(--accent);
    \\}
    \\
    \\nav a {
    \\  margin-right: 1rem;
    \\}
    \\
    \\footer {
    \\  margin-top: 3rem;
    \\  color: var(--muted);
    \\  font-size: 0.9rem;
    \\}
    \\
    \\@media (prefers-color-scheme: dark) {
    \\  .map img {
    \\    filter: brightness(0.75) contrast(1.1);
    \\  }
    \\}
    \\
;

const walks_first =
    \\<!DOCTYPE html>
    \\<html lang="en">
    \\<head>
    \\  <meta charset="utf-8">
    \\  <title>Walks of the Hillside Walkers</title>
    \\  <link rel="stylesheet" href="css/style.css">
    \\</head>
    \\<body>
    \\  <h1>Walks this autumn</h1>
    \\  <ul id="walks"></ul>
    \\  <script>
    \\    fetch("data/walks.json")
    \\      .then((response) => response.json())
    \\      .then((walks) => {
    \\        const list = document.getElementById("walks");
    \\        for (const walk of walks) {
    \\          const item = document.createElement("li");
    \\          item.textContent = `${walk.date}: ${walk.name}, ${walk.km} km`;
    \\          list.append(item);
    \\        }
    \\      });
    \\  </script>
    \\</body>
    \\</html>
    \\
;

const walks_search =
    \\<!DOCTYPE html>
    \\<html lang="en">
    \\<head>
    \\  <meta charset="utf-8">
    \\  <title>Walks of the Hillside Walkers</title>
    \\  <link rel="stylesheet" href="css/style.css">
    \\  <link rel="stylesheet" href="css/search.css">
    \\</head>
    \\<body>
    \\  <h1>Walks this autumn</h1>
    \\  <input type="search" id="walk-filter" placeholder="Find a walk by name or place">
    \\  <ul id="walks"></ul>
    \\  <script>
    \\    fetch("data/walks.json")
    \\      .then((response) => response.json())
    \\      .then((walks) => {
    \\        const list = document.getElementById("walks");
    \\        for (const walk of walks) {
    \\          const item = document.createElement("li");
    \\          item.textContent = `${walk.date}: ${walk.name}, ${walk.km} km`;
    \\          list.append(item);
    \\        }
    \\      });
    \\  </script>
    \\  <script src="js/search.js"></script>
    \\</body>
    \\</html>
    \\
;

const search_js =
    \\// Hides the walks whose text doesn't hold what is typed in the search field.
    \\const filter = document.getElementById("walk-filter");
    \\
    \\filter.addEventListener("input", () => {
    \\  const words = filter.value.trim().toLowerCase();
    \\  for (const item of document.querySelectorAll("#walks li")) {
    \\    const text = item.textContent.toLowerCase();
    \\    item.hidden = words !== "" && !text.includes(words);
    \\  }
    \\});
    \\
;

const search_css =
    \\#walk-filter {
    \\  width: 100%;
    \\  padding: 0.4rem 0.6rem;
    \\  margin-bottom: 1rem;
    \\  font: inherit;
    \\  border: 1px solid var(--muted);
    \\  border-radius: 4px;
    \\}
    \\
;

const walks_json =
    \\[
    \\  { "date": "2026-09-13", "name": "Along the Mulde to Grimma", "km": 14 },
    \\  { "date": "2026-09-27", "name": "The quarry ponds", "km": 9 },
    \\  { "date": "2026-10-11", "name": "Colditz forest loop", "km": 18 },
    \\  { "date": "2026-10-25", "name": "Vineyards of the Saale", "km": 12 },
    \\  { "date": "2026-11-08", "name": "Lantern walk in the park", "km": 8 }
    \\]
    \\
;

const walks_json_october =
    \\[
    \\  { "date": "2026-09-13", "name": "Along the Mulde to Grimma", "km": 14 },
    \\  { "date": "2026-09-27", "name": "The quarry ponds", "km": 9 },
    \\  { "date": "2026-10-18", "name": "Colditz forest loop", "km": 18 },
    \\  { "date": "2026-10-25", "name": "Vineyards of the Saale", "km": 12 },
    \\  { "date": "2026-11-08", "name": "Lantern walk in the park", "km": 8 }
    \\]
    \\
;
