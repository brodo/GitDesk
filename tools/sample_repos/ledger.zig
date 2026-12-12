//! ledger: a Go library for invoices, with a remote, a bare repository at `server/ledger.git`
//! beside it, that its main is behind of and ahead of, a branch of the remote it doesn't follow
//! yet, and a branch it hasn't pushed.

const std = @import("std");
const main = @import("main.zig");
const Repo = main.Repo;
const Person = main.Person;

pub const sample: main.Sample = .{
    .name = "ledger",
    .tasks = @embedFile("tasks/ledger.md"),
    .build = build,
    .checks = .{
        .{ .label = "the server has feature/pdf-export", .holds = pdfPushed },
        .{ .label = "a branch feature/vat-rates here follows the server's", .holds = vatTracked },
        .{ .label = "main here and on the server are the same and hold both sides' work", .holds = mainSynced },
        .{ .label = "the remote is called upstream, and no remote origin", .holds = remoteRenamed },
        .{ .label = "the server's main undoes 'Drop the invoice footer' on top of it", .holds = footerReverted },
    },
};

const server = "server/ledger.git";
const pdf_subject = "Render invoices as PDF";
const vat_subject = "Add the reduced VAT rate for books";
const rounding_subject = "Round totals to cents";
const docs_subject = "Document the rounding rules";
const footer_subject = "Drop the invoice footer";
const footer_text = "Thank you for your business.";

fn build(r: *Repo) !void {
    const bare = try r.under(server);
    try r.deleteUnder(server);
    _ = try r.git(&.{ "init", "--quiet", "--bare", bare });
    _ = try r.git(&.{ "init", "--quiet" });
    try r.commitFiles(Person.lukas, 0, "Start ledger, a library for invoices", &.{
        .{ .path = "go.mod", .data = go_mod },
        .{ .path = "README.md", .data = readme_first },
        .{ .path = "invoice.go", .data = comptime go(invoice_first) },
    });
    try r.commitFiles(Person.priya, 4 * 60, "Add VAT to the invoice's total", &.{
        .{ .path = "tax.go", .data = comptime go(tax_first) },
    });
    try r.commitFiles(Person.lukas, 24 * 60, "Print an invoice as text", &.{
        .{ .path = "render.go", .data = comptime go(render_footer) },
    });
    try r.commitFiles(Person.tomas, 2 * 24 * 60, footer_subject, &.{
        .{ .path = "render.go", .data = comptime go(render_plain) },
    });
    try r.commitFiles(Person.priya, 3 * 60, "Test the totals", &.{
        .{ .path = "invoice_test.go", .data = comptime go(invoice_test) },
    });
    _ = try r.git(&.{ "remote", "add", "origin", bare });
    _ = try r.git(&.{ "push", "--quiet", "--set-upstream", "origin", "main" });

    // A colleague pushes to main and to a branch of their own.
    const colleague_path = try r.under(".build-home/colleague");
    _ = try r.git(&.{ "clone", "--quiet", bare, colleague_path });
    var colleague = try r.other(".build-home/colleague");
    colleague.clock = r.clock;
    try colleague.commitFiles(Person.aiko, 24 * 60, "Read the currency from the customer", &.{
        .{ .path = "invoice.go", .data = comptime go(invoice_currency) },
    });
    try colleague.commitFiles(Person.aiko, 50, docs_subject, &.{
        .{ .path = "README.md", .data = readme_rounding },
    });
    _ = try colleague.git(&.{ "push", "--quiet", "origin", "main" });
    _ = try colleague.git(&.{ "switch", "--quiet", "--create", "feature/vat-rates" });
    try colleague.commitFiles(Person.priya, 3 * 60, vat_subject, &.{
        .{ .path = "tax.go", .data = comptime go(tax_books) },
    });
    _ = try colleague.git(&.{ "push", "--quiet", "origin", "feature/vat-rates" });
    r.clock = colleague.clock;

    // Here: a commit on main not pushed, and a branch never pushed.
    try r.commitFiles(Person.lukas, 2 * 60, rounding_subject, &.{
        .{ .path = "money.go", .data = comptime go(money_go) },
        .{ .path = "tax.go", .data = comptime go(tax_rounded) },
    });
    _ = try r.git(&.{ "switch", "--quiet", "--create", "feature/pdf-export", "HEAD~1" });
    try r.commitFiles(Person.lukas, 5 * 60, pdf_subject, &.{
        .{ .path = "pdf.go", .data = comptime go(pdf_go) },
    });
    _ = try r.git(&.{ "switch", "--quiet", "main" });
    _ = try r.git(&.{ "fetch", "--quiet", "origin" });
}

