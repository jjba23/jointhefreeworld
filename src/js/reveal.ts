/*
 * reveal
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

/*
 * The blocks of the article fade and rise a few pixels as they come into view,
 * one just behind the other, which makes a long page feel like it is being
 * laid down rather than dumped. The class is added here rather than written in
 * the stylesheet, so with scripting off nothing is ever hidden, and a visitor
 * who asked for less motion gets the whole page at once without a single
 * transition to sit through.
 */

import { prefersReducedMotion } from "./motion.js";

/** How long a page waits for the observer before showing everything anyway. */
const FALLBACK_MS = 900;

export function initReveal(): void {
    if (prefersReducedMotion() || typeof IntersectionObserver !== "function") return;

    const container = document.getElementById("content");
    const blocks = container ? Array.from(container.children) : [];
    if (blocks.length === 0) return;

    let revealed = 0;

    const observer = new IntersectionObserver((entries) => {
        let shown = 0;
        entries.forEach((entry) => {
            if (!entry.isIntersecting) return;
            const element = entry.target as HTMLElement;
            // Elements entering together are staggered, so a page does not
            // arrive as one flat wall of fading text, but only just: a reader
            // should never wait for the page.
            element.style.setProperty("--jfw-reveal-delay", `${Math.min(shown, 3) * 40}ms`);
            shown += 1;
            element.classList.add("is-visible");
            revealed += 1;
            observer.unobserve(element);
        });
        // The frame reaches a fifth of the window below the fold, so a block
        // begins to arrive while it is still just out of sight and is already
        // there when the eye reaches it. A negative margin would do the
        // opposite and make the page feel like it is catching up with the
        // reader.
    }, { rootMargin: "0px 0px 20% 0px", threshold: 0 });

    blocks.forEach((element) => {
        element.classList.add("jfw-reveal");
        observer.observe(element);
    });

    // Anything still hidden once the page has finished loading is content
    // nobody asked to have hidden, so the fallback reveals everything the
    // observer has not reached. It only runs when the observer has not
    // revealed a single block, which is the case worth protecting against.
    window.addEventListener("load", () => {
        window.setTimeout(() => {
            if (revealed > 0) return;
            blocks.forEach((element) => element.classList.add("is-visible"));
        }, FALLBACK_MS);
    });
}
