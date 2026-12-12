//! pantry: a small Python program with a few commits and changes that wait, staged, not staged
//! and new. Its tasks are of the changes and of a commit's message.

const std = @import("std");
const main = @import("main.zig");
const Repo = main.Repo;
const Person = main.Person;

pub const sample: main.Sample = .{
    .name = "pantry",
    .tasks = @embedFile("tasks/pantry.md"),
    .build = build,
    .checks = .{
        .{ .label = "the README's change is committed in a commit of its own", .holds = readmeAlone },
        .{ .label = "scratch.txt is gone and in no commit", .holds = scratchGone },
        .{ .label = "the fix to remove() is committed alone, the debug print is gone", .holds = fixAlone },
        .{ .label = "the JSON option and export.py are committed together, alone", .holds = jsonTogether },
        .{ .label = "the message 'Add quantitiy units' reads 'Add quantity units'", .holds = reworded },
    },
};

const units_subject = "Add quantity units";
const fix_line = "if item.quantity <= 0:";
const debug_line = "print(\"DEBUG";

fn build(r: *Repo) !void {
    _ = try r.git(&.{ "init", "--quiet" });
    try r.commitFiles(Person.mara, 0, "Start pantry, a list of what is in the kitchen", &.{
        .{ .path = ".gitignore", .data = gitignore },
        .{ .path = "README.md", .data = readme_first },
        .{ .path = "pyproject.toml", .data = pyproject },
        .{ .path = "pantry/__init__.py", .data = init_py },
        .{ .path = "pantry/store.py", .data = store_first },
    });
    try r.commitFiles(Person.mara, 95, "Add the command line", &.{
        .{ .path = "pantry/cli.py", .data = cli_first },
    });
    try r.commitFiles(Person.tomas, 26 * 60, "Test adding and taking items", &.{
        .{ .path = "tests/test_store.py", .data = test_store },
    });
    try r.commitFiles(Person.mara, 3 * 24 * 60, "Add quantitiy units", &.{
        .{ .path = "pantry/store.py", .data = store_units },
        .{ .path = "pantry/cli.py", .data = cli_units },
    });
    try r.commitFiles(Person.tomas, 2 * 24 * 60 + 130, "Warn about what expires within a week", &.{
        .{ .path = "pantry/store.py", .data = store_expiring },
        .{ .path = "pantry/cli.py", .data = cli_expiring },
    });

    // What waits: the option --json staged, its module new, the README and the store changed.
    try r.write("pantry/cli.py", cli_json);
    _ = try r.git(&.{ "add", "pantry/cli.py" });
    try r.write("pantry/export.py", export_py);
    try r.write("README.md", readme_usage);
    try r.write("pantry/store.py", store_working);
    try r.write("scratch.txt", scratch);
}

fn readmeAlone(r: *Repo) !bool {
    for (try r.commits("HEAD")) |commit| {
        if (!try r.changedOnly(commit, &.{"README.md"})) continue;
        if (main.contains(try r.fileAt(commit, "README.md"), "## Usage")) return true;
    }
    return false;
}

fn scratchGone(r: *Repo) !bool {
    if (try r.read("scratch.txt") != null) return false;
    const touched = try r.git(&.{ "log", "--all", "--format=%H", "--", "scratch.txt" });
    return touched.len == 0;
}

fn fixAlone(r: *Repo) !bool {
    if (main.contains(try r.read("pantry/store.py"), debug_line)) return false;
    for (try r.commits("HEAD")) |commit| {
        if (!try r.changedOnly(commit, &.{"pantry/store.py"})) continue;
        const store = try r.fileAt(commit, "pantry/store.py");
        if (main.contains(store, fix_line) and !main.contains(store, debug_line)) return true;
    }
    return false;
}

fn jsonTogether(r: *Repo) !bool {
    for (try r.commits("HEAD")) |commit| {
        if (!try r.changedOnly(commit, &.{ "pantry/cli.py", "pantry/export.py" })) continue;
        if (main.contains(try r.fileAt(commit, "pantry/cli.py"), "--json")) return true;
    }
    return false;
}