fn pdfPushed(r: *Repo) !bool {
    var bare = try r.other(server);
    return try bare.findCommit("refs/heads/feature/pdf-export", pdf_subject) != null;
}

fn vatTracked(r: *Repo) !bool {
    const branch = "refs/heads/feature/vat-rates";
    if (try r.findCommit(branch, vat_subject) == null) return false;
    const merge = try r.tryGit(&.{ "config", "branch.feature/vat-rates.merge" }) orelse return false;
    if (!std.mem.eql(u8, merge, branch)) return false;
    const remote = try r.tryGit(&.{ "config", "branch.feature/vat-rates.remote" }) orelse return false;
    const url = try r.tryGit(&.{ "remote", "get-url", remote }) orelse return false;
    return std.mem.eql(u8, url, try r.under(server));
}

fn mainSynced(r: *Repo) !bool {
    var bare = try r.other(server);
    const here = try r.commitOf("refs/heads/main") orelse return false;
    const there = try bare.commitOf("refs/heads/main") orelse return false;
    if (!std.mem.eql(u8, here, there)) return false;
    return try bare.findCommit("main", rounding_subject) != null and
        try bare.findCommit("main", docs_subject) != null;
}

fn remoteRenamed(r: *Repo) !bool {
    if (try r.tryGit(&.{ "remote", "get-url", "origin" }) != null) return false;
    const url = try r.tryGit(&.{ "remote", "get-url", "upstream" }) orelse return false;
    return std.mem.eql(u8, url, try r.under(server));
}

fn footerReverted(r: *Repo) !bool {
    var bare = try r.other(server);
    if (try bare.findCommit("main", footer_subject) == null) return false;
    return main.contains(try bare.fileAt("main", "render.go"), footer_text);
}

/// Go's source as gofmt writes it: each indent of four spaces at the start of a line a tab, as
/// a literal here can't hold tabs.
fn go(comptime text: []const u8) []const u8 {
    @setEvalBranchQuota(200_000);
    var out: []const u8 = "";
    var lines = std.mem.splitScalar(u8, text, '\n');
    var first = true;
    while (lines.next()) |line| {
        var rest = line;
        var indent: []const u8 = "";
        while (std.mem.startsWith(u8, rest, "    ")) {
            rest = rest[4..];
            indent = indent ++ "\t";
        }
        out = out ++ (if (first) "" else "\n") ++ indent ++ rest;
        first = false;
    }
    const final = out[0..out.len].*;
    return &final;
}

const go_mod =
    \\module example.org/ledger
    \\
    \\go 1.22
    \\
;

const readme_first =
    \\# ledger
    \\
    \\A small Go library that makes invoices: lines of goods or work, their VAT, and the total,
    \\printed as text or PDF.
    \\
    \\    inv := ledger.NewInvoice("2026-0042", customer)
    \\    inv.Add("Website maintenance, September", 1, 480_00)
    \\    fmt.Println(inv.Text())
    \\
    \\Amounts are integers of cents, so that no rounding happens on the way.
    \\
;

const readme_rounding =
    \\# ledger
    \\
    \\A small Go library that makes invoices: lines of goods or work, their VAT, and the total,
    \\printed as text or PDF.
    \\
    \\    inv := ledger.NewInvoice("2026-0042", customer)
    \\    inv.Add("Website maintenance, September", 1, 480_00)
    \\    fmt.Println(inv.Text())
    \\
    \\Amounts are integers of cents, so that no rounding happens on the way.
    \\
    \\## Rounding
    \\
    \\VAT is worked out per line and rounded half away from zero to whole cents, as the tax
    \\office asks. The total is the sum of the rounded lines, never rounded again.
    \\
;

const invoice_first =
    \\package ledger
    \\
    \\// Customer is who an invoice is made out to.
    \\type Customer struct {
    \\Name    string
    \\Address string
    \\}
    \\
    \\// Line is one item of an invoice: what was sold, how many, and the price of one, in cents.
    \\type Line struct {
    \\Description string
    \\Quantity    int
    \\UnitPrice   int64
    \\}
    \\
    \\// Invoice is a numbered list of lines for one customer.
    \\type Invoice struct {
    \\Number   string
    \\Customer Customer
    \\Lines    []Line
    \\}
    \\
    \\func NewInvoice(number string, customer Customer) *Invoice {
    \\return &Invoice{Number: number, Customer: customer}
    \\}
    \\
    \\func (inv *Invoice) Add(description string, quantity int, unitPrice int64) {
    \\inv.Lines = append(inv.Lines, Line{description, quantity, unitPrice})
    \\}
    \\
    \\// Net is the sum of the lines before VAT.
    \\func (inv *Invoice) Net() int64 {
    \\var sum int64
    \\for _, line := range inv.Lines {
    \\sum += int64(line.Quantity) * line.UnitPrice
    \\}
    \\return sum
    \\}
    \\
