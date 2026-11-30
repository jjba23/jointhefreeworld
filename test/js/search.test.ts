/*
 * search.test.ts — the arithmetic and the text of the site search
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 *
 * The search splits in two: functions that take plain values and return plain
 * values, and one function that moves the result into the page. This file
 * states the first half, which is where the ranking and the quoting live and
 * where a change can be wrong without looking wrong in a browser.
 */

import { describe, it } from "node:test";
import assert from "node:assert/strict";

import {
    findPages,
    highlightSegments,
    indexPages,
    metaLine,
    resultLabel,
    scorePage,
    snippetOf,
    termsOf,
    type IndexedPage,
} from "../../src/ts/search.js";

const record = (overrides: Record<string, unknown> = {}): Record<string, unknown> => ({
    url: "/a/",
    title: "A page",
    section: "Docs",
    date: "2025-01-01",
    keywords: ["emacs"],
    text: "Some prose about emacs.",
    ...overrides,
});

describe("termsOf", () => {
    it("lowercases and splits on any run of whitespace", () => {
        assert.deepEqual(termsOf("  Emacs\tREGISTERS\n"), ["emacs", "registers"]);
    });

    it("answers an empty query with no words", () => {
        assert.deepEqual(termsOf("   "), []);
    });
});

describe("indexPages", () => {
    it("keeps what a result can show and lowercases the haystack", () => {
        const pages = indexPages([record()]);
        assert.equal(pages.length, 1);
        assert.equal(pages[0]?.haystack, "a page docs emacs some prose about emacs.");
    });

    it("drops a record that cannot be shown instead of rendering it empty", () => {
        assert.deepEqual(indexPages([null, 42, "text", { url: "/x/" }]), []);
        assert.deepEqual(indexPages({ url: "/x/" }), []);
    });

    it("treats a missing section, date or keyword list as absent", () => {
        const [page] = indexPages([record({ section: undefined, date: "", keywords: "emacs" })]);
        assert.equal(page?.section, undefined);
        assert.equal(page?.date, undefined);
        assert.deepEqual(page?.keywords, []);
    });
});

const page = (overrides: Partial<IndexedPage> = {}): IndexedPage => ({
    url: "/a/",
    title: "A page",
    keywords: [],
    text: "",
    haystack: "",
    ...overrides,
});

describe("scorePage", () => {
    const words = ["emacs"];

    it("weighs a title match above a keyword, a section and the prose", () => {
        const inTitle = scorePage(page({ title: "Emacs", haystack: "emacs" }), words);
        const inKeywords = scorePage(page({ keywords: ["emacs"], haystack: "emacs" }), words);
        const inSection = scorePage(page({ section: "Emacs", haystack: "emacs" }), words);
        const inText = scorePage(page({ text: "emacs", haystack: "emacs" }), words);
        assert.ok(inTitle > inKeywords);
        assert.ok(inKeywords > inSection);
        assert.ok(inSection > inText);
        assert.ok(inText > 0);
    });

    it("drops a page that does not hold every word", () => {
        const candidate = page({ title: "Emacs", haystack: "emacs" });
        assert.equal(scorePage(candidate, ["emacs", "registers"]), 0);
        assert.ok(scorePage(candidate, ["emacs"]) > 0);
    });

    it("pays for the whole phrase landing in the title", () => {
        const together = page({ title: "File descriptor limit", haystack: "file descriptor limit" });
        const apart = page({ title: "File limit of a descriptor", haystack: "file limit of a descriptor" });
        const words = ["file", "descriptor", "limit"];
        assert.ok(scorePage(together, words) > scorePage(apart, words));
    });

    it("answers no words with no score", () => {
        assert.equal(scorePage(page({ title: "Emacs", haystack: "emacs" }), []), 0);
    });
});

describe("findPages", () => {
    const pages = indexPages([
        record({ url: "/deep/", title: "Other", text: "a mention of emacs" }),
        record({ url: "/title/", title: "Emacs registers", text: "nothing here" }),
    ]);

    it("puts the better match first and leaves the rest out", () => {
        assert.deepEqual(findPages(pages, "emacs").map((found) => found.url), ["/title/", "/deep/"]);
        assert.deepEqual(findPages(pages, "nothing-matches"), []);
    });

    it("answers an empty query with nothing rather than with everything", () => {
        assert.deepEqual(findPages(pages, "  "), []);
    });
});

describe("snippetOf", () => {
    const longText = `${"word ".repeat(40)}needle ${"word ".repeat(40)}`;
    const quoted = snippetOf(page({ text: longText }), ["needle"]);

    it("quotes around the hit and marks the cut at both ends", () => {
        assert.ok(quoted.includes("needle"));
        assert.ok(quoted.startsWith("…"));
        assert.ok(quoted.endsWith("…"));
    });

    it("leaves a short page alone", () => {
        assert.equal(snippetOf(page({ text: "short and complete" }), ["short"]), "short and complete");
    });
});

describe("highlightSegments", () => {
    it("marks what the reader typed, in any case, and keeps the rest", () => {
        const segments = highlightSegments("Emacs registers and emacs", ["emacs"]);
        assert.deepEqual(segments.map((segment) => segment.text), [
            "Emacs", " registers and ", "emacs",
        ]);
        assert.deepEqual(segments.map((segment) => segment.marked), [true, false, true]);
    });

    it("does not parse the page's text as markup", () => {
        const segments = highlightSegments("R&D <live>", ["d"]);
        assert.equal(segments.map((segment) => segment.text).join(""), "R&D <live>");
    });

    it("answers one unmarked run for no words, and nothing for no text", () => {
        assert.deepEqual(highlightSegments("plain", []), [{ text: "plain", marked: false }]);
        assert.deepEqual(highlightSegments("", ["x"]), []);
    });

    it("survives a word holding a regexp character", () => {
        const segments = highlightSegments("a (b) c", ["(b)"]);
        assert.deepEqual(segments.filter((segment) => segment.marked).map((segment) => segment.text),
            ["(b)"]);
    });
});

describe("metaLine", () => {
    it("joins the section and the date", () => {
        assert.equal(metaLine(page({ section: "Emacs", date: "2025-01-01" })), "Emacs · 2025-01-01");
    });

    it("drops what a page does not have", () => {
        assert.equal(metaLine(page({ section: "Emacs" })), "Emacs");
        assert.equal(metaLine(page()), "");
    });
});

describe("resultLabel", () => {
    it("says how much was found, and says so when the list is cut", () => {
        assert.equal(resultLabel(0, 0), "no page matches this search");
        assert.equal(resultLabel(1, 1), "1 page");
        assert.equal(resultLabel(8, 8), "8 pages");
        assert.equal(resultLabel(8, 20), "showing 8 of 20 pages");
    });
});