fn reworded(r: *Repo) !bool {
    const log = try r.git(&.{ "log", "--format=%s", "HEAD" });
    if (std.mem.indexOf(u8, log, "quantitiy") != null) return false;
    const units = try r.findCommit("HEAD", units_subject) orelse return false;
    const expiring = try r.findCommit("HEAD", "Warn about what expires within a week") orelse return false;
    return try r.changedOnly(units, &.{ "pantry/store.py", "pantry/cli.py" }) and
        try r.isAncestor(units, expiring) and
        main.contains(try r.fileAt(units, "pantry/store.py"), "UNITS = ");
}

const gitignore =
    \\__pycache__/
    \\*.pyc
    \\.venv/
    \\dist/
    \\.pytest_cache/
    \\
;

const pyproject =
    \\[project]
    \\name = "pantry"
    \\version = "0.3.0"
    \\description = "Keep track of what is in the kitchen"
    \\requires-python = ">=3.10"
    \\
    \\[project.scripts]
    \\pantry = "pantry.cli:main"
    \\
    \\[build-system]
    \\requires = ["setuptools>=68"]
    \\build-backend = "setuptools.build_meta"
    \\
;

const init_py =
    \\"""pantry: keep track of what is in the kitchen."""
    \\
    \\__version__ = "0.3.0"
    \\
;

const readme_first =
    \\# pantry
    \\
    \\A small command line program that keeps a list of what is in the kitchem: what there is,
    \\how much of it, and what has to be eaten soon.
    \\
    \\## Install
    \\
    \\    pip install -e .
    \\
    \\The list is kept in `~/.local/share/pantry/items.json`.
    \\
;

const readme_usage =
    \\# pantry
    \\
    \\A small command line program that keeps a list of what is in the kitchen: what there is,
    \\how much of it, and what has to be eaten soon.
    \\
    \\## Install
    \\
    \\    pip install -e .
    \\
    \\The list is kept in `~/.local/share/pantry/items.json`.
    \\
    \\## Usage
    \\
    \\    pantry add rice 2 --unit kg
    \\    pantry add yoghurt 4 --expires 2026-09-20
    \\    pantry take rice 0.5
    \\    pantry list
    \\    pantry expiring
    \\
    \\`expiring` lists what expires within the next seven days, the soonest first.
    \\
;

const scratch =
    \\things to look at
    \\- barcode scanner? phone camera -> name
    \\- shopping list from what runs low
    \\- ask Tomás about the units for spices (tsp?)
    \\- weekly reminder mail
    \\
;

const store_first =
    \\"""The pantry's items, kept in a JSON file in the user's data folder."""
    \\
    \\import json
    \\from dataclasses import asdict, dataclass
    \\from pathlib import Path
    \\
    \\DEFAULT_PATH = Path.home() / ".local" / "share" / "pantry" / "items.json"
    \\
    \\
    \\@dataclass
    \\class Item:
    \\    name: str
    \\    quantity: float
    \\
    \\
    \\class Pantry:
    \\    def __init__(self, path: Path = DEFAULT_PATH):
    \\        self.path = path
    \\        self.items: dict[str, Item] = {}
    \\
    \\    def load(self) -> None:
    \\        if not self.path.exists():
    \\            return
    \\        for entry in json.loads(self.path.read_text()):
    \\            item = Item(**entry)
    \\            self.items[item.name] = item
    \\
    \\    def save(self) -> None:
    \\        self.path.parent.mkdir(parents=True, exist_ok=True)
    \\        raw = [asdict(item) for item in self.items.values()]
    \\        self.path.write_text(json.dumps(raw, indent=2))
    \\
    \\    def add(self, name: str, quantity: float) -> Item:
    \\        item = self.items.get(name)
    \\        if item is None:
    \\            item = Item(name, quantity)
    \\            self.items[name] = item
    \\        else:
    \\            item.quantity += quantity
    \\        return item
    \\
    \\    def remove(self, name: str, quantity: float) -> None:
    \\        item = self.items[name]
    \\        item.quantity -= quantity
    \\        if item.quantity == 0:
    \\            del self.items[name]
    \\