;

const invoice_currency =
    \\package ledger
    \\
    \\// Customer is who an invoice is made out to.
    \\type Customer struct {
    \\Name     string
    \\Address  string
    \\Currency string // ISO 4217, such as "EUR"; empty means euros
    \\}
    \\
    \\// Line is one item of an invoice: what was sold, how many, and the price of one, in cents.
    \\type Line struct {
    \\Description string
    \\Quantity    int
    \\UnitPrice   int64
    \\}
    \\
    \\// Invoice is a numbered list of lines for one customer.
    \\type Invoice struct {
    \\Number   string
    \\Customer Customer
    \\Lines    []Line
    \\}
    \\
    \\func NewInvoice(number string, customer Customer) *Invoice {
    \\return &Invoice{Number: number, Customer: customer}
    \\}
    \\
    \\func (inv *Invoice) Add(description string, quantity int, unitPrice int64) {
    \\inv.Lines = append(inv.Lines, Line{description, quantity, unitPrice})
    \\}
    \\
    \\// Currency is the customer's currency, euros where none is set.
    \\func (inv *Invoice) Currency() string {
    \\if inv.Customer.Currency == "" {
    \\return "EUR"
    \\}
    \\return inv.Customer.Currency
    \\}
    \\
    \\// Net is the sum of the lines before VAT.
    \\func (inv *Invoice) Net() int64 {
    \\var sum int64
    \\for _, line := range inv.Lines {
    \\sum += int64(line.Quantity) * line.UnitPrice
    \\}
    \\return sum
    \\}
    \\
;

const tax_first =
    \\package ledger
    \\
    \\// StandardRate is the VAT rate, in percent, of most goods and services.
    \\const StandardRate = 19
    \\
    \\// VAT is the tax on the invoice's net amount, in cents.
    \\func (inv *Invoice) VAT() int64 {
    \\return inv.Net() * StandardRate / 100
    \\}
    \\
    \\// Total is what the customer pays.
    \\func (inv *Invoice) Total() int64 {
    \\return inv.Net() + inv.VAT()
    \\}
    \\
;

const tax_books =
    \\package ledger
    \\
    \\// StandardRate is the VAT rate, in percent, of most goods and services.
    \\const StandardRate = 19
    \\
    \\// ReducedRate is the VAT rate, in percent, of books, food and public transport.
    \\const ReducedRate = 7
    \\
    \\// VAT is the tax on the invoice's net amount, in cents.
    \\func (inv *Invoice) VAT() int64 {
    \\return inv.Net() * StandardRate / 100
    \\}
    \\
    \\// Total is what the customer pays.
    \\func (inv *Invoice) Total() int64 {
    \\return inv.Net() + inv.VAT()
    \\}
    \\
;

const tax_rounded =
    \\package ledger
    \\
    \\// StandardRate is the VAT rate, in percent, of most goods and services.
    \\const StandardRate = 19
    \\
    \\// VAT is the tax on the invoice's net amount, in cents, rounded half away from zero.
    \\func (inv *Invoice) VAT() int64 {
    \\return roundDiv(inv.Net()*StandardRate, 100)
    \\}
    \\
    \\// Total is what the customer pays.
    \\func (inv *Invoice) Total() int64 {
    \\return inv.Net() + inv.VAT()
    \\}
    \\
;

const money_go =
    \\package ledger
    \\
    \\import "fmt"
    \\
    \\// roundDiv divides a by b and rounds half away from zero.
    \\func roundDiv(a, b int64) int64 {
    \\if (a < 0) != (b < 0) {
    \\return (a - b/2) / b
    \\}
    \\return (a + b/2) / b
    \\}
    \\
    \\// formatCents writes an amount of cents as euros, such as "1,234.50".
    \\func formatCents(cents int64) string {
    \\sign := ""
    \\if cents < 0 {
    \\sign, cents = "-", -cents
    \\}
    \\return fmt.Sprintf("%s%d.%02d", sign, cents/100, cents%100)
    \\}
    \\
