/*
 * dates.test.ts — the date the build writes and the reader's locale
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 *
 * The build writes each date as a clean ISO day inside a <time datetime>.
 * These tests state how that value becomes a date and how it is written in
 * a reader's own locale; the page itself is only the caller.
 */

import { describe, it } from "node:test";
import assert from "node:assert/strict";

import { formatDate, parseIsoDate } from "../../src/ts/dates.js";

describe("parseIsoDate", () => {
    it("reads a YYYY-MM-DD day as a local calendar date", () => {
        const date = parseIsoDate("2025-04-11");
        assert.equal(date?.getFullYear(), 2025);
        assert.equal(date?.getMonth(), 3);
        assert.equal(date?.getDate(), 11);
    });

    it("refuses anything that is not a YYYY-MM-DD day", () => {
        for (const value of ["", "2025-4-11", "11/04/2025", "2025-04-11 Fri", "nope"]) {
            assert.equal(parseIsoDate(value), null);
        }
    });

    it("refuses a day the calendar rolls over", () => {
        assert.equal(parseIsoDate("2025-02-30"), null);
    });
});

describe("formatDate", () => {
    it("formats the day for the locale it is given", () => {
        assert.equal(formatDate("2025-04-11", "en-US"), "Apr 11, 2025");
        assert.equal(formatDate("2025-04-11", "de-DE"), "11. Apr. 2025");
    });

    it("answers nothing for a value it cannot read", () => {
        assert.equal(formatDate("2025-04-11 Fri", "en-US"), null);
        assert.equal(formatDate("", "en-US"), null);
    });
});