;

const store_units =
    \\"""The pantry's items, kept in a JSON file in the user's data folder."""
    \\
    \\import json
    \\from dataclasses import asdict, dataclass
    \\from pathlib import Path
    \\
    \\DEFAULT_PATH = Path.home() / ".local" / "share" / "pantry" / "items.json"
    \\
    \\UNITS = ("pcs", "g", "kg", "ml", "l")
    \\
    \\
    \\@dataclass
    \\class Item:
    \\    name: str
    \\    quantity: float
    \\    unit: str = "pcs"
    \\
    \\
    \\class Pantry:
    \\    def __init__(self, path: Path = DEFAULT_PATH):
    \\        self.path = path
    \\        self.items: dict[str, Item] = {}
    \\
    \\    def load(self) -> None:
    \\        if not self.path.exists():
    \\            return
    \\        for entry in json.loads(self.path.read_text()):
    \\            item = Item(**entry)
    \\            self.items[item.name] = item
    \\
    \\    def save(self) -> None:
    \\        self.path.parent.mkdir(parents=True, exist_ok=True)
    \\        raw = [asdict(item) for item in self.items.values()]
    \\        self.path.write_text(json.dumps(raw, indent=2))
    \\
    \\    def add(self, name: str, quantity: float, unit: str = "pcs") -> Item:
    \\        if unit not in UNITS:
    \\            raise ValueError(f"unknown unit {unit!r}, expected one of {', '.join(UNITS)}")
    \\        item = self.items.get(name)
    \\        if item is None:
    \\            item = Item(name, quantity, unit)
    \\            self.items[name] = item
    \\        else:
    \\            item.quantity += quantity
    \\        return item
    \\
    \\    def remove(self, name: str, quantity: float) -> None:
    \\        item = self.items[name]
    \\        item.quantity -= quantity
    \\        if item.quantity == 0:
    \\            del self.items[name]
    \\
;

const store_expiring =
    \\"""The pantry's items, kept in a JSON file in the user's data folder."""
    \\
    \\import json
    \\from dataclasses import asdict, dataclass
    \\from datetime import date, timedelta
    \\from pathlib import Path
    \\
    \\DEFAULT_PATH = Path.home() / ".local" / "share" / "pantry" / "items.json"
    \\
    \\UNITS = ("pcs", "g", "kg", "ml", "l")
    \\
    \\
    \\@dataclass
    \\class Item:
    \\    name: str
    \\    quantity: float
    \\    unit: str = "pcs"
    \\    expires: date | None = None
    \\
    \\
    \\class Pantry:
    \\    def __init__(self, path: Path = DEFAULT_PATH):
    \\        self.path = path
    \\        self.items: dict[str, Item] = {}
    \\
    \\    def load(self) -> None:
    \\        if not self.path.exists():
    \\            return
    \\        raw = json.loads(self.path.read_text())
    \\        for entry in raw:
    \\            expires = entry.get("expires")
    \\            entry["expires"] = date.fromisoformat(expires) if expires else None
    \\            item = Item(**entry)
    \\            self.items[item.name] = item
    \\
    \\    def save(self) -> None:
    \\        self.path.parent.mkdir(parents=True, exist_ok=True)
    \\        raw = []
    \\        for item in self.items.values():
    \\            entry = asdict(item)
    \\            entry["expires"] = item.expires.isoformat() if item.expires else None
    \\            raw.append(entry)
    \\        self.path.write_text(json.dumps(raw, indent=2))
    \\
    \\    def add(self, name: str, quantity: float, unit: str = "pcs", expires: date | None = None) -> Item:
    \\        if unit not in UNITS:
    \\            raise ValueError(f"unknown unit {unit!r}, expected one of {', '.join(UNITS)}")
    \\        item = self.items.get(name)
    \\        if item is None:
    \\            item = Item(name, quantity, unit, expires)
    \\            self.items[name] = item
    \\        else:
    \\            item.quantity += quantity
    \\            if expires and (item.expires is None or expires < item.expires):
    \\                item.expires = expires
    \\        return item
    \\
    \\    def remove(self, name: str, quantity: float) -> None:
    \\        item = self.items[name]
    \\        item.quantity -= quantity
    \\        if item.quantity == 0:
    \\            del self.items[name]
    \\
    \\    def expiring(self, within: timedelta = timedelta(days=7), today: date | None = None) -> list[Item]:
    \\        today = today or date.today()
    \\        soon = [i for i in self.items.values() if i.expires and i.expires - today <= within]
    \\        return sorted(soon, key=lambda i: i.expires)
    \\