;

const render_footer =
    \\package ledger
    \\
    \\import (
    \\"fmt"
    \\"strings"
    \\)
    \\
    \\// Text is the invoice as plain text, for an e-mail.
    \\func (inv *Invoice) Text() string {
    \\var b strings.Builder
    \\fmt.Fprintf(&b, "Invoice %s\n%s\n%s\n\n", inv.Number, inv.Customer.Name, inv.Customer.Address)
    \\for _, line := range inv.Lines {
    \\amount := int64(line.Quantity) * line.UnitPrice
    \\fmt.Fprintf(&b, "%-40s %3d %10.2f\n", line.Description, line.Quantity, float64(amount)/100)
    \\}
    \\fmt.Fprintf(&b, "\n%-44s %10.2f\n", "Net", float64(inv.Net())/100)
    \\fmt.Fprintf(&b, "%-44s %10.2f\n", "VAT", float64(inv.VAT())/100)
    \\fmt.Fprintf(&b, "%-44s %10.2f\n", "Total", float64(inv.Total())/100)
    \\b.WriteString("\nThank you for your business.\n")
    \\return b.String()
    \\}
    \\
;

const render_plain =
    \\package ledger
    \\
    \\import (
    \\"fmt"
    \\"strings"
    \\)
    \\
    \\// Text is the invoice as plain text, for an e-mail.
    \\func (inv *Invoice) Text() string {
    \\var b strings.Builder
    \\fmt.Fprintf(&b, "Invoice %s\n%s\n%s\n\n", inv.Number, inv.Customer.Name, inv.Customer.Address)
    \\for _, line := range inv.Lines {
    \\amount := int64(line.Quantity) * line.UnitPrice
    \\fmt.Fprintf(&b, "%-40s %3d %10.2f\n", line.Description, line.Quantity, float64(amount)/100)
    \\}
    \\fmt.Fprintf(&b, "\n%-44s %10.2f\n", "Net", float64(inv.Net())/100)
    \\fmt.Fprintf(&b, "%-44s %10.2f\n", "VAT", float64(inv.VAT())/100)
    \\fmt.Fprintf(&b, "%-44s %10.2f\n", "Total", float64(inv.Total())/100)
    \\return b.String()
    \\}
    \\
;

const invoice_test =
    \\package ledger
    \\
    \\import "testing"
    \\
    \\func TestTotals(t *testing.T) {
    \\inv := NewInvoice("T-1", Customer{Name: "Test"})
    \\inv.Add("Hours of work", 3, 85_00)
    \\inv.Add("Travel", 1, 42_50)
    \\if got, want := inv.Net(), int64(297_50); got != want {
    \\t.Errorf("Net() = %d, want %d", got, want)
    \\}
    \\if got, want := inv.Total(), inv.Net()+inv.VAT(); got != want {
    \\t.Errorf("Total() = %d, want %d", got, want)
    \\}
    \\}
    \\
;

const pdf_go =
    \\package ledger
    \\
    \\import (
    \\"bytes"
    \\"fmt"
    \\)
    \\
    \\// PDF is the invoice as a one-page PDF, its text set in Helvetica.
    \\func (inv *Invoice) PDF() []byte {
    \\var content bytes.Buffer
    \\content.WriteString("BT /F1 11 Tf 56 780 Td 14 TL\n")
    \\for _, line := range bytes.Split([]byte(inv.Text()), []byte("\n")) {
    \\fmt.Fprintf(&content, "(%s) '\n", escape(line))
    \\}
    \\content.WriteString("ET\n")
    \\return writeDocument(content.Bytes())
    \\}
    \\
    \\// escape puts a backslash before the characters a PDF string can't hold as they are.
    \\func escape(text []byte) []byte {
    \\var out bytes.Buffer
    \\for _, c := range text {
    \\if c == '(' || c == ')' || c == '\\' {
    \\out.WriteByte('\\')
    \\}
    \\out.WriteByte(c)
    \\}
    \\return out.Bytes()
    \\}
    \\
    \\func writeDocument(content []byte) []byte {
    \\var doc bytes.Buffer
    \\doc.WriteString("%PDF-1.4\n")
    \\// The catalog, the page tree, the page, the font and the content follow, then the
    \\// cross-reference table that says where each starts.
    \\_ = content
    \\return doc.Bytes()
    \\}
    \\
;
