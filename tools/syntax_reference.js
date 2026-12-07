// The tokens of vscode-textmate, which the test of the tokeniser compares its spans with
// (test/syntax_test.zig; docs/adr/0288-the-diff-is-coloured-by-its-language.md). `zig build
// syntax-reference -Dvscode-textmate` runs it in node, with vscode-textmate and vscode-oniguruma
// as build.zig.zon names them:
//
//   node syntax_reference.js <vscode-textmate's main.js> <vscode-oniguruma's release/> <grammars>
//     <out> (<file> <scope>)...
//
// <grammars> lists the files of the grammars the app ships, a line each, which the registry
// knows and no other; their injections are dropped, as the tokeniser applies none. For each file
// it writes <out>/<its name>.tokens: `scope <scope>`, then a line for each of its lines, its
// tokens apart by tabs, each `start-end:scope scope ...`, in bytes of UTF-8, the end at most the
// line's.

const fs = require("fs");
const path = require("path");

const [textmatePath, onigDir, grammarsList, outDir, ...pairs] = process.argv.slice(2);
const vsctm = require(path.resolve(textmatePath));
const oniguruma = require(path.resolve(onigDir, "main.js"));

async function main() {
  const wasm = fs.readFileSync(path.join(onigDir, "onig.wasm"));
  await oniguruma.loadWASM(wasm.buffer);
  const byScope = new Map();
  for (const file of fs.readFileSync(grammarsList, "utf8").split("\n").filter((l) => l)) {
    const raw = vsctm.parseRawGrammar(fs.readFileSync(file, "utf8"), file);
    delete raw.injections;
    delete raw.injectionSelector;
    byScope.set(raw.scopeName, raw);
  }
  const registry = new vsctm.Registry({
    onigLib: Promise.resolve({
      createOnigScanner: (s) => new oniguruma.OnigScanner(s),
      createOnigString: (s) => new oniguruma.OnigString(s),
    }),
    loadGrammar: async (scope) => byScope.get(scope) || null,
  });
  fs.mkdirSync(outDir, { recursive: true });
  for (let i = 0; i < pairs.length; i += 2) {
    const [file, scope] = [pairs[i], pairs[i + 1]];
    const grammar = await registry.loadGrammar(scope);
    if (!grammar) throw new Error(`no grammar ${scope}`);
    const lines = fs.readFileSync(file, "utf8").split("\n");
    if (lines.length > 0 && lines[lines.length - 1] === "") lines.pop();
    const out = [`scope ${scope}`];
    let state = vsctm.INITIAL;
    for (const line of lines) {
      const r = grammar.tokenizeLine(line, state);
      state = r.ruleStack;
      const byte = (index) => Buffer.byteLength(line.slice(0, Math.min(index, line.length)));
      out.push(r.tokens.map((t) => `${byte(t.startIndex)}-${byte(t.endIndex)}:${t.scopes.join(" ")}`).join("\t"));
    }
    fs.writeFileSync(path.join(outDir, `${path.basename(file)}.tokens`), out.join("\n") + "\n");
  }
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
