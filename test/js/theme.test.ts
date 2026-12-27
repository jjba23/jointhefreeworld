/*
 * theme.test.ts — the one value the theme chooser trusts from storage
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

import { describe, it } from "node:test";
import assert from "node:assert/strict";

import { THEME_CHOICES, THEME_STORAGE_KEY, isThemeChoice } from "../../src/ts/theme.js";

describe("isThemeChoice", () => {
    it("accepts the gold, system and Modus choices the page offers", () => {
        for (const value of [
            "system",
            "light",
            "dark",
            "modus-operandi",
            "modus-operandi-tinted",
            "modus-operandi-deuteranopia",
            "modus-operandi-tritanopia",
            "modus-vivendi",
            "modus-vivendi-tinted",
            "modus-vivendi-deuteranopia",
            "modus-vivendi-tritanopia",
        ]) {
            assert.equal(isThemeChoice(value), true, value);
        }
        assert.equal(THEME_CHOICES.length, 11);
    });

    it("refuses anything else, including a differently-cased choice", () => {
        for (const value of [null, "", "Light", "dark ", "sepia", "Modus-Vivendi"]) {
            assert.equal(isThemeChoice(value), false);
        }
    });

    it("keeps the storage key the inline script and the toggle share", () => {
        // theme-storage-key in src/jfw/site-config.scm writes the same string.
        assert.equal(THEME_STORAGE_KEY, "jfw-theme");
    });
});
