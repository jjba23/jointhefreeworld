/*
 * repl.test.ts — the browser Lisp's own answers
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 *
 * The interpreter lives in repl-core.ts with no browser in it, so what used to
 * be a thing only a reader could check by typing into the page is a thing a
 * test can state. The last test is the important one: every procedure the page
 * documents carries an example, and every example has to run.
 */

import { describe, it } from "node:test";
import assert from "node:assert/strict";

import { REFERENCE, run } from "../../src/ts/repl-core.js";

describe("run", () => {
    it("answers an expression with its value", () => {
        assert.equal(run("(+ 1 2)"), "3\n");
    });

    it("keeps definitions for the rest of the session", () => {
        assert.equal(
            run("(define (square x) (* x x)) (map square (list 1 2 3))"),
            "(1 4 9)\n",
        );
    });

    it("quotes a list without evaluating it", () => {
        assert.equal(run("(car (quote (a b)))"), "a\n");
    });

    it("says what went wrong instead of throwing at the page", () => {
        assert.match(run("(undefined-thing)"), /Unbound variable/);
    });

    it("prints what an expression writes, beside its value", () => {
        assert.match(run('(display "hello")'), /hello/);
    });
});

describe("the reference", () => {
    const entries = REFERENCE.flatMap((group) => group.entries);

    it("documents every procedure with a name, a usage and a sentence", () => {
        assert.ok(entries.length > 100);
        for (const entry of entries) {
            assert.ok(entry.name.length > 0, "an entry has no name");
            assert.ok(entry.usage.length > 0, `${entry.name} has no usage`);
            assert.ok(entry.doc.length > 0, `${entry.name} has no doc`);
        }
    });

    it("carries an example for every entry, and every example runs", () => {
        // `error` is documented by raising one, so its example is the only
        // one allowed to answer with an error line.
        const raises = new Set(["error"]);
        for (const entry of entries) {
            assert.ok(entry.example, `${entry.name} has no example`);
            const output = run(entry.example as string);
            if (raises.has(entry.name)) {
                assert.match(output, /error:/, `${entry.name}: ${entry.example} => ${output}`);
            } else {
                assert.doesNotMatch(output, /error:/, `${entry.name}: ${entry.example} => ${output}`);
            }
        }
    });
});
