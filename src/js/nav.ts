/*
 * nav
 *
 * SPDX-License-Identifier: MIT
 * Copyright © Josep Bigorra <jjbigorra@gmail.com>
 */

/*
 * The bar keeps five places and folds the rest behind a disclosure, so the
 * disclosure has to behave like a menu: a click anywhere else, or Escape, puts
 * it away. Both behaviours are additions to a `details` element that already
 * opens and closes on its own, so a reader without scripting still has every
 * link.
 */
export function initMoreMenu(): void {
    const more = document.querySelector<HTMLDetailsElement>("[data-jfw-nav-more]");
    if (!more) return;

    document.addEventListener("click", (event) => {
        if (!more.open) return;
        const target = event.target;
        if (target instanceof Node && more.contains(target)) return;
        more.open = false;
    });

    document.addEventListener("keydown", (event) => {
        if (!more.open || event.key !== "Escape") return;
        more.open = false;
        const summary = more.querySelector("summary");
        if (summary instanceof HTMLElement) summary.focus();
    });
}
