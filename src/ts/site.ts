/*
 * site
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

/*
 * The site-wide entry point. It starts the sprinkles every page has — the
 * theme chooser, the nav's "more" menu, the reading-progress line, the search
 * field, the mark that follows the reader down the rail, the copy buttons the
 * build writes, the dates written in the reader's locale, and the scroll
 * reveal — and then asks the page what it is.
 *
 * The landing page's tagline and acronym are a megabyte away from being
 * needed on any other page, so they live in home.js, which is fetched only
 * when the page carries the markup for them. That is the whole resource
 * policy: the shared file is small, the page-specific file is a second
 * request that most pages never make, and a page that asked for a script
 * (the REPL) pays for that script on top.
 *
 * A feature that throws must not take its neighbours down with it, so each is
 * started through `start`, which is what the old one-function-per-feature
 * file got by accident.
 */

import { initTheme } from "./theme.js";
import { initMoreMenu } from "./nav.js";
import { initProgress } from "./progress.js";
import { initCopyButtons } from "./copy.js";
import { initDates } from "./dates.js";
import { initReveal } from "./reveal.js";
import { initRail } from "./rail.js";
import { initSearch } from "./search.js";
import { prefersReducedMotion } from "./motion.js";

/* ------------------------------------------------------------------ */
/* "free" easter egg                                                  */
/* ------------------------------------------------------------------ */

const EASTER_EGG_WORD = "free";
const EASTER_EGG_GLYPHS = ["(", ")"];
const EASTER_EGG_GLYPH_COUNT = 32;
const EASTER_EGG_MS = 2600;

/*
 * A reader who types the name of the movement on the page is answered with
 * parentheses falling like rain. It listens on the document rather than on an
 * input, so it works anywhere a reader is reading, and it never fires while
 * somebody is typing into a field.
 */
function initEasterEgg(): void {
    if (prefersReducedMotion()) return;

    let buffer = "";
    document.addEventListener("keydown", (event) => {
        if (event.key.length !== 1) return;
        const target = event.target;
        if (target instanceof HTMLElement
            && (target.tagName === "INPUT" || target.tagName === "TEXTAREA")) {
            return;
        }
        buffer = (buffer + event.key.toLowerCase()).slice(-EASTER_EGG_WORD.length);
        if (buffer !== EASTER_EGG_WORD) return;

        const layer = document.createElement("div");
        layer.className = "jfw-paren-rain";
        layer.setAttribute("aria-hidden", "true");
        for (let index = 0; index < EASTER_EGG_GLYPH_COUNT; index += 1) {
            const glyph = document.createElement("span");
            glyph.className = "jfw-paren";
            glyph.textContent = EASTER_EGG_GLYPHS[index % EASTER_EGG_GLYPHS.length] ?? "(";
            glyph.style.left = (Math.random() * 100).toFixed(2) + "%";
            glyph.style.animationDelay = (Math.random() * 0.6).toFixed(2) + "s";
            glyph.style.fontSize = (1 + Math.random() * 1.6).toFixed(2) + "rem";
            layer.appendChild(glyph);
        }
        document.body.appendChild(layer);
        window.setTimeout(() => layer.remove(), EASTER_EGG_MS);
    });
}

/* ------------------------------------------------------------------ */
/* Starting                                                          */
/* ------------------------------------------------------------------ */

const start = (init: () => void): void => {
    try {
        init();
    } catch (error) {
        console.error("jointhefreeworld:", error);
    }
};

/* The landing page's own touches, fetched only where their markup exists. */
const HOME_MARKUP = "[data-jfw-typewriter], [data-jfw-acronym]";

start(initTheme);
start(initMoreMenu);
start(initProgress);
start(initSearch);
start(initRail);
start(initCopyButtons);
start(initDates);
start(initReveal);
start(initEasterEgg);

if (document.querySelector(HOME_MARKUP)) {
    // Read once, here, and hand it over: the landing page's file is fetched
    // after this point and must not bring a copy of the helper with it.
    const reducedMotion = prefersReducedMotion();
    void import("./home.js")
        .then((home) => start(() => home.initHome(reducedMotion)))
        .catch((error: unknown) => console.error("jointhefreeworld:", error));
}