;

const store_working =
    \\"""The pantry's items, kept in a JSON file in the user's data folder."""
    \\
    \\import json
    \\from dataclasses import asdict, dataclass
    \\from datetime import date, timedelta
    \\from pathlib import Path
    \\
    \\DEFAULT_PATH = Path.home() / ".local" / "share" / "pantry" / "items.json"
    \\
    \\UNITS = ("pcs", "g", "kg", "ml", "l")
    \\
    \\
    \\@dataclass
    \\class Item:
    \\    name: str
    \\    quantity: float
    \\    unit: str = "pcs"
    \\    expires: date | None = None
    \\
    \\
    \\class Pantry:
    \\    def __init__(self, path: Path = DEFAULT_PATH):
    \\        self.path = path
    \\        self.items: dict[str, Item] = {}
    \\
    \\    def load(self) -> None:
    \\        if not self.path.exists():
    \\            return
    \\        raw = json.loads(self.path.read_text())
    \\        print("DEBUG raw items:", raw)
    \\        for entry in raw:
    \\            expires = entry.get("expires")
    \\            entry["expires"] = date.fromisoformat(expires) if expires else None
    \\            item = Item(**entry)
    \\            self.items[item.name] = item
    \\
    \\    def save(self) -> None:
    \\        self.path.parent.mkdir(parents=True, exist_ok=True)
    \\        raw = []
    \\        for item in self.items.values():
    \\            entry = asdict(item)
    \\            entry["expires"] = item.expires.isoformat() if item.expires else None
    \\            raw.append(entry)
    \\        self.path.write_text(json.dumps(raw, indent=2))
    \\
    \\    def add(self, name: str, quantity: float, unit: str = "pcs", expires: date | None = None) -> Item:
    \\        if unit not in UNITS:
    \\            raise ValueError(f"unknown unit {unit!r}, expected one of {', '.join(UNITS)}")
    \\        item = self.items.get(name)
    \\        if item is None:
    \\            item = Item(name, quantity, unit, expires)
    \\            self.items[name] = item
    \\        else:
    \\            item.quantity += quantity
    \\            if expires and (item.expires is None or expires < item.expires):
    \\                item.expires = expires
    \\        return item
    \\
    \\    def remove(self, name: str, quantity: float) -> None:
    \\        item = self.items.get(name)
    \\        if item is None:
    \\            raise KeyError(f"there is no {name} in the pantry")
    \\        item.quantity -= quantity
    \\        if item.quantity <= 0:
    \\            del self.items[name]
    \\
    \\    def expiring(self, within: timedelta = timedelta(days=7), today: date | None = None) -> list[Item]:
    \\        today = today or date.today()
    \\        soon = [i for i in self.items.values() if i.expires and i.expires - today <= within]
    \\        return sorted(soon, key=lambda i: i.expires)
    \\
;

const test_store =
    \\from pantry.store import Pantry
    \\
    \\
    \\def test_add_twice_adds_up(tmp_path):
    \\    pantry = Pantry(tmp_path / "items.json")
    \\    pantry.add("rice", 1)
    \\    pantry.add("rice", 0.5)
    \\    assert pantry.items["rice"].quantity == 1.5
    \\
    \\
    \\def test_taking_all_removes_the_item(tmp_path):
    \\    pantry = Pantry(tmp_path / "items.json")
    \\    pantry.add("eggs", 6)
    \\    pantry.remove("eggs", 6)
    \\    assert "eggs" not in pantry.items
    \\
    \\
    \\def test_saved_items_load_again(tmp_path):
    \\    path = tmp_path / "items.json"
    \\    pantry = Pantry(path)
    \\    pantry.add("flour", 2)
    \\    pantry.save()
    \\    again = Pantry(path)
    \\    again.load()
    \\    assert again.items["flour"].quantity == 2
    \\
