/*
 * rail
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

/*
 * The rail itself is written by the build, out of the page's own headings, so
 * it is there for a reader without scripting and the layout does not shift
 * when a script arrives. What is left for the browser is the mark that follows
 * the reader down a list that already exists: the last entry whose heading has
 * passed the upper third of the screen.
 *
 * It is driven by the scroll rather than observed, because it answers the
 * question at every scroll position instead of only at the moment a heading
 * crosses a boundary, and because a page can sit between two headings for a
 * long time. A rail of six entries costs six measurements per scroll event.
 */

/** Where the reader is looking: the upper third of the window. */
const READER_LINE = 0.32;

interface RailEntry {
    link: Element;
    target: HTMLElement;
}

export function initRail(): void {
    const links = Array.from(document.querySelectorAll<HTMLAnchorElement>(".article-rail-link"));
    if (links.length < 2) return;

    // An entry points at the identifier of the anchor its heading carries, so
    // the two are matched by id rather than by position.
    const entries: RailEntry[] = [];
    links.forEach((link) => {
        const id = decodeURIComponent(link.hash.replace(/^#/, ""));
        const target = document.getElementById(id);
        if (target !== null) entries.push({ link, target });
    });
    if (entries.length < 2) return;

    const markCurrent = (): void => {
        const line = window.innerHeight * READER_LINE;
        const first = entries[0];
        if (!first) return;
        let current = first;
        entries.forEach((entry) => {
            if (entry.target.getBoundingClientRect().top <= line) current = entry;
        });
        entries.forEach((entry) => entry.link.classList.remove("is-current"));
        current.link.classList.add("is-current");
    };

    window.addEventListener("scroll", markCurrent, { passive: true });
    window.addEventListener("resize", markCurrent, { passive: true });
    markCurrent();
}
