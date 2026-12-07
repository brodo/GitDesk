/**
 * A small store of tasks, written for the test of the tokeniser: comments, strings, templates,
 * regular expressions, types, generics, classes, decorators and the rest TypeScript has.
 * @module tasks
 */
import { readFile } from "node:fs/promises";
import type { Stats } from 'node:fs';
import * as path from "path";

export const enum Priority {
  Low = 1,
  Normal = 2,
  High = 0x3,
}

export interface Task<T extends object = {}> {
  readonly id: number;
  title: string;
  done?: boolean;
  tags: Array<string>;
  meta: T;
  [key: string]: unknown;
}

type Filter<T> = (task: Task<T>, index: number) => boolean;
type Keys = keyof Task;
type Done = Task & { done: true };

const DATE = /^(\d{4})-(\d{2})-(\d{2})(?:T[\d:.]+Z)?$/u;
const empty: readonly Task[] = [];
let counter = 0n;

function sealed(constructor: Function): void {
  Object.seal(constructor);
  Object.seal(constructor.prototype);
}

@sealed
export class Store<T extends object> implements Iterable<Task<T>> {
  static #instances = 0;
  private tasks = new Map<number, Task<T>>();
  protected readonly name: string;

  constructor(name = "default", private readonly limit: number = 1_000) {
    this.name = name;
    Store.#instances += 1;
  }

  get size(): number {
    return this.tasks.size;
  }

  add(title: string, meta: T, ...tags: string[]): Task<T> {
    if (this.tasks.size >= this.limit) {
      throw new RangeError(`Store ${this.name} holds ${this.limit} tasks at most`);
    }
    const id = Number(++counter);
    const task: Task<T> = { id, title: title.trim(), tags, meta, done: false };
    this.tasks.set(id, task);
    return task;
  }

  filter(predicate: Filter<T>): Task<T>[] {
    return [...this.tasks.values()].filter(predicate);
  }

  *[Symbol.iterator](): Iterator<Task<T>> {
    for (const [, task] of this.tasks) yield task;
  }

  async load(file: string): Promise<number> {
    const text = await readFile(path.resolve(file), { encoding: "utf8" });
    const rows = text.split(/\r?\n/).filter((line) => line.length > 0 && !line.startsWith("#"));
    for (const row of rows) {
      const [title, date = "", ...tags] = row.split("\t");
      if (date && !DATE.test(date)) continue;
      this.add(title, {} as T, ...tags);
    }
    return rows.length;
  }
}

export function summary<T extends object>(store: Store<T>, verbose = false): string {
  const done = store.filter((t) => t.done === true).length;
  const ratio = store.size === 0 ? 0 : (done / store.size) * 100;
  switch (true) {
    case ratio >= 99.5:
      return "all done";
    case ratio > 50:
      return `more than half done (${ratio.toFixed(1)}%)`;
    default:
      return verbose ? `done: ${done} of ${store.size}, ${'that is'} ${Math.round(ratio)}%` : "busy";
  }
}

export abstract class Shape {
  abstract area(): number;
  toString(): string {
    return `${this.constructor.name} of area ${this.area()}`;
  }
}

export class Circle extends Shape {
  constructor(public radius: number) {
    super();
  }
  override area(): number {
    return Math.PI * this.radius ** 2;
  }
}

declare global {
  interface Window {
    store?: Store<object>;
  }
}

namespace Checks {
  export const isTask = (value: unknown): value is Task => typeof value === "object" && value !== null && "id" in value;
}

const handlers: Record<string, (e: Event) => void> = {
  click: (e) => console.log("click", e.target),
  "key-down": function (e) { void e; },
};

export default async function main(argv: string[] = process.argv.slice(2)): Promise<void> {
  const store = new Store<{ owner?: string }>("main");
  try {
    const count = await store.load(argv[0] ?? "tasks.tsv");
    console.info(`loaded ${count} tasks`, summary(store, true));
  } catch (error: unknown) {
    if (error instanceof Error) console.error(error.message);
  } finally {
    // Nothing to close.
  }
  label: for (let i = 0; i < 3; i++) {
    if (i === 1) continue label;
    if (i === 2) break label;
  }
  const value = <const>["a", "b"];
  const n = null, u = undefined, t = this, nan = NaN, inf = -Infinity;
  void [value, n, u, t, nan, inf, handlers, Checks, empty, Priority.High as number];
}