;

const cli_first =
    \\"""pantry: keep track of what is in the kitchen."""
    \\
    \\import argparse
    \\import sys
    \\
    \\from pantry.store import Pantry
    \\
    \\
    \\def main(argv: list[str] | None = None) -> int:
    \\    parser = argparse.ArgumentParser(prog="pantry", description=__doc__)
    \\    commands = parser.add_subparsers(dest="command", required=True)
    \\
    \\    add = commands.add_parser("add", help="put something in the pantry")
    \\    add.add_argument("name")
    \\    add.add_argument("quantity", type=float)
    \\
    \\    take = commands.add_parser("take", help="take something out of the pantry")
    \\    take.add_argument("name")
    \\    take.add_argument("quantity", type=float)
    \\
    \\    commands.add_parser("list", help="list what is in the pantry")
    \\
    \\    args = parser.parse_args(argv)
    \\    pantry = Pantry()
    \\    pantry.load()
    \\
    \\    if args.command == "add":
    \\        pantry.add(args.name, args.quantity)
    \\    elif args.command == "take":
    \\        pantry.remove(args.name, args.quantity)
    \\    elif args.command == "list":
    \\        for item in sorted(pantry.items.values(), key=lambda i: i.name):
    \\            print(f"{item.name:<20} {item.quantity:g}")
    \\        return 0
    \\
    \\    pantry.save()
    \\    return 0
    \\
    \\
    \\if __name__ == "__main__":
    \\    sys.exit(main())
    \\
;

const cli_units =
    \\"""pantry: keep track of what is in the kitchen."""
    \\
    \\import argparse
    \\import sys
    \\
    \\from pantry.store import UNITS, Pantry
    \\
    \\
    \\def main(argv: list[str] | None = None) -> int:
    \\    parser = argparse.ArgumentParser(prog="pantry", description=__doc__)
    \\    commands = parser.add_subparsers(dest="command", required=True)
    \\
    \\    add = commands.add_parser("add", help="put something in the pantry")
    \\    add.add_argument("name")
    \\    add.add_argument("quantity", type=float)
    \\    add.add_argument("--unit", choices=UNITS, default="pcs")
    \\
    \\    take = commands.add_parser("take", help="take something out of the pantry")
    \\    take.add_argument("name")
    \\    take.add_argument("quantity", type=float)
    \\
    \\    commands.add_parser("list", help="list what is in the pantry")
    \\
    \\    args = parser.parse_args(argv)
    \\    pantry = Pantry()
    \\    pantry.load()
    \\
    \\    if args.command == "add":
    \\        pantry.add(args.name, args.quantity, args.unit)
    \\    elif args.command == "take":
    \\        pantry.remove(args.name, args.quantity)
    \\    elif args.command == "list":
    \\        for item in sorted(pantry.items.values(), key=lambda i: i.name):
    \\            print(f"{item.name:<20} {item.quantity:g} {item.unit}")
    \\        return 0
    \\
    \\    pantry.save()
    \\    return 0
    \\
    \\
    \\if __name__ == "__main__":
    \\    sys.exit(main())
    \\
;

