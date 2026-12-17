/*
 * theme.test.ts — the one value the theme chooser trusts from storage
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

import { describe, it } from "node:test";
import assert from "node:assert/strict";

import { THEME_STORAGE_KEY, isThemeChoice } from "../../src/ts/theme.js";

describe("isThemeChoice", () => {
    it("accepts the three choices the page offers", () => {
        assert.equal(isThemeChoice("light"), true);
        assert.equal(isThemeChoice("dark"), true);
        assert.equal(isThemeChoice("system"), true);
    });

    it("refuses anything else, including a differently-cased choice", () => {
        for (const value of [null, "", "Light", "dark ", "sepia"]) {
            assert.equal(isThemeChoice(value), false);
        }
    });

    it("keeps the storage key the inline script and the toggle share", () => {
        // theme-storage-key in src/jfw/site-config.scm writes the same string.
        assert.equal(THEME_STORAGE_KEY, "jfw-theme");
    });
});
