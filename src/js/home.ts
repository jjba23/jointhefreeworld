/*
 * home
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 *
 * The two touches the landing page adds to the shared sprinkles: a tagline
 * that types itself out, and the acronym a reader can spell letter by letter.
 * site.ts imports this file only when the page carries either piece of markup,
 * so the other pages never download it.
 *
 * Whether the visitor asked for less motion is answered by site.ts and handed
 * over, rather than imported here: a second module importing the same helper
 * would make the bundler share a chunk between them, and every page would pay
 * a request for five lines it already had.
 */

/** The first characters are typed a little slower, so the line starts like a
 * person writing rather than like a machine printing. */
const TYPEWRITER_START_MS = 40;
const TYPEWRITER_STEP_MS = 22;
const TYPEWRITER_START_CHARS = 12;

/**
 * Reveal the text of an element one character at a time. The full text lives
 * in a data attribute so the original markup can be restored once typing
 * finishes.
 */
const typewrite = (element: HTMLElement): void => {
    const fullText = element.getAttribute("data-jfw-typewriter");
    if (!fullText) return;
    const target = element.querySelector("em") ?? element;
    const originalHTML = element.innerHTML;
    let index = 0;
    target.textContent = "";
    const step = (): void => {
        index += 1;
        target.textContent = fullText.slice(0, index);
        if (index < fullText.length) {
            const delay = index < TYPEWRITER_START_CHARS
                ? TYPEWRITER_START_MS
                : TYPEWRITER_STEP_MS;
            window.setTimeout(step, delay);
        } else {
            // Restore the original markup (e.g. the <em> wrapper).
            element.innerHTML = originalHTML;
        }
    };
    step();
};

/**
 * Make one acronym widget work: a letter opens itself on a click, and the two
 * buttons open or close every letter at once.
 */
const initAcronym = (widget: Element): void => {
    const letters = Array.from(widget.querySelectorAll(".jfw-letter"));
    const fullPhrase = widget.querySelector(".jfw-acronym-full");

    const setOpen = (letter: Element, open: boolean): void => {
        letter.classList.toggle("is-open", open);
        letter.setAttribute("aria-expanded", String(open));
    };

    letters.forEach((letter) => {
        letter.setAttribute("aria-expanded", "false");
        letter.addEventListener("click", () => {
            setOpen(letter, !letter.classList.contains("is-open"));
        });
    });

    widget.querySelectorAll("[data-action]").forEach((button) => {
        button.addEventListener("click", () => {
            const expand = button.getAttribute("data-action") === "expand";
            letters.forEach((letter) => setOpen(letter, expand));
            if (fullPhrase instanceof HTMLElement) {
                fullPhrase.hidden = !expand;
            }
        });
    });
};

export function initHome(reducedMotion: boolean): void {
    if (!reducedMotion) {
        document.querySelectorAll<HTMLElement>("[data-jfw-typewriter]")
            .forEach((element) => typewrite(element));
    }
    document.querySelectorAll("[data-jfw-acronym]").forEach((widget) => initAcronym(widget));
}