const cli_expiring =
    \\"""pantry: keep track of what is in the kitchen."""
    \\
    \\import argparse
    \\import sys
    \\from datetime import date
    \\
    \\from pantry.store import UNITS, Pantry
    \\
    \\
    \\def main(argv: list[str] | None = None) -> int:
    \\    parser = argparse.ArgumentParser(prog="pantry", description=__doc__)
    \\    commands = parser.add_subparsers(dest="command", required=True)
    \\
    \\    add = commands.add_parser("add", help="put something in the pantry")
    \\    add.add_argument("name")
    \\    add.add_argument("quantity", type=float)
    \\    add.add_argument("--unit", choices=UNITS, default="pcs")
    \\    add.add_argument("--expires", type=date.fromisoformat, help="the best-before date, YYYY-MM-DD")
    \\
    \\    take = commands.add_parser("take", help="take something out of the pantry")
    \\    take.add_argument("name")
    \\    take.add_argument("quantity", type=float)
    \\
    \\    commands.add_parser("list", help="list what is in the pantry")
    \\    commands.add_parser("expiring", help="list what expires within a week")
    \\
    \\    args = parser.parse_args(argv)
    \\    pantry = Pantry()
    \\    pantry.load()
    \\
    \\    if args.command == "add":
    \\        pantry.add(args.name, args.quantity, args.unit, args.expires)
    \\    elif args.command == "take":
    \\        pantry.remove(args.name, args.quantity)
    \\    elif args.command == "list":
    \\        for item in sorted(pantry.items.values(), key=lambda i: i.name):
    \\            print(f"{item.name:<20} {item.quantity:g} {item.unit}")
    \\        return 0
    \\    elif args.command == "expiring":
    \\        for item in pantry.expiring():
    \\            print(f"{item.expires}  {item.name}")
    \\        return 0
    \\
    \\    pantry.save()
    \\    return 0
    \\
    \\
    \\if __name__ == "__main__":
    \\    sys.exit(main())
    \\
;

const cli_json =
    \\"""pantry: keep track of what is in the kitchen."""
    \\
    \\import argparse
    \\import sys
    \\from datetime import date
    \\
    \\from pantry.export import to_json
    \\from pantry.store import UNITS, Pantry
    \\
    \\
    \\def main(argv: list[str] | None = None) -> int:
    \\    parser = argparse.ArgumentParser(prog="pantry", description=__doc__)
    \\    commands = parser.add_subparsers(dest="command", required=True)
    \\
    \\    add = commands.add_parser("add", help="put something in the pantry")
    \\    add.add_argument("name")
    \\    add.add_argument("quantity", type=float)
    \\    add.add_argument("--unit", choices=UNITS, default="pcs")
    \\    add.add_argument("--expires", type=date.fromisoformat, help="the best-before date, YYYY-MM-DD")
    \\
    \\    take = commands.add_parser("take", help="take something out of the pantry")
    \\    take.add_argument("name")
    \\    take.add_argument("quantity", type=float)
    \\
    \\    listing = commands.add_parser("list", help="list what is in the pantry")
    \\    listing.add_argument("--json", action="store_true", help="print the list as JSON")
    \\    commands.add_parser("expiring", help="list what expires within a week")
    \\
    \\    args = parser.parse_args(argv)
    \\    pantry = Pantry()
    \\    pantry.load()
    \\
    \\    if args.command == "add":
    \\        pantry.add(args.name, args.quantity, args.unit, args.expires)
    \\    elif args.command == "take":
    \\        pantry.remove(args.name, args.quantity)
    \\    elif args.command == "list":
    \\        items = sorted(pantry.items.values(), key=lambda i: i.name)
    \\        if args.json:
    \\            print(to_json(items))
    \\            return 0
    \\        for item in items:
    \\            print(f"{item.name:<20} {item.quantity:g} {item.unit}")
    \\        return 0
    \\    elif args.command == "expiring":
    \\        for item in pantry.expiring():
    \\            print(f"{item.expires}  {item.name}")
    \\        return 0
    \\
    \\    pantry.save()
    \\    return 0
    \\
    \\
    \\if __name__ == "__main__":
    \\    sys.exit(main())
    \\
;

const export_py =
    \\"""The pantry's items written for other programs."""
    \\
    \\import json
    \\from collections.abc import Iterable
    \\
    \\from pantry.store import Item
    \\
    \\
    \\def to_json(items: Iterable[Item]) -> str:
    \\    return json.dumps(
    \\        [
    \\            {
    \\                "name": item.name,
    \\                "quantity": item.quantity,
    \\                "unit": item.unit,
    \\                "expires": item.expires.isoformat() if item.expires else None,
    \\            }
    \\            for item in items
    \\        ],
    \\        indent=2,
    \\    )
    \\
;
